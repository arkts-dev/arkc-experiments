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
#include "checker/types/ets/enumType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/semanticLint.h"
#include "generated/diagnostic.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/whileStatement.h"
#include "lexer/token/token.h"

#include <variant>

namespace ark::es2panda::compiler {

static const ir::Expression *TestOperand(const ir::AstNode *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::IF_STATEMENT:
            return node->AsIfStatement()->Test();
        case ir::AstNodeType::WHILE_STATEMENT:
            return node->AsWhileStatement()->Test();
        case ir::AstNodeType::DO_WHILE_STATEMENT:
            return node->AsDoWhileStatement()->Test();
        case ir::AstNodeType::FOR_UPDATE_STATEMENT:
            return node->AsForUpdateStatement()->Test();
        case ir::AstNodeType::CONDITIONAL_EXPRESSION:
            return node->AsConditionalExpression()->Test();
        case ir::AstNodeType::BINARY_EXPRESSION:
            return node->AsBinaryExpression()->IsLogicalExtended() ? node->AsBinaryExpression()->Left() : nullptr;
        case ir::AstNodeType::UNARY_EXPRESSION: {
            auto *unary = node->AsUnaryExpression();
            return unary->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK ? unary->Argument() : nullptr;
        }
        default:
            return nullptr;
    }
}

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

bool SemanticLint::PerformForProgram(parser::Program *program)
{
    if (!Options()->IsEtsSemanticLint() || Options()->IsParseOnly()) {
        return true;
    }

    auto *checker = Context()->GetChecker();
    program->Ast()->IterateRecursively([checker, program](const ir::AstNode *node) {
        if (node->Start().Program() != program || node->Start().index == node->End().index) {
            return;
        }
        WarnAboutTruthiness(checker, TestOperand(node));
        if (node->IsCallExpression() && IsUnionMethodCall(node->AsCallExpression())) {
            checker->LogDiagnostic(diagnostic::LINT_UNION_CALL, node->Start());
        } else if (node->IsBinaryExpression()) {
            auto const *binary = node->AsBinaryExpression();
            CheckBitwiseConversion(checker, binary, binary->OperatorType(), binary->Left(), binary->Right());
            CheckNumericOperation(checker, binary);
        } else if (node->IsAssignmentExpression()) {
            auto const *assignment = node->AsAssignmentExpression();
            CheckBitwiseConversion(checker, assignment, assignment->OperatorType(), assignment->Left(),
                                   assignment->Right());
        } else if (node->IsUnaryExpression()) {
            auto const *unary = node->AsUnaryExpression();
            CheckBitwiseConversion(checker, unary, unary->OperatorType(), unary->Argument());
        }
    });
    return true;
}

}  // namespace ark::es2panda::compiler
