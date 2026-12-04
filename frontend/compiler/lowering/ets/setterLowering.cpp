/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#include "checker/types/ets/methodType.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/opaqueTypeNode.h"
#include "setterLowering.h"

namespace ark::es2panda::compiler {

static bool IsSetterCallOrSetExpression(const ir::Expression *const expr)
{
    if (!expr->IsMemberExpression() && !expr->IsIdentifier()) {
        return false;
    }

    auto *const variable = expr->IsMemberExpression() ? expr->AsMemberExpression()->Property()->Variable()
                                                      : expr->AsIdentifier()->Variable();
    if (checker::Checker::IsVariableGetterSetter(variable)) {
        ES2PANDA_ASSERT(variable != nullptr && variable->TsType() != nullptr);
        return variable->TsType()->IsMethodType() && variable->TsType()->AsMethodType()->HasSetter();
    }

    if (expr->IsIdentifier()) {
        return false;
    }
    const auto *memberExpr = expr->AsMemberExpression();
    // We are already checking the left side of an assignment expression, so the condition below will only match for
    // set expressions, but not get expressions
    const auto isSetExpression = [](const ir::MemberExpression *const possibleSetExpr) {
        return possibleSetExpr->Kind() == ir::MemberExpressionKind::ELEMENT_ACCESS &&
               possibleSetExpr->ObjType() != nullptr;
    };

    return isSetExpression(memberExpr);
}

static ir::Expression *TransformSetterCall(public_lib::Context *ctx,
                                           ir::AssignmentExpression *const assignmentExpression)
{
    auto *const allocator = ctx->Allocator();
    auto *const parser = ctx->parser;

    auto *value = Gensym(ctx);
    auto *type = ctx->AllocNode<ir::OpaqueTypeNode>(assignmentExpression->TsType(), allocator);
    // Evaluate the receiver and index before the RHS. Save the converted argument
    // so the assignment can yield it even when the setter itself returns void.
    return parser->CreateFormattedExpression("let @@I1: @@T2; @@E3 = (@@I4 = @@E5); @@I6;", value, type,
                                             assignmentExpression->Left(), value->Clone(allocator, nullptr),
                                             assignmentExpression->Right(), value->Clone(allocator, nullptr));
}

bool SetterLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *const node) {
            if (!node->IsAssignmentExpression() ||
                !IsSetterCallOrSetExpression(node->AsAssignmentExpression()->Left())) {
                return node;
            }

            // NOTE (smartin): heuristics could be applied here, to only make the transformation when the result of the
            // call expression is reused. Now we'll transform every setter call, often BCO will take care of them.

            auto *checker = ctx->GetChecker();
            auto *assignmentExpr = node->AsAssignmentExpression();
            ir::AstNode *loweringResult = TransformSetterCall(ctx, assignmentExpr);
            loweringResult->SetParent(assignmentExpr->Parent());
            loweringResult->SetRange(assignmentExpr->Range());
            RefineSourceRanges(loweringResult);

            auto *const scope = NearestScope(assignmentExpr);
            auto expressionCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);
            ScopesInitPhase::RunExternalNode(loweringResult, checker->Binder());
            checker->Binder()->ResolveReferencesForScopeWithContext(loweringResult, scope);
            checker::FlowScope flow(checker->Analyzer());
            checker->Analyzer().CheckNode(loweringResult);

            return loweringResult;
        });

    return true;
}

}  // namespace ark::es2panda::compiler
