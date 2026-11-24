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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_MAPPING_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_MAPPING_H

#include "typeFlag.h"

// CC-OFFNXT(G.PRE.06) solid logic
// NOLINTBEGIN(cppcoreguidelines-macro-usage)
#define TYPE_MAPPING(_)                                         \
    _(TypeFlag::BYTE, ByteType)                                 \
    _(TypeFlag::SHORT, ShortType)                               \
    _(TypeFlag::INT, IntType)                                   \
    _(TypeFlag::LONG, LongType)                                 \
    _(TypeFlag::FLOAT, FloatType)                               \
    _(TypeFlag::DOUBLE, DoubleType)                             \
    _(TypeFlag::CHAR, CharType)                                 \
    _(TypeFlag::BOOLEAN, BooleanType)                           \
    _(TypeFlag::VOID, VoidType)                                 \
    _(TypeFlag::NULL_TYPE, NullType)                            \
    _(TypeFlag::UNDEFINED, UndefinedType)                       \
    _(TypeFlag::ANY, AnyType)                                   \
    _(TypeFlag::NEVER, NeverType)                               \
    _(TypeFlag::ARROW, ArrowType)                               \
    _(TypeFlag::METHOD, MethodType)                             \
    _(TypeFlag::OBJECT, ObjectType)                             \
    _(TypeFlag::ARRAY, ArrayType)                               \
    _(TypeFlag::UNION, UnionType)                               \
    _(TypeFlag::WILDCARD, WildcardType)                         \
    _(TypeFlag::TYPE_PARAMETER, TypeParameter)                  \
    _(TypeFlag::INTERSECTION, IntersectionType)                 \
    _(TypeFlag::DIFFERENCE, DifferenceType)                     \
    _(TypeFlag::READONLY_TYPE, ReadonlyType)                    \
    _(TypeFlag::AWAITED, AwaitedType)                           \
    _(TypeFlag::RETURN_TYPE_UTILITY, ReturnTypeUtilityType)     \
    _(TypeFlag::NUMERIC_ENUM, NumericEnumType)                  \
    _(TypeFlag::STRING_ENUM, StringEnumType)                    \
    _(TypeFlag::ENUM, EnumType)                                 \
    _(TypeFlag::EXTENSION_FUNC_HELPER, ExtensionFuncHelperType) \
    _(TypeFlag::TUPLE, TupleType)                               \
    _(TypeFlag::TYPE_ERROR, TypeError)                          \
    _(TypeFlag::TYPE_ALIAS, TypeAliasType)

// NOLINTEND(cppcoreguidelines-macro-usage)

#endif /* TYPE_MAPPING_H */
