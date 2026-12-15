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

#include "bigintLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/literals/bigIntLiteral.h"

namespace ark::es2panda::compiler {

std::string_view BigIntLowering::Name() const
{
    return "BigIntLowering";
}

static ir::Expression *CreateBigInt(public_lib::Context *ctx, ir::BigIntLiteral *literal)
{
    auto parser = ctx->parser;
    auto checker = ctx->GetChecker();

    // This will change the bigint literal node into the new class instance expression:
    // 123456n => new BigInt("123456")
    std::string src {"new "};
    src += Signatures::BUILTIN_BIGINT_CLASS;
    src += "(\"";
    src += literal->Str().Utf8();
    src += "\")";
    auto loweringResult = parser->CreateExpression(src);
    loweringResult->SetParent(literal->Parent());
    ScopesInitPhase::RunExternalNode(loweringResult, checker->Binder());
    checker->Binder()->ResolveReferencesForScope(loweringResult, NearestScope(loweringResult));
    checker->Analyzer().CheckNode(loweringResult);
    return loweringResult;
}

static void LowerBigIntOrdering(public_lib::Context *ctx, ir::BinaryExpression *expr)
{
    if (expr->OperationType() == nullptr || !expr->OperationType()->IsBigIntType()) {
        return;
    }
    auto *left = expr->Left();
    auto *right = expr->Right();
    bool const leftBig = left->TsType()->IsBigIntType();
    if (leftBig == right->TsType()->IsBigIntType()) {
        return;
    }
    auto *bigint = leftBig ? left : right;
    auto *number = leftBig ? right : left;
    auto *checker = ctx->GetChecker();
    bool const floating = checker->CheckIfFloatingPoint(number->TsType());
    // LEGACY: mixed bigint ordering rounds the bigint for comparison
    // with a float. For example, 9007199254740993n can compare <= 2^53.
    // The exact fixed-width comparison rule does not cover bigint.
    auto *operand = floating ? bigint : number;
    auto *converted = ctx->parser->CreateFormattedExpression(floating ? "@@E1.doubleValue()" : "new BigInt(@@E1)",
                                                            operand->Clone(ctx->Allocator(), nullptr)->AsExpression());
    converted->SetRange(operand->Range());
    converted->SetParent(expr);
    ScopesInitPhase::RunExternalNode(converted, checker->Binder());
    checker->Binder()->ResolveReferencesForScope(converted, NearestScope(converted));
    if (operand == left) {
        expr->SetLeft(converted);
    } else {
        expr->SetRight(converted);
    }
    expr->SetTsType(nullptr);
    checker->Analyzer().CheckNode(expr);
}

bool BigIntLowering::PerformForProgram(parser::Program *const program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *ast) -> ir::AstNode * {
            if (ast->IsBigIntLiteral() && ast->Parent() != nullptr && ast->Parent()->IsClassProperty()) {
                return CreateBigInt(ctx, ast->AsBigIntLiteral());
            }

            if (ast->IsBinaryExpression() && ast->AsBinaryExpression()->IsOrderedComparison()) {
                LowerBigIntOrdering(ctx, ast->AsBinaryExpression());
            }

            return ast;
        });

    return true;
}

}  // namespace ark::es2panda::compiler
