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

namespace ark::es2panda::ir {
class AstNode;
}

namespace ark::es2panda::checker {
class TypeAliasType;
class Checker;
void CompleteAliasTargets(Checker *checker, TypeAliasType *alias);
void CompleteAliasTarget(Checker *checker, TypeAliasType *instance);
class Type;
class MethodType;
class ArrowType;
class ObjectType;

// Reserve a bound declaration identity before resolving its recursive header.
// Header and body checking remain with the normal declaration checker.
ObjectType *ReserveObjectDeclaration(Checker *checker, ir::AstNode *declaration);

// Preserve equal arguments of a nominated declaration and existentially hide
// differing ones. Return a completed source supertype of every input, or null;
// this does not infer a least upper bound or use runtime erasure as a proof.
Type *CreateCommonNominalSupertype(Checker *checker, Span<Type *const> sources, ObjectType *declaration);

// Semantic conversions preserve the current specialization cache and checking effects.
ObjectType *ArrowToFunctionalInterface(Checker *checker, ArrowType const *type);
ObjectType *ArrowToFunctionalInterface(Checker *checker, ArrowType const *type, size_t arity);

// Structural conjunctions stay factored; construction never distributes unions.
Type *CreateIntersectionType(Checker *checker, Span<Type *const> constituents);
inline Type *CreateIntersectionType(Checker *checker, std::vector<Type *> &&types)
{
    return CreateIntersectionType(checker, Span<Type *const>(types));
}
template <size_t N>
Type *CreateIntersectionType(Checker *checker, Type *const (&types)[N])
{
    return CreateIntersectionType(checker, Span(types));
}
// Immutable source subtraction; never resolves a bound or expands an alias.
Type *CreateDifferenceType(Checker *checker, Type *minuend, Type *subtrahend);

// Immutable structural disjunction: flatten unions and remove repeated pointers/
// Never. Semantic reduction is a separate TypeRelation query. Empty input is Never.
Type *CreateUnionType(Checker *checker, Span<Type *const> constituents);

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
