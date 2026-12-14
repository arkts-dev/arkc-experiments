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
#include "checker/conditionFacts.h"
#include "checker/queryCacheScope.h"
#include "checker/typeNarrowing.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/semanticLint.h"
#include "compiler/lowering/util.h"
#include "generated/diagnostic.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/visitor/IterateAstVisitor.h"
#include "lexer/token/token.h"
#include "parser/program/program.h"

#include <variant>

namespace ark::es2panda::compiler {

static void WarnAboutTruthiness(checker::Checker *checker, const ir::Expression *test)
{
    if (test == nullptr || test->TsType() == nullptr || test->TsType()->IsTypeError() ||
        checker->Relation()->IsSubtypeOf(test->TsType(), checker->GlobalBooleanBuiltinType())) {
        return;
    }
    checker->LogDiagnostic(diagnostic::LINT_TRUTHINESS, test->Start());
}

static bool IsUnionMethodCall(const ir::CallExpression *call)
{
    if (!call->Callee()->IsMemberExpression() || call->Callee()->AsMemberExpression()->IsComputed()) {
        return false;
    }
    auto bindings = call->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors();
    return !bindings.empty() && std::holds_alternative<checker::SignatureMatch const *>(bindings[0].second);
}

static void WarnAboutNumericConversion(checker::Checker *checker, const ir::Expression *operand,
                                       const checker::Type *operation)
{
    if (operand->TsType() == nullptr) {
        return;
    }
    auto *type = checker->MaybeUnboxType(operand->TsType());
    if (!type->IsLongType() && !(type->IsIntType() && operation->IsFloatType())) {
        return;
    }
    if (operand->IsNumberLiteral() && operand->AsNumberLiteral()->Number().IsInteger()) {
        const auto &number = operand->AsNumberLiteral()->Number();
        if (operation->IsFloatType() ? number.IntegerFitsFloating<float>() : number.IntegerFitsFloating<double>()) {
            return;
        }
    }

    checker->LogDiagnostic(diagnostic::LINT_NUMERIC_PRECISION, {operation}, operand->Start());
}

static void CheckNumericOperation(checker::Checker *checker, const ir::BinaryExpression *binary)
{
    if (binary->IsLogical() || binary->IsEquality() || binary->OperationType() == nullptr) {
        return;
    }
    auto *operation = checker->MaybeUnboxType(binary->OperationType());
    if (operation->IsFloatType() || operation->IsDoubleType()) {
        WarnAboutNumericConversion(checker, binary->Left(), operation);
        WarnAboutNumericConversion(checker, binary->Right(), operation);
    }
}

static bool IsFloatingOperand(checker::Checker *checker, const ir::Expression *operand)
{
    auto *type = operand->TsType();
    if (type == nullptr) {
        return false;
    }
    auto const *bound = checker->Relation()->GetConversionBound(type);
    if (bound == nullptr) {
        return false;
    }
    if (bound->IsNumericEnumType()) {
        bound = bound->AsEnumType()->Underlying();
    }
    auto const *numeric = checker->MaybeUnboxType(bound);
    return numeric->IsFloatType() || numeric->IsDoubleType();
}

static void CheckBitwiseConversion(checker::Checker *checker, const ir::Expression *operation,
                                   lexer::TokenType token, const ir::Expression *left,
                                   const ir::Expression *right = nullptr)
{
    auto *type = operation->TsType();
    if (type == nullptr || type->IsTypeError() ||
        !(lexer::Token::IsBitwiseOperator(token) || lexer::Token::IsShiftOperator(token))) {
        return;
    }
    if (IsFloatingOperand(checker, left) || (right != nullptr && IsFloatingOperand(checker, right))) {
        checker->LogDiagnostic(diagnostic::LINT_FLOATING_POINT_BITWISE, operation->Start());
    }
}

namespace {

static bool IsRedundantCast(checker::Checker *checker, const ir::Expression *operand, const checker::Type *target)
{
    const auto *source = operand->TsType();
    while (operand->IsChainExpression()) {
        operand = operand->AsChainExpression()->GetExpression();
    }
    // Literal casts have their own typing rules. The cast target can also
    // influence the type of a lambda or conditional expression.
    if (operand->IsLiteral() || operand->IsTemplateLiteral() || operand->IsArrayExpression() ||
        operand->IsObjectExpression() || operand->IsArrowFunctionExpression() || operand->IsConditionalExpression()) {
        return false;
    }

    checker::QueryCacheScope proof;
    return checker->Relation()->IsIdenticalTo(source, target) && proof.IsComplete();
}

class SemanticLintVisitor final : public ir::visitor::IterateAstVisitor {
public:
    SemanticLintVisitor(checker::Checker *checker, const parser::Program *program) : checker_(checker), program_(program)
    {
    }

