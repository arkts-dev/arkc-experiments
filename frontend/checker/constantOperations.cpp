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

#include "checker/constantOperations.h"

#include "lexer/token/token.h"
#include "libarkbase/utils/bit_utils.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <type_traits>

namespace ark::es2panda::checker::constant {

using lexer::Number;
using Rank = Number::TypeRank;
using Token = lexer::TokenType;

template <typename T>
static std::optional<Number> Converted(const Number &number)
{
    if (!number.CanGetValue<T>()) {
        return std::nullopt;
    }
    if constexpr (std::is_floating_point_v<T>) {
        return Number(number.IsNegativeZero() && number.IsZero() ? -T {0} : number.GetValue<T>());
    } else {
        Number result(number.GetValue<T>());
        result.SetNegativeZero(number.IsNegativeZero() && result.IsZero());
        return result;
    }
}

std::optional<Number> Convert(const Number &value, Rank target)
{
    if (value.GetTypeRank() == target) {
        return value;
    }
    switch (target) {
        case Rank::INT8:
            return Converted<int8_t>(value);
        case Rank::INT16:
            return Converted<int16_t>(value);
        case Rank::INT32:
            return Converted<int32_t>(value);
        case Rank::INT64:
            return Converted<int64_t>(value);
        case Rank::FLOAT:
            return Converted<float>(value);
        case Rank::DOUBLE:
            return Converted<double>(value);
        case Rank::INVALID:
            return std::nullopt;
    }
    ES2PANDA_UNREACHABLE();
}

template <typename Integer>
static Integer BitwiseOperand(const Number &number)
{
    return number.IsReal() ? CastFloatToInt<double, Integer>(number.GetDouble())
                           : number.GetValueAndCastTo<Integer>();
}

static bool IsWide(Rank rank)
{
    return rank == Rank::INT64 || rank == Rank::DOUBLE;
}

Number Unary(Token op, const Number &operand)
{
    if (op == Token::PUNCTUATOR_PLUS) {
        return operand;
    }
    if (op == Token::PUNCTUATOR_TILDE) {
        return IsWide(operand.GetTypeRank()) ? Number(~static_cast<uint64_t>(BitwiseOperand<int64_t>(operand)))
                                             : Number(~static_cast<uint32_t>(BitwiseOperand<int32_t>(operand)));
    }
    ES2PANDA_ASSERT(op == Token::PUNCTUATOR_MINUS);
    if (operand.IsDouble()) {
        return Number(-operand.GetDouble());
    }
    if (operand.IsFloat()) {
        return Number(-operand.GetFloat());
    }
    // Unsigned subtraction also covers the most negative signed integer.
    Number result = operand.IsLong() ? Number(uint64_t {0} - static_cast<uint64_t>(operand.GetLong()))
                                     : Number(uint32_t {0} - static_cast<uint32_t>(operand.GetInt()));
    result.SetNegativeZero(operand.IsZero() && !operand.IsNegativeZero());
    return result;
}

template <typename T>
static std::optional<Number> IntegerArithmetic(Token op, T left, T right)
{
    T result;
    switch (op) {
        case Token::PUNCTUATOR_PLUS:
            __builtin_add_overflow(left, right, &result);
            return Number(result);
        case Token::PUNCTUATOR_MINUS:
            __builtin_sub_overflow(left, right, &result);
            return Number(result);
        case Token::PUNCTUATOR_MULTIPLY:
            __builtin_mul_overflow(left, right, &result);
            return Number(result);
        case Token::PUNCTUATOR_DIVIDE:
        case Token::PUNCTUATOR_MOD:
            if (right == 0) {
                return std::nullopt;
            }
            if (left == std::numeric_limits<T>::min() && right == -1) {
                return Number(op == Token::PUNCTUATOR_DIVIDE ? left : T {0});
            }
            return Number(op == Token::PUNCTUATOR_DIVIDE ? left / right : left % right);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

template <typename T>
static Number RealArithmetic(Token op, T left, T right)
{
    switch (op) {
        case Token::PUNCTUATOR_PLUS:
            return Number(left + right);
        case Token::PUNCTUATOR_MINUS:
            return Number(left - right);
        case Token::PUNCTUATOR_MULTIPLY:
            return Number(left * right);
        case Token::PUNCTUATOR_DIVIDE:
            // These values also initialize the public NaN constants in the standard library.
            if (left == 0 && right == 0) {
                return Number(std::numeric_limits<T>::quiet_NaN());
            }
            return Number(left / right);
        case Token::PUNCTUATOR_MOD:
            return Number(right == 0 ? std::numeric_limits<T>::quiet_NaN() : std::fmod(left, right));
        default:
            ES2PANDA_UNREACHABLE();
    }
}

std::optional<Number> Arithmetic(Token op, const Number &left, const Number &right)
{
    if (op == Token::PUNCTUATOR_EXPONENTIATION) {
        // Exponentiation selects double even for two integral operands.
        return Number(std::pow(left.IsNegativeZero() ? -0.0 : left.GetDouble(), right.GetDouble()));
    }
    switch (std::max(left.GetTypeRank(), right.GetTypeRank())) {
        case Rank::DOUBLE:
            return RealArithmetic(op, left.GetDouble(), right.GetDouble());
        case Rank::FLOAT:
            return RealArithmetic(op, left.GetFloat(), right.GetFloat());
        case Rank::INT64:
            return IntegerArithmetic(op, left.GetLong(), right.GetLong());
        case Rank::INT32:
        case Rank::INT16:
        case Rank::INT8:
            return IntegerArithmetic(op, left.GetInt(), right.GetInt());
        default:
            ES2PANDA_UNREACHABLE();
    }
}

template <typename T>
static Number BitwiseOperation(Token op, T left, T right)
{
    using Bits = std::make_unsigned_t<T>;
    auto a = static_cast<Bits>(left);
    auto b = static_cast<Bits>(right);
    auto shift = b & (std::numeric_limits<Bits>::digits - 1U);
    switch (op) {
        case Token::PUNCTUATOR_BITWISE_AND:
            return Number(a & b);
        case Token::PUNCTUATOR_BITWISE_OR:
            return Number(a | b);
        case Token::PUNCTUATOR_BITWISE_XOR:
            return Number(a ^ b);
        case Token::PUNCTUATOR_LEFT_SHIFT:
            return Number(a << shift);
        case Token::PUNCTUATOR_RIGHT_SHIFT:
            return Number(left >> shift);  // NOLINT(hicpp-signed-bitwise)
        case Token::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
            return Number(a >> shift);
        default:
            ES2PANDA_UNREACHABLE();
    }
}

Number Bitwise(Token op, const Number &left, const Number &right)
{
    // A shift count never widens the left operand.
    auto rank = lexer::Token::IsShiftOperator(op) ? left.GetTypeRank()
                                                  : std::max(left.GetTypeRank(), right.GetTypeRank());
    if (IsWide(rank)) {
        return BitwiseOperation(op, BitwiseOperand<int64_t>(left), BitwiseOperand<int64_t>(right));
    }
    return BitwiseOperation(op, BitwiseOperand<int32_t>(left), BitwiseOperand<int32_t>(right));
}

bool Compare(Token op, const Number &left, const Number &right)
{
    if (left.IsReal() || right.IsReal()) {
        auto a = left.GetDouble();
        auto b = right.GetDouble();
        if (a != b || (left.IsReal() && right.IsReal())) {
            return Compare(op, a, b);
        }
        // Break a mixed tie exactly, including longs rounded up to 2^63.
        if (a == 0x1p63) {
            return Compare(op, left.IsReal(), right.IsReal());
        }
    }
    return Compare(op, left.GetValueAndCastTo<int64_t>(), right.GetValueAndCastTo<int64_t>());
}

}  // namespace ark::es2panda::checker::constant
