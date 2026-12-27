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

#include "checker/constantValue.h"

#include "checker/constantOperations.h"
#include "generated/diagnostic.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/templateLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "lexer/token/token.h"

#include <algorithm>
#include <cmath>
#include <string>

namespace ark::es2panda::checker::constant {

using lexer::Number;
using util::StringView;
using Token = lexer::TokenType;

std::optional<Value> FromLiteral(const ir::Expression *expr)
{
    if (expr->IsNumberLiteral()) {
        auto const &number = expr->AsNumberLiteral()->Number();
        if (number.ConversionError()) {
            return std::nullopt;
        }
        return number;
    }
    if (expr->IsBooleanLiteral()) {
        return expr->AsBooleanLiteral()->Value();
    }
    if (expr->IsStringLiteral()) {
        return expr->AsStringLiteral()->Str();
    }
    if (expr->IsCharLiteral()) {
        return expr->AsCharLiteral()->Char();
    }
    if (expr->IsBigIntLiteral()) {
        return BigInt {expr->AsBigIntLiteral()->Str()};
    }
    if (expr->IsNullLiteral()) {
        return Null {};
    }
    if (expr->IsUndefinedLiteral()) {
        return Undefined {};
    }
    return std::nullopt;
}

bool Truthy(const Value &value)
{
    if (auto *number = std::get_if<Number>(&value)) {
        return !number->IsZero() && !(number->IsReal() && std::isnan(number->GetDouble()));
    }
    if (auto *text = std::get_if<StringView>(&value)) {
        return !text->Empty();
    }
    if (auto *boolean = std::get_if<bool>(&value)) {
        return *boolean;
    }
    if (auto *ch = std::get_if<char16_t>(&value)) {
        return *ch != 0;
    }
    if (auto *integer = std::get_if<BigInt>(&value)) {
        return integer->spelling != "0";
    }
    return false;
}

// Only decimal spellings are supported for compile-time bigint interpolation and equality.
static std::optional<std::string> Decimal(BigInt integer)
{
    auto text = integer.spelling.Utf8();
    bool negative = !text.empty() && text.front() == '-';
    if (negative || (!text.empty() && text.front() == '+')) {
        text.remove_prefix(1);
    }
    std::string result;
    bool seenDigit = false;
    for (char ch : text) {
        if (ch == '_') {
            continue;
        }
        if (ch < '0' || ch > '9') {
            return std::nullopt;
        }
        seenDigit = true;
        if (ch != '0' || !result.empty()) {
            result.push_back(ch);
        }
    }
    if (!seenDigit) {
        return std::nullopt;
    }
    if (result.empty()) {
        return "0";
    }
    if (negative) {
        result.insert(result.begin(), '-');
    }
    return result;
}

static std::optional<std::string> ToString(const Value &value)
{
    if (auto *string = std::get_if<StringView>(&value)) {
        return std::string(string->Utf8());
    }
    if (auto *number = std::get_if<Number>(&value)) {
        return ir::NumberLiteral::Format(*number);
    }
    if (auto *boolean = std::get_if<bool>(&value)) {
        return *boolean ? "true" : "false";
    }
    if (auto *integer = std::get_if<BigInt>(&value)) {
        return Decimal(*integer);
    }
    return std::nullopt;
}

static Evaluation EvaluateString(ArenaAllocator *allocator, const ir::TemplateLiteral *literal, Span<const Value> args)
{
    std::string text;
    auto count = literal == nullptr ? 0U : literal->Quasis().size();
    for (size_t i = 0; i < std::max(count, args.size()); ++i) {
        if (i < count) {
            text += literal->Quasis()[i]->Cooked().Utf8();
        }
        if (i < args.size()) {
            if (std::holds_alternative<char16_t>(args[i])) {
                return {std::nullopt, &diagnostic::CHAR_TO_STR_CONVERSION};
            }
            auto part = ToString(args[i]);
            if (!part) {
                return {};
            }
            text += *part;
        }
    }
    return {util::UString(text, allocator).View()};
}

static Evaluation Numeric(const ir::BinaryExpression *expr, const Number &lhs, const Number &rhs)
{
    auto op = expr->OperatorType();
    if (expr->IsOrderedComparison() || expr->IsEquality()) {
        return {Compare(op, lhs, rhs)};
    }
    if (lexer::Token::IsBitwiseOperator(op) || lexer::Token::IsShiftOperator(op)) {
        return {Bitwise(op, lhs, rhs)};
    }
    switch (op) {
        case Token::PUNCTUATOR_PLUS:
        case Token::PUNCTUATOR_MINUS:
        case Token::PUNCTUATOR_MULTIPLY:
        case Token::PUNCTUATOR_DIVIDE:
        case Token::PUNCTUATOR_MOD:
        case Token::PUNCTUATOR_EXPONENTIATION: {
            auto result = Arithmetic(op, lhs, rhs);
            if (!result) {
                return {std::nullopt, &diagnostic::DIVISION_BY_ZERO};
            }
            return {*result};
        }
        default:
            return {};
    }
}

static Evaluation CompareValues(const ir::BinaryExpression *expr, const Value &left, const Value &right)
{
    auto op = expr->OperatorType();
    if (left.index() == right.index()) {
        if (auto *text = std::get_if<StringView>(&left)) {
            return {Compare(op, *text, std::get<StringView>(right))};
        }
        if (auto *boolean = std::get_if<bool>(&left)) {
            return {Compare(op, *boolean, std::get<bool>(right))};
        }
        if (auto *ch = std::get_if<char16_t>(&left)) {
            return {Compare(op, *ch, std::get<char16_t>(right))};
        }
    }
    if (expr->IsEquality() &&
        ((std::holds_alternative<Number>(left) && std::holds_alternative<char16_t>(right)) ||
         (std::holds_alternative<char16_t>(left) && std::holds_alternative<Number>(right)))) {
        return {op == Token::PUNCTUATOR_NOT_EQUAL || op == Token::PUNCTUATOR_NOT_STRICT_EQUAL};
    }
    return {std::nullopt, &diagnostic::WRONG_OPERAND_TYPE_FOR_BINARY_EXPRESSION};
}

static Evaluation Binary(ArenaAllocator *allocator, const ir::BinaryExpression *expr, Span<const Value> args)
{
    auto const &left = args[0];
    auto const &right = args[1];
    auto op = expr->OperatorType();
    if (expr->IsLogicalExtended()) {
        bool takeRight = Truthy(left) == (op == Token::PUNCTUATOR_LOGICAL_AND);
        return {takeRight ? right : left};
    }
    if (std::holds_alternative<BigInt>(left) || std::holds_alternative<BigInt>(right)) {
        if (expr->IsEquality() && left.index() == right.index()) {
            auto a = Decimal(std::get<BigInt>(left));
            auto b = Decimal(std::get<BigInt>(right));
            if (a && b) {
                return {Compare(op, *a, *b)};
            }
        }
        return {};
    }
    if (std::holds_alternative<Number>(left) && std::holds_alternative<Number>(right)) {
        return Numeric(expr, std::get<Number>(left), std::get<Number>(right));
    }
    if (op == Token::PUNCTUATOR_PLUS &&
        (std::holds_alternative<StringView>(left) || std::holds_alternative<StringView>(right))) {
        return EvaluateString(allocator, nullptr, args);
    }
    if (std::holds_alternative<bool>(left) && std::holds_alternative<bool>(right)) {
        auto a = std::get<bool>(left);
        auto b = std::get<bool>(right);
        if (op == Token::PUNCTUATOR_BITWISE_AND) {
            return {a && b};
        }
        if (op == Token::PUNCTUATOR_BITWISE_OR) {
            return {a || b};
        }
        if (op == Token::PUNCTUATOR_BITWISE_XOR) {
            return {a != b};
        }
    }
    if (expr->IsOrderedComparison() || expr->IsEquality()) {
        return CompareValues(expr, left, right);
    }
    return {std::nullopt, &diagnostic::WRONG_OPERAND_TYPE_FOR_BINARY_EXPRESSION};
}

Evaluation Evaluate(ArenaAllocator *allocator, const ir::Expression *expr, Span<const Value> operands)
{
    if (expr->IsBinaryExpression()) {
        ES2PANDA_ASSERT(operands.size() == 2U);
        return Binary(allocator, expr->AsBinaryExpression(), operands);
    }
    if (expr->IsUnaryExpression()) {
        ES2PANDA_ASSERT(operands.size() == 1U);
        auto op = expr->AsUnaryExpression()->OperatorType();
        if (op == Token::PUNCTUATOR_EXCLAMATION_MARK) {
            return {!Truthy(operands[0])};
        }
        if (auto *operand = std::get_if<Number>(&operands[0])) {
            return {Unary(op, *operand)};
        }
        if (std::holds_alternative<BigInt>(operands[0])) {
            return {};
        }
        return {std::nullopt, &diagnostic::WRONG_OPERAND_TYPE_FOR_UNARY_EXPRESSION};
    }
    if (expr->IsConditionalExpression()) {
        ES2PANDA_ASSERT(operands.size() == 3U);
        return {Truthy(operands[0]) ? operands[1] : operands[2U]};
    }
    if (expr->IsTemplateLiteral()) {
        return EvaluateString(allocator, expr->AsTemplateLiteral(), operands);
    }
    return {};
}

}  // namespace ark::es2panda::checker::constant
