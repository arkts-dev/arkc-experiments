/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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
#include "checker/types/type.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/expressions/binaryExpression.h"
#include "parser/parser.h"
#include "stringComparison.h"

namespace ark::es2panda::compiler {

static bool IsStringOrdering(ir::BinaryExpression const *expr)
{
    switch (expr->OperatorType()) {
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
            break;
        default:
            return false;
    }

    auto const *left = expr->Left()->TsType();
    auto const *right = expr->Right()->TsType();
    if (left == nullptr || right == nullptr) {
        return false;
    }

    auto const *operation = expr->OperationType();
    // Enum lowering also replaces string-valued enum operands with their
    // payloads. Its existing comparison metadata predates those replacements.
    return (operation != nullptr && operation->IsStringType()) ||
           (left->IsStringType() && right->IsStringType());
}

static void LowerStringOrdering(public_lib::Context *ctx, ir::BinaryExpression *expr)
{
    auto *comparison = ctx->parser->CreateFormattedExpression("@@E1.compareTo(@@E2)", expr->Left(), expr->Right());
    expr->SetLeft(comparison);
    expr->SetRight(ctx->parser->CreateFormattedExpression("0"));
    expr->SetTsType(nullptr);
    auto *checker = ctx->GetChecker();
    CheckLoweredNode(checker->Binder(), checker, expr);
}

bool StringComparisonLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder([this](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsBinaryExpression() && IsStringOrdering(node->AsBinaryExpression())) {
            LowerStringOrdering(Context(), node->AsBinaryExpression());
        }
        return node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
