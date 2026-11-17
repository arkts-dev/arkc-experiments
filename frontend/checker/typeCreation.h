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

#ifndef ES2PANDA_CHECKER_TYPE_CREATION_H
#define ES2PANDA_CHECKER_TYPE_CREATION_H

#include "libarkbase/utils/span.h"
#include <vector>

namespace ark::es2panda::checker {
class TypeAliasType;
class Checker;
void CompleteAliasTargets(Checker *checker, TypeAliasType *alias);
class Type;
class FunctionType;
class ObjectType;

// Semantic conversions preserve the current specialization cache and checking effects.
ObjectType *ArrowToFunctionalInterface(Checker *checker, FunctionType *type);
ObjectType *ArrowToFunctionalInterface(Checker *checker, FunctionType *type, size_t arity);
FunctionType *MethodToArrow(Checker *checker, FunctionType *type);

// Semantic union formation, including reduction and backend preparation.
// Preserves the current relation effects and compilation-local cache policy.
Type *CreateUnionType(Checker *checker, Span<Type *const> constituents, bool reduceSubtypes = false);

template <size_t N>
Type *CreateUnionType(Checker *checker, Type *const (&types)[N])  // NOLINT(modernize-avoid-c-arrays)
{
    return CreateUnionType(checker, Span(types));
}

inline Type *CreateUnionType(Checker *checker, std::vector<Type *> &&types)
{
    return CreateUnionType(checker, Span<Type *const>(types));
}
}  // namespace ark::es2panda::checker
#endif
