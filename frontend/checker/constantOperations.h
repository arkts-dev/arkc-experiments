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

#ifndef ES2PANDA_CHECKER_CONSTANT_OPERATIONS_H
#define ES2PANDA_CHECKER_CONSTANT_OPERATIONS_H

#include "generated/tokenType.h"
#include "lexer/token/number.h"

#include <optional>

namespace ark::es2panda::checker::constant {

// Convert a known result after its operation, without changing the operand or its source spelling.
std::optional<lexer::Number> Convert(const lexer::Number &value, lexer::Number::TypeRank target);

lexer::Number Unary(lexer::TokenType op, const lexer::Number &operand);

// Operands carry their own widths. Conversion to a destination type happens after the operation.
// Integer division and remainder by zero have no result.
std::optional<lexer::Number> Arithmetic(lexer::TokenType op, const lexer::Number &left, const lexer::Number &right);

lexer::Number Bitwise(lexer::TokenType op, const lexer::Number &left, const lexer::Number &right);
bool Compare(lexer::TokenType op, const lexer::Number &left, const lexer::Number &right);

template <typename T>
bool Compare(lexer::TokenType op, const T &left, const T &right)
{
    using Token = lexer::TokenType;
    switch (op) {
        case Token::PUNCTUATOR_STRICT_EQUAL:
        case Token::PUNCTUATOR_EQUAL:
            return left == right;
        case Token::PUNCTUATOR_NOT_STRICT_EQUAL:
        case Token::PUNCTUATOR_NOT_EQUAL:
            return left != right;
        case Token::PUNCTUATOR_GREATER_THAN:
            return left > right;
        case Token::PUNCTUATOR_GREATER_THAN_EQUAL:
            return left >= right;
        case Token::PUNCTUATOR_LESS_THAN:
            return left < right;
        case Token::PUNCTUATOR_LESS_THAN_EQUAL:
            return left <= right;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

}  // namespace ark::es2panda::checker::constant

#endif
