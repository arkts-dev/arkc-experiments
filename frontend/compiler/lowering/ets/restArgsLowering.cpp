/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/lowering/ets/spreadLowering.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/ts/tsAsExpression.h"
#include "restArgsLowering.h"

#include <algorithm>
#include <cstddef>

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;
static bool ShouldProcessRestParameters(checker::Signature const *signature, const ArenaVector<ir::Expression *> &arguments)
{
    return signature != nullptr && signature->HasRestParameter() &&
           !signature->RestVar()->TsType()->IsTupleType() && arguments.size() >= signature->MinArgCount();
}

// desc: Spec 1.2.1: 'Spread expression always copies values from original arrays.
// A callee changes elements of its own copy, but not elements of arrays used in the call'.
// To do so we have to complete lowering for call expressions with spread argument.
// Without spread argument we can skip the lowering except some cases.
static bool CanSkipRestArgsLowering(checker::Type *restParamType, bool isArrowType, bool hasSpreadArg)
{
    if (!hasSpreadArg) {
        if (!isArrowType && (restParamType->IsResizableArrayType() || restParamType->IsReadonlyArrayType())) {
            return false;
        }
        return true;
    }
    return false;
}

static void PreserveRestArgSmartTypes(public_lib::Context *context, ArenaVector<ir::Expression *> &copiedArguments)
{
    auto *allocator = context->allocator;
    for (auto *&arg : copiedArguments) {
        if (arg->IsIdentifier() && arg->TsType() != arg->Variable()->TsType()) {
            auto *const typeNode = context->AllocNode<ir::OpaqueTypeNode>(arg->TsType(), allocator);
            arg = context->AllocNode<ir::TSAsExpression>(arg, typeNode, false);
        }
    }
}

static ir::Expression *CreateRestArgsArray(public_lib::Context *context, ir::Expression *expr,
                                            CheckedInitializers &initializers, bool isArrowType = false)
{
    auto *allocator = context->allocator;
    auto *parser = context->parser;
    auto *checker = context->GetChecker();
    const auto &arguments = expr->IsCallExpression() ? expr->AsCallExpression()->Arguments()
                                                     : expr->AsNewClassInstanceExpression()->GetArguments();
    const auto *signature = expr->IsCallExpression() ? expr->AsCallExpression()->Signature()
                                                     : expr->AsNewClassInstanceExpression()->Signature();
    checker::Type *restParamType = signature->RestVar()->TsType();
    auto arrayTypeNode =
        checker->AllocNode<ir::OpaqueTypeNode>(checker->GetElementTypeOfArray(restParamType), allocator);
    const size_t numRegularParams = signature->Params().size();
    const size_t numExtraArgs = arguments.size() > numRegularParams ? arguments.size() - numRegularParams : 0;
    if (!restParamType->IsArrayType() && numExtraArgs == 0) {
        return parser->CreateFormattedExpression("new Array<@@T1>()", arrayTypeNode);
    }

    auto const prefixCount = std::min(numRegularParams, arguments.size());
    ArenaVector<ir::Expression *> copiedArguments(arguments.begin() + prefixCount, arguments.end(),
                                                  allocator->Adapter());
    bool hasSpreadArg = std::any_of(copiedArguments.begin(), copiedArguments.end(),
                                    [](ir::Expression *arg) { return arg->IsSpreadElement(); });
    if (CanSkipRestArgsLowering(restParamType, isArrowType, hasSpreadArg)) {
        return nullptr;
    }
    if (hasSpreadArg) {
        // FunctionR.invoke receives boxed elements. Its bridge constructs the ValueArray
        // when the arrow body declares a primitive rest array.
        auto *arrayType = isArrowType ? checker->CreateArrayType(checker->GetElementTypeOfArray(restParamType))
                                      : restParamType;
        auto *blockExpression = CreateSpreadLiteral(context, copiedArguments, arrayType, initializers);
        const lexer::SourceRange range = {copiedArguments.front()->Start(), copiedArguments.back()->End()};
        blockExpression->SetParent(arguments.back()->Parent());
        blockExpression->SetRange(range);
        return blockExpression;
    }

    //  NOTE (DZ): will be redundant after smart-types processing refactoring.
    //  Add cast to actual smart type to preserve it if required:
    PreserveRestArgSmartTypes(context, copiedArguments);
    // Rest arguments initialize fresh storage before the callee receives its readonly view.
    auto *storage = restParamType->IsArrayType() ? restParamType
                       : checker->CreateResizableArrayType(checker->GetElementTypeOfArray(restParamType));
    return CreateInitializedArray(context, copiedArguments, storage, expr->Range());
}

