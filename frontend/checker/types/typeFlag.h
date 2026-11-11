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
    ETS_AWAITED = 1ULL << 23ULL,              // ETS Awaited type
    FUNCTION = 1ULL << 26ULL,                 // x: (a) => b
    READONLY = 1ULL << 29ULL,                 // type assigned to a readonly property
    CONSTANT = 1ULL << 30ULL,                 // type for constant expressions containing the associated constant value
    BYTE = 1ULL << 31ULL,                     // x: byte
    SHORT = 1ULL << 32ULL,                    // x: short
    INT = 1ULL << 33ULL,                      // x: int
    LONG = 1ULL << 34ULL,                     // x: long
    FLOAT = 1ULL << 35ULL,                    // x: float
    DOUBLE = 1ULL << 36ULL,                   // x: double
    CHAR = 1ULL << 37ULL,                     // x: char
    ETS_BOOLEAN = 1ULL << 38ULL,              // ETS boolean type
    ETS_VOID = 1ULL << 39ULL,                 // ETS void type
    ETS_OBJECT = 1ULL << 40ULL,               // ETS class or interface type
    ETS_ARRAY = 1ULL << 41ULL,                // ETS array type
    ETS_WILDCARD = 1ULL << 42ULL,             // ETS internal wildcard type
    ETS_TYPE_PARAMETER = 1ULL << 43ULL,       // ETS type parameter
    GENERIC = 1ULL << 45ULL,                  // ETS Generic
    ETS_NUMERIC_ENUM = 1ULL << 46ULL,         // ETS Enum
    ETS_STRING_ENUM = 1ULL << 47ULL,          // ETS string-type Enumeration
    ETS_RETURN_TYPE_UTILITY = 1ULL << 48ULL,  // ETS ReturnType<T> utility type
    GETTER = 1ULL << 49ULL,                   // ETS Getter
    SETTER = 1ULL << 50ULL,                   // ETS Setter
    ETS_EXTENSION_FUNC_HELPER = 1ULL << 51ULL,    // ETS Extension Function Helper
    ETS_UNION = 1ULL << 52ULL,                    // ETS union
    ETS_TUPLE = 1ULL << 53ULL,                    // ETS tuple type
    ETS_NULL = 1ULL << 54ULL,                     // ETS null
    ETS_UNDEFINED = 1ULL << 55ULL,                // ETS undefined
    ETS_NONNULLISH = 1ULL << 56ULL,               // ETS nonnullish type parameter
    ETS_READONLY = 1ULL << 57ULL,                 // ETS readonly type parameter
    ETS_REQUIRED_TYPE_PARAMETER = 1ULL << 58ULL,  // ETS Required type parameter
    ETS_PARTIAL_TYPE_PARAMETER = 1ULL << 59ULL,   // ETS Partial type parameter
    TYPE_ERROR = 1ULL << 60ULL,                   // type error
    ETS_TYPE_ALIAS = 1ULL << 61ULL,               // ETS Type alias
    ETS_ANY = 1ULL << 22ULL,                      // ETS any
    ETS_NEVER = 1ULL << 62ULL,                    // ETS never
    ETS_METHOD = 1ULL << 63ULL,                   // ETS method (or function in module) (possibly overloaded)
    ETS_INTEGRAL_NUMERIC = BYTE | SHORT | INT | LONG,
    ETS_FLOATING_POINT = FLOAT | DOUBLE,
    ETS_NUMERIC = ETS_INTEGRAL_NUMERIC | ETS_FLOATING_POINT,
    ETS_INTEGRAL = ETS_INTEGRAL_NUMERIC | CHAR,
    ETS_ENUM = ETS_NUMERIC_ENUM | ETS_STRING_ENUM,
    ETS_ARRAY_INDEX = BYTE | SHORT | INT,
    ETS_CONVERTIBLE_TO_NUMERIC = ETS_NUMERIC | CHAR | ETS_NUMERIC_ENUM,  // NOTE char should be removed
    ETS_ARRAY_OR_OBJECT = ETS_ARRAY | ETS_OBJECT,
    GETTER_SETTER = GETTER | SETTER,
};

}  // namespace ark::es2panda::checker

template <>
struct enumbitops::IsAllowedType<ark::es2panda::checker::TypeFlag> : std::true_type {};

#endif /* ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_FLAG_H */
