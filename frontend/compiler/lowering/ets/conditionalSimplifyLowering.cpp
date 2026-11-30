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
#include "checker/semanticAnalyzerHelpers.h"
#include "compiler/lowering/util.h"
#include "conditionalSimplifyLowering.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsNonNullExpression.h"
#include "parser/parser.h"

#include <utility>

namespace ark::es2panda::compiler {

static bool IsEnumOperandInParentBinaryExpression(ir::ConditionalExpression *const expr,
                                                  const checker::Type *const replacementType)
{
    if (!replacementType->IsEnumType()) {
        return false;
    }

    auto *const parent = expr->Parent();
    if (parent == nullptr || !parent->IsBinaryExpression()) {
        return false;
    }

    auto *const binary = parent->AsBinaryExpression();
    return binary->Left() == expr || binary->Right() == expr;
}

static bool IsSafeIdentifierLikeExpr(const ir::Expression *expr)
{
    // A non-null assertion can throw. Its operand being a local identifier
    // does not make erasing the assertion (and its exception) safe.
    if (!expr->IsIdentifier()) {
        return false;
    }
    auto *const declarationNode = DeclarationFromIdentifier(expr->AsIdentifier());
    if (declarationNode == nullptr) {
        return false;
    }

    // Field/global reads may initialize a class or perform a checked load.
    return declarationNode->IsIdentifier() && declarationNode->Parent() != nullptr &&
           declarationNode->Parent()->IsVariableDeclarator();
}

static bool IsSafeToEraseConstantTest(const ir::Expression *const test)
{
    if (IsSafeIdentifierLikeExpr(test)) {
        return true;
    }

    if (test->IsLiteral()) {
        return true;
    }

    if (!test->IsBinaryExpression()) {
        return false;
    }

    auto *const binary = test->AsBinaryExpression();
    if (!binary->IsEquality()) {
        return false;
    }

    if (binary->Left()->IsNullLiteral() || binary->Left()->IsUndefinedLiteral()) {
        return IsSafeIdentifierLikeExpr(binary->Right());
    }
    if (binary->Right()->IsNullLiteral() || binary->Right()->IsUndefinedLiteral()) {
        return IsSafeIdentifierLikeExpr(binary->Left());
    }

    return false;
}

static ir::AstNode *SimplifyConditional(public_lib::Context *context, ir::ConditionalExpression *const expr)
{
    auto *checker = context->GetChecker();
    // LEGACY type-known tests can discard an arm even when equality can observe an
    // undefined reference argument passed by reflection.
    auto const testValue = checker::TryResolveConditionalTestValue(checker, expr->Test());
    if (!testValue.has_value()) {
        return expr;
    }

    auto *const replacement = testValue.value() ? expr->Consequent() : expr->Alternate();
    auto *const replacementType = replacement->TsType();
    auto *const conditionalType = expr->TsType();
    if (replacementType == nullptr || conditionalType == nullptr ||
        !checker->IsTypeIdenticalTo(replacementType, conditionalType)) {
        return expr;
    }
    if (IsSafeToEraseConstantTest(expr->Test()) && !IsEnumOperandInParentBinaryExpression(expr, replacementType)) {
        replacement->SetParent(expr->Parent());
        return replacement;
    }
    // A type-known condition can still call, initialize a class, or throw.
    // Preserve its full evaluation, but never emit the untaken arm: body checking
    // may have suppressed diagnostics there and left no valid member binding.
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(expr));
    ArenaVector<ir::Statement *> statements(context->allocator->Adapter());
    statements.push_back(context->parser->CreateFormattedStatement("@@E1;", expr->Test()));
    statements.push_back(context->parser->CreateFormattedStatement("@@E1;", replacement));
    auto *result = context->AllocNode<ir::BlockExpression>(std::move(statements));
    result->SetParent(expr->Parent());
    result->SetRange(expr->Range());
    CheckLoweredNode(checker->Binder(), checker, result);
    return result;
}

bool ConditionalSimplifyLowering::PerformForProgram(parser::Program *program)
{
    auto *const context = Context();
    program->Ast()->TransformChildrenRecursively([context](ir::AstNode *const node) {
        if (!node->IsConditionalExpression()) {
            return node;
        }
        return SimplifyConditional(context, node->AsConditionalExpression());
    });

    return true;
}

}  // namespace ark::es2panda::compiler