static ArenaVector<ir::Expression *> BuildRestCallArguments(public_lib::Context *context,
                                                            checker::Signature const *signature,
                                                            ArenaVector<ir::Expression *> const &arguments,
                                                            ir::Expression *restArgsArray)
{
    ES2PANDA_ASSERT(arguments.size() >= signature->MinArgCount());
    ArenaVector<ir::Expression *> result(context->Allocator()->Adapter());
    result.reserve(signature->ArgCount() + 1U);
    for (size_t i = 0; i < signature->ArgCount(); ++i) {
        // Omitted optional positions contain actual undefined values. Create
        // distinct syntax nodes and let ordinary checking establish their types.
        result.push_back(i < arguments.size() ? arguments[i] : context->AllocNode<ir::UndefinedLiteral>());
    }
    result.push_back(restArgsArray);
    return result;
}

static ir::CallExpression *RebuildCallExpression(public_lib::Context *context, ir::CallExpression *originalCall,
                                                 checker::Signature const *signature, ir::Expression *restArgsArray,
                                                 const CheckedInitializers &initializers)
{
    auto *allocator = context->allocator;
    auto *varbinder = context->GetChecker()->Binder();
    auto newArgs = BuildRestCallArguments(context, signature, originalCall->Arguments(), restArgsArray);

    auto *newCall = util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, originalCall->Callee(),
                                                                            std::move(newArgs), nullptr, false);
    ES2PANDA_ASSERT(newCall != nullptr);
    restArgsArray->SetParent(newCall);
    newCall->SetParent(originalCall->Parent());
    newCall->AddModifiers(originalCall->Modifiers());
    newCall->SetTypeParams(originalCall->TypeParams());

    SetSourceRangesRecursively(newCall, originalCall->Range());

    auto *scope = NearestScope(newCall->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, scope);
    CheckLoweredNode(context->GetChecker()->Binder(), context->GetChecker(), newCall, initializers);
    return newCall;
}

static ir::NewClassInstanceExpression *RebuildNewClassInstanceExpression(public_lib::Context *context,
                                                                         ir::NewClassInstanceExpression *originalCall,
                                                                         checker::Signature const *signature,
                                                                         ir::Expression *restArgsArray,
                                                                         const CheckedInitializers &initializers)
{
    auto *allocator = context->allocator;
    auto newArgs = BuildRestCallArguments(context, signature, originalCall->GetArguments(), restArgsArray);

    auto *newCall = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, originalCall->GetTypeRef(), std::move(newArgs));
    restArgsArray->SetParent(newCall);
    newCall->SetParent(originalCall->Parent());
    newCall->AddModifiers(originalCall->Modifiers());
    SetSourceRangesRecursively(newCall, originalCall->Range());

    auto *scope = NearestScope(newCall->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(context->GetChecker()->Binder(), scope);
    CheckLoweredNode(context->GetChecker()->Binder(), context->GetChecker(), newCall, initializers);
    return newCall;
}

