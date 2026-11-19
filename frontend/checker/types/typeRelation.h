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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H

#include <functional>
#include <utility>
#include <vector>
#include "libarkbase/utils/hash.h"
#include "util/eheap.h"

namespace ark::es2panda::ir {
class Expression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class Signature;
class GlobalTypeContext;
struct RuntimeType;
class Type;
class Checker;
class ObjectType;
class UnionType;
class TypeAliasType;

enum class AssignmentResult { REJECTED, ACCEPTED, AMBIGUOUS };

class TypeRelation final {
public:
    explicit TypeRelation(Checker *checker);

    // REJECTED denotes an unsupported value conversion, never predicted cast failure.
    // Target erasure is computed separately and compared with ordinary judgments.
    enum class CastResult { REJECTED, ACCEPTED };

    // Source type judgments. None of these operations applies expression
    // conversions, performs inference, or constructs semantic types.
    bool IsIdenticalTo(Type const *first, Type const *second);
    bool IsSubtypeOf(Type const *sub, Type const *super);
    bool IsAssignableTo(Type *source, Type *target)
    {
        return GetAssignmentResult(source, target) == AssignmentResult::ACCEPTED;
    }

    AssignmentResult GetAssignmentResult(Type *source, Type *target);
    // Assertion admission policy, not a "castable" algebraic relation. The legacy
    // scalar/enum representation restrictions are explicit in its implementation;
    // possible success and target-erasure analysis are separate questions.
    CastResult GetCastResult(Type *source, Type *target);

    // Runtime class judgments never establish source generic variance.
    bool IsRuntimeIdenticalTo(Type const *first, Type const *second);
    bool IsRuntimeSubtypeOf(Type const *sub, Type const *super);
    bool IsRuntimeSubtypeOf(RuntimeType const &sub, RuntimeType const &super);

    Checker *GetChecker() const
    {
        return checker_;
    }

private:
    friend class RuntimeTypeQuery;
    static bool IsRuntimeSubtypeOf(GlobalTypeContext const &types, RuntimeType const &sub, RuntimeType const &super);
    bool CheckIdentity(Type *first, Type *second);
    bool CheckFunctionIdentity(Signature const *first, Signature const *second);
    bool CanExpandAlias(TypeAliasType *alias);
    AssignmentResult CheckImplicitConversion(Type *source, Type *target);
    bool CheckSubtype(Type *sub, Type *super);
    bool CheckObjectSubtype(ObjectType *sub, Type *super);
    class CacheScope;
    void PreventCaching() const;
    bool CanCrossPrimitiveReferenceBoundary(Type *super, Type *sub);

    using TypePair = std::pair<Type const *, Type const *>;
    struct TypePairHash {
        size_t operator()(TypePair const &types) const
        {
            return ark::MergeHashes(std::hash<Type const *> {}(types.first), std::hash<Type const *> {}(types.second));
        }
    };
    using Cache = ArenaUnorderedMap<TypePair, bool, TypePairHash>;
    using AssignmentCache = ArenaUnorderedMap<TypePair, AssignmentResult, TypePairHash>;
    bool IsIdenticalRelationInProgress(TypePair types) const;

    CacheScope *cacheScope_ {nullptr};
    Checker *checker_;
    Cache identicalResults_;
    AssignmentCache assignableResults_;
    Cache subtypeResults_;
    // Active identity obligations stay separate from completed cache entries.
    ArenaVector<TypePair> identicalRelationStack_;
    ArenaVector<TypePair> subtypeRelationStack_;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_TYPE_RELATION_H */
