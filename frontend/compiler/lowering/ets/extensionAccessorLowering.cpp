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
#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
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
    call->SetCallee(callee);

    auto *checker = context->GetChecker();
    checker::ScopeContext scope(checker, ir::EnclosingScope(call));
    checker->Analyzer().CheckNode(callee);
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
    auto *source = call->Callee();
    auto *constructed = ir::GetFactoryClass(call);
    auto name = constructed == nullptr ? Signatures::STATIC_INVOKE_METHOD : Signatures::STATIC_INSTANTIATE_METHOD;
    auto *property = context->AllocNode<ir::Identifier>(name, context->Allocator());
    property->SetRange(source->Range());
    // Keep the callable group intact for plugin rechecking. The selected
    // signature can name an inherited implementation of that group.
    auto *callee = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        context->Allocator(), source, property, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    callee->SetRange(source->Range());
    call->SetCallee(callee);
    checker::ScopeContext scope(checker, ir::EnclosingScope(call));
    checker->Analyzer().CheckNode(callee);
    if (constructed != nullptr) {
        auto *type = context->AllocNode<ir::OpaqueTypeNode>(constructed, context->Allocator());
        auto *factory = context->parser->CreateFormattedExpression("() => { return new @@T1(); }", type);
        factory->SetParent(call);
        factory->SetRange(call->Callee()->Range());
        factory->SetPreferredType(checker::GetCallParameterType(checker, signature, 0, false));
        CheckLoweredNode(checker->Binder(), checker, factory);
        call->Arguments().insert(call->Arguments().begin(), factory);
        ir::SetFactoryClass(call, nullptr);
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
    while (args.size() + 1U < count) {
        auto *missing = context->AllocNode<ir::UndefinedLiteral>();
        missing->SetParent(call);
        missing->SetRange(trailing->Range());
        checker->Analyzer().CheckNode(missing);
        args.push_back(missing);
    }
    call->SetTrailingLambda(nullptr);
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
    program->Ast()->TransformChildrenRecursivelyPreorder([context = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsCallExpression()) {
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

static ir::CallExpression *CreateAccessorCall(public_lib::Context *context, ir::MemberExpression *member,
                                             checker::Signature const *signature, ir::Expression *value,
                                             ir::AstNode *replaced)
{
    ES2PANDA_ASSERT(signature != nullptr && signature->IsExtensionAccessor());
    auto *binding = signature->OwnerVar();
    ES2PANDA_ASSERT(binding != nullptr && binding->TsType()->IsMethodType());
    auto *allocator = context->Allocator();
    // This is a reference to the declaration selected by source checking. A
    // property-name clone has the property's value type and can bypass normal
    // identifier checking without ever acquiring a declaration binding.
    auto *callee = allocator->New<ir::Identifier>(binding->Name(), allocator);
    callee->SetVariable(binding);
    callee->SetRange(member->Property()->Range());
    callee->SetAccessors(allocator->New<checker::AccessorResolution>(value == nullptr ? signature : nullptr,
                                                                  value != nullptr ? signature : nullptr));
    ArenaVector<ir::Expression *> arguments(allocator->Adapter());
    arguments.push_back(member->Object());
    if (value != nullptr) {
        arguments.push_back(value);
    }
    auto *call = util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, callee, std::move(arguments), nullptr,
                                                                       false, false);
    call->SetRange(replaced->Range());
    call->SetParent(replaced->Parent());
    CheckLoweredNode(context->GetChecker()->Binder(), context->GetChecker(), call);
    return call;
}

bool ExtensionAccessorPhase::PerformForProgram(parser::Program *program)
{
    auto *context = Context();
    program->Ast()->TransformChildrenRecursively([context](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsCallExpression()) {
            LowerExtensionCall(context, node->AsCallExpression());
            return node;
        }
        if (node->IsAssignmentExpression()) {
            auto *assignment = node->AsAssignmentExpression();
            if (assignment->Left()->IsMemberExpression()) {
                auto *member = assignment->Left()->AsMemberExpression();
                auto *accessors = member->Accessors();
                if (accessors != nullptr && accessors->Setter() != nullptr &&
                    accessors->Setter()->IsExtensionAccessor()) {
                    // OpAssignmentLowering already expanded compound operations,
                    // preserving evaluation order and a single receiver evaluation.
                    ES2PANDA_ASSERT(assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
                    return CreateAccessorCall(context, member, accessors->Setter(), assignment->Right(), assignment);
                }
            }
            return node;
        }
        if (!node->IsMemberExpression()) {
            return node;
        }
        auto *member = node->AsMemberExpression();
        auto *parent = member->Parent();
        if (parent->IsAssignmentExpression() && parent->AsAssignmentExpression()->Left() == member) {
            return node;
        }
        auto *accessors = member->Accessors();
        if (accessors != nullptr && accessors->Getter() != nullptr && accessors->Getter()->IsExtensionAccessor()) {
            return CreateAccessorCall(context, member, accessors->Getter(), nullptr, member);
        }
        return node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
