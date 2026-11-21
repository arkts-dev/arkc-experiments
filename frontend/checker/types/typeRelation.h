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

#include "libarkbase/utils/hash.h"
#include "util/eheap.h"

#include <functional>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
class Signature;
class GlobalTypeContext;
struct RuntimeType;
class Type;
class Checker;
class ObjectType;
class TypeAliasType;
class UnionType;

enum class AssignmentResult { REJECTED, ACCEPTED, AMBIGUOUS };

class TypeRelation final {
public:
    explicit TypeRelation(Checker *checker);
    NO_COPY_SEMANTIC(TypeRelation);
    NO_MOVE_SEMANTIC(TypeRelation);

    // REJECTED denotes an unsupported value conversion, never predicted cast failure.
    // Target erasure is computed separately and compared with ordinary judgments.
    enum class CastResult { REJECTED, ACCEPTED };

    // Source value-type judgments. Method overload groups and extension-call
    // candidates belong to declaration/call operations, outside this domain.
    // These operations neither apply expression conversions nor perform
    // inference or construct semantic types.
    bool IsIdenticalTo(Type const *first, Type const *second);
    bool IsSubtypeOf(Type const *sub, Type const *super);
    bool IsAssignableTo(Type const *source, Type const *target)
    {
        return GetAssignmentResult(source, target) == AssignmentResult::ACCEPTED;
    }

    AssignmentResult GetAssignmentResult(Type const *source, Type const *target);
    // Assertion admission policy, not a "castable" algebraic relation. The legacy
    // scalar representation restrictions are explicit in its implementation;
    // possible success and target-erasure analysis are separate questions.
    CastResult GetCastResult(Type const *source, Type const *target);

    // Read a declared upper-bound chain through aliases and reduced unions.
    // Other constructors stay intact; unfinished/cyclic construction has no answer.
    Type const *GetDeclaredBound(Type const *type);

    // Source-union normal form, without constructing semantic types.
    // Unfinished declarations and active recursive proofs are never memoized.
    std::vector<Type const *> GetUnionMembers(UnionType const *type);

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
    Type const *SourceJudgmentType(Type const *type);
    bool CheckIdentity(Type const *first, Type const *second);
    bool CheckFunctionIdentity(Signature const *first, Signature const *second);
    bool CanExpandAlias(TypeAliasType const *alias) const;
    AssignmentResult CheckImplicitConversion(Type const *source, Type const *target);
    bool CheckSubtype(Type const *sub, Type const *super);
    bool CheckObjectSubtype(ObjectType const *sub, Type const *super);
    class CacheScope;
    void PreventCaching() const;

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

    std::unordered_map<UnionType const *, std::vector<Type const *>> unionMembers_;
    std::vector<UnionType const *> normalizingUnions_;
    CacheScope *cacheScope_ {nullptr};
    Checker *const checker_;
    Cache identicalResults_;
    AssignmentCache assignableResults_;
    Cache subtypeResults_;
    // Active identity obligations stay separate from completed cache entries.
    ArenaVector<TypePair> identicalRelationStack_;
    ArenaVector<TypePair> subtypeRelationStack_;
};
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H
