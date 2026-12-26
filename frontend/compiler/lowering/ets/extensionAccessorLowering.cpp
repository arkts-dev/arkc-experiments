/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "extensionAccessorLowering.h"
#include "checker/checker.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/objectType.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNodeHelpers.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "parser/parser.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

static void SetStaticCallee(public_lib::Context *context, ir::CallExpression *call)
{
    auto *binding = call->Signature()->OwnerVar();
    ES2PANDA_ASSERT(binding != nullptr);
    auto *allocator = context->Allocator();
    // The checked call already selects the declaration. Bind the reference
    // directly so a lexical lookup at the call site cannot replace it.
    auto *callee = allocator->New<ir::Identifier>(binding->Name(), allocator);
    callee->SetVariable(binding);
    auto *source = call->Callee();
    callee->SetRange(source->IsMemberExpression() ? source->AsMemberExpression()->Property()->Range() : source->Range());
    callee->SetTsType(binding->TsType());
    call->SetCallee(callee);
}

static void LowerExtensionCall(public_lib::Context *context, ir::CallExpression *call)
{
    auto *receiver = ir::GetExtensionReceiver(call);
    if (receiver == nullptr || call->TsType() == nullptr) {
        return;
    }
    SetStaticCallee(context, call);
    call->Arguments().insert(call->Arguments().begin(), receiver);
    receiver->SetParent(call);
}

static void LowerClassCall(public_lib::Context *context, ir::CallExpression *call)
{
    auto *checker = context->GetChecker();
    auto *signature = call->Signature();
    auto *calleeType = call->Callee()->TsType();
    if (signature == nullptr || !signature->HasSignatureFlag(checker::SignatureFlags::STATIC) ||
        call->ArrowView() != nullptr || calleeType == nullptr || !checker->GetMemberLookupType(calleeType)->IsObjectType()) {
        return;
    }
    auto const *construction = call->Factory();
    auto *source = call->Callee();
    auto name = construction == nullptr ? Signatures::STATIC_INVOKE_METHOD : Signatures::STATIC_INSTANTIATE_METHOD;
    auto *property = context->AllocNode<ir::Identifier>(name, context->Allocator());
    property->SetRange(source->Range());
    // The checked hook needs the full group even when the selected
    // signature belongs to a base class.
    auto *callee = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        context->Allocator(), source, property, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    callee->SetRange(source->Range());
    call->SetCallee(callee);
    checker::ScopeContext scope(checker, ir::EnclosingScope(call));
    checker->Analyzer().CheckNode(callee);
    if (construction != nullptr) {
        auto *type = context->AllocNode<ir::OpaqueTypeNode>(construction->arrow->ArrowSignature()->ReturnType(),
                                                            context->Allocator());
        auto *factory = context->parser->CreateFormattedExpression("() => { return new @@T1(); }", type);
        factory->SetParent(call);
        factory->SetRange(call->Callee()->Range());
        checker->Expect(factory, checker::GetCallParameterType(checker, signature, 0, false));
        CheckLoweredNode(checker->Binder(), checker, factory);
        call->Arguments().insert(call->Arguments().begin(), factory);
        call->SetFactory(nullptr);
    }
}

static void LowerTrailingArgument(public_lib::Context *context, ir::CallExpression *call)
{
    auto *trailing = call->TrailingLambda();
    if (trailing == nullptr || call->Signature() == nullptr) {
        return;
    }
    auto *checker = context->GetChecker();
    auto &args = call->Arguments();
    auto count = call->Signature()->ArgCount();
    ES2PANDA_ASSERT(args.size() < count);
    args.reserve(count);
    while (args.size() + 1U < count) {
        auto *missing = context->AllocNode<ir::UndefinedLiteral>();
        missing->SetParent(call);
        missing->SetRange(trailing->Range());
        checker->Analyzer().CheckNode(missing);
        args.push_back(missing);
    }
    call->SetTrailingLambda(nullptr);
    trailing->SetParent(call);
    args.push_back(trailing);
}

void MaterializeArrowParameters(public_lib::Context *context, ir::ScriptFunction *function)
{
    auto *signature = function->Signature();
    if (signature == nullptr || function->Params().size() >= signature->ArgCount()) {
        return;
    }
    auto *allocator = context->Allocator();
    auto *binder = context->GetChecker()->Binder();
    auto scope = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(binder, function->Scope()->ParamScope());
    for (size_t i = function->Params().size(); i < signature->ArgCount(); ++i) {
        auto *type = signature->Params()[i]->TsType();
        auto name = i == 0 && signature->IsExtensionFunction() ? varbinder::Binder::MANDATORY_PARAM_THIS
                                                               : GenName(context).View();
        auto *annotation = context->AllocNode<ir::OpaqueTypeNode>(type, allocator);
        auto *id = util::NodeAllocator::ForceSetParent<ir::Identifier>(allocator, name, annotation, allocator);
        auto *param = util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(
            allocator, id, i >= signature->MinArgCount(), allocator);
        param->SetParent(function);
        param->SetRange(function->Range());
        auto *variable = binder->AddParamDecl(param);
        variable->SetTsType(type);
        param->SetVariable(variable);
        id->SetTsType(type);
        param->SetTsType(type);
        function->EmplaceParams(param);
    }
}

static ir::AstNode *LowerExtensionReceiverReference(public_lib::Context *context, ir::ThisExpression *node)
{
    auto *function = checker::FindExtensionReceiverFunction(node);
    if (function == nullptr) {
        return node;
    }
    auto *receiver = function->Params().front()->AsParameterExpression()->Variable();
    auto *reference = context->AllocNode<ir::Identifier>(receiver->Name(), context->Allocator());
    reference->SetParent(node->Parent());
    reference->SetRange(node->Range());
    reference->SetVariable(receiver);
    reference->SetTsType(node->TsType());
    return reference;
}

bool CallTargetPhase::PerformForProgram(parser::Program *program)
{
    auto const *plugins = Context()->plugins;
    // LEGACY: the checked native hook receives an explicit receiver and
    // argument list. The typed builder consumes both from checked source.
    bool const checkedSyntax = Context()->callableKinds.empty() && (plugins == nullptr || !plugins->empty());
    program->Ast()->TransformChildrenRecursivelyPreorder(
        [context = Context(), checkedSyntax](ir::AstNode *node) -> ir::AstNode * {
            if (node->IsCallExpression() && checkedSyntax) {
                LowerExtensionCall(context, node->AsCallExpression());
                LowerClassCall(context, node->AsCallExpression());
                LowerTrailingArgument(context, node->AsCallExpression());
            } else if (node->IsArrowFunctionExpression()) {
                MaterializeArrowParameters(context, node->AsArrowFunctionExpression()->Function());
            } else if (node->IsThisExpression()) {
                return LowerExtensionReceiverReference(context, node->AsThisExpression());
            }
            return node;
        });
    return true;
}

}  // namespace ark::es2panda::compiler