// A declaration receives a fresh tuple. Calls through arrows pass the elements positionally.
static ir::SpreadElement *PackTupleRestArguments(public_lib::Context *context,
                                               checker::Signature const *signature,
                                               const ArenaVector<ir::Expression *> &arguments,
                                               CheckedInitializers &initializers)
{
    if (signature == nullptr || !signature->HasRestParameter() || !signature->RestVar()->TsType()->IsTupleType()) {
        return nullptr;
    }
    auto *allocator = context->allocator;
    auto *tupleType = signature->RestVar()->TsType();
    auto prefix = std::min(signature->ArgCount(), arguments.size());
    ArenaVector<ir::Expression *> elements(arguments.begin() + prefix, arguments.end(), allocator->Adapter());
    ir::Expression *value;
    if (elements.size() == 1 && elements.front()->IsSpreadElement()) {
        value = CreateSpreadLiteral(context, elements, tupleType, initializers);
    } else {
        ES2PANDA_ASSERT(elements.size() == tupleType->AsTupleType()->GetTupleSize());
        PreserveRestArgSmartTypes(context, elements);
        auto *tuple = context->AllocNode<ir::ArrayExpression>(std::move(elements), allocator);
        auto *type = context->AllocNode<ir::OpaqueTypeNode>(tupleType, allocator);
        value = context->AllocNode<ir::TSAsExpression>(tuple, type, false);
    }
    return util::NodeAllocator::ForceSetParent<ir::SpreadElement>(allocator, ir::AstNodeType::SPREAD_ELEMENT, allocator,
                                                                value);
}

static ir::NewClassInstanceExpression *TransformCallConstructWithRestArgs(ir::NewClassInstanceExpression *expr,
                                                                          public_lib::Context *context)
{
    checker::Signature const *signature = expr->Signature();
    CheckedInitializers initializers;
    if (auto *tuple = PackTupleRestArguments(context, signature, expr->GetArguments(), initializers); tuple != nullptr) {
        return RebuildNewClassInstanceExpression(context, expr, signature, tuple, initializers);
    }
    if (!ShouldProcessRestParameters(signature, expr->GetArguments())) {
        return expr;
    }

    auto *restArgsArray = CreateRestArgsArray(context, expr, initializers);
    if (restArgsArray == nullptr) {
        return expr;
    }

    auto arg =
        context->AllocNode<ir::SpreadElement>(ir::AstNodeType::SPREAD_ELEMENT, context->allocator, restArgsArray);
    return RebuildNewClassInstanceExpression(context, expr, signature, arg, initializers);
}

static ir::CallExpression *TransformCallExpressionWithRestArgs(ir::CallExpression *callExpr,
                                                               public_lib::Context *context)
{
    checker::Type *calleeType = context->GetChecker()->GetNormalizedType(callExpr->Callee()->TsType());
    if (calleeType == nullptr) {
        return callExpr;
    }

    // LEGACY manually bound calls may lack the selected arrow. Lambda lowering
    // also recognizes the callee type when choosing the invoke entry for those calls.
    bool const isArrowType = callExpr->ArrowView() != nullptr || calleeType->IsArrowType();
    checker::Signature const *signature = callExpr->Signature();
    if (signature == nullptr) {
        return callExpr;
    }

    CheckedInitializers initializers;
    if (!isArrowType) {
        if (auto *tuple = PackTupleRestArguments(context, signature, callExpr->Arguments(), initializers);
            tuple != nullptr) {
            return RebuildCallExpression(context, callExpr, signature, tuple, initializers);
        }
    }
    bool hasSpreadArg = std::any_of(callExpr->Arguments().begin(), callExpr->Arguments().end(),
                                    [](ir::Expression *arg) { return arg->IsSpreadElement(); });
    if (isArrowType && !hasSpreadArg) {
        return callExpr;
    }

    if (!ShouldProcessRestParameters(signature, callExpr->Arguments())) {
        return callExpr;
    }

    auto *restArgsArray = CreateRestArgsArray(context, callExpr, initializers, isArrowType);
    if (restArgsArray == nullptr) {
        return callExpr;
    }
    auto arg =
        context->AllocNode<ir::SpreadElement>(ir::AstNodeType::SPREAD_ELEMENT, context->allocator, restArgsArray);
    arg->SetRange(restArgsArray->Range());
    return RebuildCallExpression(context, callExpr, signature, arg, initializers);
}

bool RestArgsLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *node) -> AstNodePtr {
            if (node->IsCallExpression()) {
                return TransformCallExpressionWithRestArgs(node->AsCallExpression(), ctx);
            }
            if (node->IsNewClassInstanceExpression()) {
                return TransformCallConstructWithRestArgs(node->AsNewClassInstanceExpression(), ctx);
            }
            return node;
        });
    return true;
}
}  // namespace ark::es2panda::compiler
