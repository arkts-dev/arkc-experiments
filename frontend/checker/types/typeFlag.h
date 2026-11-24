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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_FLAG_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_FLAG_H

#include "util/enumbitops.h"

#include <cinttypes>

namespace ark::es2panda::checker {

using ENUMBITOPS_OPERATORS;

enum class TypeFlag : uint64_t {
    NONE = 0,
    AWAITED = 1ULL << 23ULL,                //  Awaited type
    ARROW = 1ULL << 26ULL,                  // x: (a) => b
    READONLY = 1ULL << 29ULL,               // type assigned to a readonly property
    STRING_LITERAL = 1ULL << 30ULL,         // genuine string literal type
    BYTE = 1ULL << 31ULL,                   // x: byte
    SHORT = 1ULL << 32ULL,                  // x: short
    INT = 1ULL << 33ULL,                    // x: int
    LONG = 1ULL << 34ULL,                   // x: long
    FLOAT = 1ULL << 35ULL,                  // x: float
    DOUBLE = 1ULL << 36ULL,                 // x: double
    CHAR = 1ULL << 37ULL,                   // x: char
    BOOLEAN = 1ULL << 38ULL,                //  boolean type
    VOID = 1ULL << 39ULL,                   //  void type
    OBJECT = 1ULL << 40ULL,                 //  class or interface type
    ARRAY = 1ULL << 41ULL,                  //  array type
    WILDCARD = 1ULL << 42ULL,               //  internal wildcard type
    TYPE_PARAMETER = 1ULL << 43ULL,         //  type parameter
    NUMERIC_ENUM = 1ULL << 46ULL,           //  Enum
    STRING_ENUM = 1ULL << 47ULL,            //  string-type Enumeration
    RETURN_TYPE_UTILITY = 1ULL << 48ULL,    //  ReturnType<T> utility type
    EXTENSION_FUNC_HELPER = 1ULL << 51ULL,  //  Extension Function Helper
    UNION = 1ULL << 52ULL,                  //  union
    TUPLE = 1ULL << 53ULL,                  //  tuple type
    NULL_TYPE = 1ULL << 54ULL,              //  null
    UNDEFINED = 1ULL << 55ULL,              //  undefined
    DIFFERENCE = 1ULL << 56ULL,             //  source subtraction A - B
    READONLY_TYPE = 1ULL << 57ULL,          //  readonly type parameter
    TYPE_ERROR = 1ULL << 60ULL,             // type error
    TYPE_ALIAS = 1ULL << 61ULL,             //  Type alias
    ANY = 1ULL << 22ULL,                    //  any
    NEVER = 1ULL << 62ULL,                  //  never
    INTERSECTION = 1ULL << 25ULL,
    METHOD = 1ULL << 63ULL,  //  method (or function in module) (possibly overloaded)
    INTEGRAL_NUMERIC = BYTE | SHORT | INT | LONG,
    FLOATING_POINT = FLOAT | DOUBLE,
    NUMERIC = INTEGRAL_NUMERIC | FLOATING_POINT,
    INTEGRAL = INTEGRAL_NUMERIC | CHAR,
    ENUM = NUMERIC_ENUM | STRING_ENUM,
    ARRAY_INDEX = BYTE | SHORT | INT,
    CONVERTIBLE_TO_NUMERIC = NUMERIC | CHAR | NUMERIC_ENUM,  // NOTE char should be removed
    ARRAY_OR_OBJECT = ARRAY | OBJECT,
};

}  // namespace ark::es2panda::checker

template <>
struct enumbitops::IsAllowedType<ark::es2panda::checker::TypeFlag> final : std::true_type {};

#endif /* ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_FLAG_H */
