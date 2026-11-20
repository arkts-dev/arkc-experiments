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

#include "checker/checker.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/type.h"
#include "compiler/lowering/util.h"
#include "enumPostCheckLowering.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "util/es2pandaMacros.h"

#include <string_view>
#include <utility>

namespace ark::es2panda::compiler {

static ir::CallExpression *CallInstanceEnumMethod(public_lib::Context *ctx, std::string_view methodName,
                                                  ir::Expression *thisArg)
{
    auto methodId = ctx->AllocNode<ir::Identifier>(methodName, ctx->Allocator());
    auto callee = ctx->AllocNode<ir::MemberExpression>(thisArg, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                       false, false);

    ArenaVector<ir::Expression *> callArguments({}, ctx->Allocator()->Adapter());
    auto callExpr = ctx->AllocNode<ir::CallExpression>(callee, std::move(callArguments), nullptr, false);
    callExpr->SetRange(thisArg->Range());
    return callExpr;
}

static ir::CallExpression *CreateCallInstanceEnumExpression(public_lib::Context *ctx, ir::AstNode *const node,
                                                            std::string_view methodName)
{
    ES2PANDA_ASSERT(node->IsExpression());
    auto expr = node->AsExpression();
    auto parent = expr->Parent();

    auto *callExpr = CallInstanceEnumMethod(ctx, methodName, expr);
    callExpr->SetParent(parent);

    // Let normal member lookup instantiate the declared enum bound and select
    // valueOf/ordinal on the actual source expression, including a normalized
    // union or a symbolic parameter. Do not fabricate a receiver/signature view.
    CheckLoweredNode(ctx->GetChecker()->Binder(), ctx->GetChecker(), callExpr);
    return callExpr;
}

static auto *InlineValueOf(ir::MemberExpression *enumMemberRef, ArenaAllocator *allocator)
{
    auto key = enumMemberRef->Property()->AsIdentifier()->Name().Utf8();
    auto enumType = enumMemberRef->TsType()->AsEnumType();
    auto ord = enumType->GetOrdinalFromMemberName(key);
    auto origLiteral = enumType->GetValueLiteralFromOrdinal(ord);
    auto literal = origLiteral->Clone(allocator, enumMemberRef->Parent())->AsExpression();
    literal->SetTsType(enumType->Underlying());
    literal->SetRange(enumMemberRef->Range());
    if (literal->IsNumberLiteral()) {
        literal->AsNumberLiteral()->SetNarrowingBlocked();
    }
    return literal;
}

static void InvalidateConditionalValue(ir::AstNode *parent, ir::AstNode *replaced)
{
    if (parent == nullptr || !parent->IsConditionalExpression()) {
        return;
    }
    auto *conditional = parent->AsConditionalExpression();
    if (conditional->Consequent() == replaced || conditional->Alternate() == replaced) {
        // Recompute after the visitor has installed both rewritten children.
        // A union of their types is not the conditional's result: ordinary
        // checking may select a common numeric type and require value widening.
        conditional->SetTsType(nullptr);
        conditional->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

static ir::AstNode *GenerateValueOfCall(public_lib::Context *ctx, ir::AstNode *const node)
{
    node->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    if (!node->IsExpression()) {
        return node;
    }
    // LEGACY malformed annotation: declaration parameters can still carry an
    // expression-conversion flag. They do not evaluate a runtime value here.
    // Default/call construction must retire that stale annotation at its source.
    if (node->IsParameterExpression()) {
        return node;
    }
    if (node->AsExpression()->TsType()->IsTypeError()) {
        return node;
    }
    auto *source = node->AsExpression()->TsType();

    auto *parent = node->Parent();
    ir::Expression *value = source->IsEnumType() && source->AsEnumType()->NodeIsEnumLiteral(node->AsExpression()) &&
                                    source->AsEnumType()->EnumAnnotedType() == nullptr
                                ? InlineValueOf(node->AsMemberExpression(), ctx->Allocator())
                                : CreateCallInstanceEnumExpression(ctx, node, checker::EnumType::VALUE_OF_METHOD_NAME);
    InvalidateConditionalValue(parent, node);
    return value;
}

static ir::SwitchStatement *GenerateGetOrdinalCallForSwitch(public_lib::Context *ctx, ir::SwitchStatement *const node)
{
    auto *discrminant =
        CreateCallInstanceEnumExpression(ctx, node->Discriminant(), checker::EnumType::GET_ORDINAL_METHOD_NAME);
    node->SetDiscriminant(discrminant);

    for (auto *ele : node->Cases()) {
        // Default case will not handle.
        if (ele->Test() == nullptr) {
            continue;
        }
        auto *newTest = CreateCallInstanceEnumExpression(ctx, ele->Test(), checker::EnumType::GET_ORDINAL_METHOD_NAME);
        ele->SetTest(newTest);
    }
    return node;
}

bool EnumPostCheckLoweringPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder(
        // clang-format off
        [this](ir::AstNode *const node) -> ir::AstNode* {
            if (node->IsConditionalExpression() && node->AsConditionalExpression()->TsType() == nullptr) {
                CheckLoweredNode(Context()->GetChecker()->Binder(), Context()->GetChecker(), node);
            }
            if (node->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF)) {
                return GenerateValueOfCall(Context(), node);
            }
            if (node->IsSwitchStatement() && (node->AsSwitchStatement()->Discriminant()->TsType() != nullptr) &&
                node->AsSwitchStatement()->Discriminant()->TsType()->IsEnumType()) {
                return GenerateGetOrdinalCallForSwitch(Context(), node->AsSwitchStatement());
            }
            return node;
        });
    // clang-format on
    return true;
}

}  // namespace ark::es2panda::compiler