    void VisitIfStatement(ir::IfStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitWhileStatement(ir::WhileStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitDoWhileStatement(ir::DoWhileStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitForUpdateStatement(ir::ForUpdateStatement *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitConditionalExpression(ir::ConditionalExpression *node) override
    {
        VisitCondition(node, node->Test());
    }

    void VisitCallExpression(ir::CallExpression *node) override
    {
        if (IsSourceNode(node) && IsUnionMethodCall(node)) {
            checker_->LogDiagnostic(diagnostic::LINT_UNION_CALL, node->Start());
        }
        Iterate(node);
    }

    void VisitBooleanLiteral(ir::BooleanLiteral *node) override
    {
        // Constant folding precedes checking. Use the actual folded value
        // without evaluating the original operands a second time.
        auto *source = node->OriginalNode();
        if (source != nullptr && source->IsBinaryExpression() && source->AsBinaryExpression()->IsEquality() &&
            IsSourceNode(source)) {
            WarnConstantCondition(source, node->Value());
        }
    }

    void VisitTSAsExpression(ir::TSAsExpression *node) override
    {
        auto *source = node->Expr()->TsType();
        auto *target = node->TsType();
        if (IsSourceNode(node) && node->OriginalNode() == nullptr && !IsSyntheticIdentifier(node->Expr()) &&
            source != nullptr && target != nullptr && !checker::ContainsTypeError(source) &&
            !checker::ContainsTypeError(target)) {
            if (IsRedundantCast(checker_, node->Expr(), target)) {
                checker_->LogDiagnostic(diagnostic::LINT_REDUNDANT_CAST, node->Start());
            } else if (!source->IsNeverType()) {
                checker::QueryCacheScope proof;
                auto *accepted = checker::NarrowByCast(checker_, source, target);
                if (accepted != nullptr && accepted->IsNeverType() && proof.IsComplete()) {
                    checker_->LogDiagnostic(diagnostic::LINT_IMPOSSIBLE_CAST, {source, target}, node->Start());
                }
            }
        }
        Iterate(node);
    }

    void VisitBinaryExpression(ir::BinaryExpression *node) override
    {
        if (IsSourceNode(node)) {
            if ((node->IsEquality() || node->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) &&
                !IsSyntheticIdentifier(node->Left()) && !IsSyntheticIdentifier(node->Right())) {
                checker::QueryCacheScope proof;
                auto result = checker::GetKnownComparisonResult(checker_, node);
                if (result.has_value() && proof.IsComplete()) {
                    WarnConstantCondition(node, *result);
                }
            } else if (node->IsLogicalExtended()) {
                WarnAboutTruthiness(checker_, node->Left());
            }
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Left(), node->Right());
            CheckNumericOperation(checker_, node);
        }
        Iterate(node);
    }

    void VisitAssignmentExpression(ir::AssignmentExpression *node) override
    {
        if (IsSourceNode(node)) {
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Left(), node->Right());
        }
        Iterate(node);
    }

    void VisitUnaryExpression(ir::UnaryExpression *node) override
    {
        if (IsSourceNode(node)) {
            if (node->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
                WarnAboutTruthiness(checker_, node->Argument());
            }
            CheckBitwiseConversion(checker_, node, node->OperatorType(), node->Argument());
        }
        Iterate(node);
    }

private:
    void WarnConstantCondition(const ir::AstNode *node, bool value)
    {
        checker_->LogDiagnostic(diagnostic::LINT_CONSTANT_CONDITION, {value ? "true" : "false"}, node->Start());
    }

    bool IsSourceNode(const ir::AstNode *node) const
    {
        return node->Start().Program() == program_ && node->Start().index != node->End().index;
    }

    void VisitCondition(ir::AstNode *node, const ir::Expression *test)
    {
        if (IsSourceNode(node)) {
            WarnAboutTruthiness(checker_, test);
        }
        Iterate(node);
    }

    checker::Checker *const checker_;
    const parser::Program *const program_;
};

}  // namespace

bool SemanticLint::PerformForProgram(parser::Program *program)
{
    if (!Options()->IsEtsSemanticLint() || Options()->IsParseOnly()) {
        return true;
    }

    SemanticLintVisitor visitor(Context()->GetChecker(), program);
    visitor.Iterate(program->Ast());
    return true;
}

}  // namespace ark::es2panda::compiler
