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

#include "checker/types/nullishDomain.h"
#include "libarkbase/utils/hash.h"
#include "util/eheap.h"

#include <functional>
#include <iosfwd>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
class Signature;
class GlobalTypeContext;
struct RuntimeType;
struct InstanceofCheck;
class Type;
class Checker;
class ObjectType;
class TypeAliasType;
class UnionType;
class ArrowType;

enum class AssignmentResult { REJECTED, ACCEPTED, AMBIGUOUS };

struct AssignmentConversion final {
    AssignmentResult result;
    // The destination of a value conversion. A successful assignment with
    // no destination here preserves the source value.
    Type const *destination {nullptr};
};

class TypeRelation final {
public:
    // A fresh relation can compare two separately bound declarations under
    // a fixed pairing of their nominal and type parameter origins. Its query
    // results never enter the compilation's ordinary relation caches.
    using OriginMap = std::unordered_map<Type const *, Type const *>;
    explicit TypeRelation(Checker *checker, OriginMap const *origins = nullptr);
    NO_COPY_SEMANTIC(TypeRelation);
    NO_MOVE_SEMANTIC(TypeRelation);

    void DumpMemoryUsage(std::ostream &out) const;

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

    AssignmentResult GetAssignmentResult(Type const *source, Type const *target)
    {
        return CheckAssignment(source, target).result;
    }

    AssignmentConversion CheckAssignment(Type const *source, Type const *target);
    // Assertion admission policy, not a "castable" algebraic relation. The legacy
    // scalar representation restrictions are explicit in its implementation;
    // possible success and target-erasure analysis are separate questions.
    CastResult GetCastResult(Type const *source, Type const *target);

    // Source-set operations. Absent domain bits prove exclusion; present bits
    // are conservative upper bounds and do not prove a value exists.
    bool IsDisjointFromNull(Type const *type)
    {
        return !GetNullishDomain(type).nullValue;
    }
    bool IsDisjointFromUndefined(Type const *type)
    {
        return !GetNullishDomain(type).undefinedValue;
    }
    bool IsDisjointFromNullish(Type const *type)
    {
        auto domain = GetNullishDomain(type);
        return !domain.nullValue && !domain.undefinedValue;
    }
    bool IsNullishOnly(Type const *type)
    {
        auto domain = GetNullishDomain(type);
        return !domain.other && (domain.nullValue || domain.undefinedValue);
    }
    bool IsIntersectionSubtypeOf(Type const *first, Type const *second, Type const *super);
    Type const *FindEquivalentType(Type const *type);

    // Find an established upper bound for boxing, unboxing, numeric conversion,
    // or enum value extraction. Unfinished and cyclic bound chains have no answer.
    Type const *GetConversionBound(Type const *type);

    // Source-union normal form, without constructing semantic types.
    // Unfinished declarations and active recursive proofs are never memoized.
    std::vector<Type const *> GetUnionMembers(UnionType const *type);
    // Existing arrow memberships established by source inclusion, including
    // compound refinements. This never creates a signature or an arrow type.
    std::vector<ArrowType const *> GetArrowTypes(Type const *source);

    // Runtime class judgments never establish source generic variance.
    bool IsRuntimeIdenticalTo(Type const *first, Type const *second);
    bool IsRuntimeSubtypeOf(Type const *sub, Type const *super);
    // Descriptor judgments need their compilation domain, not active source proof state.
    static bool IsRuntimeSubtypeOf(GlobalTypeContext const &types, RuntimeType const &sub, RuntimeType const &super);
    // Every source value passes this actual emitted predicate, including its
    // nullish branches. This is not source inclusion in the written test type.
    bool IsCoveredByInstanceof(Type const *source, InstanceofCheck const &check);

    Checker *GetChecker() const
    {
        return checker_;
    }

private:
    static bool IsAtomicSubtypeOperand(Type const *type);
    NullishDomain GetNullishDomain(Type const *type);
    Type const *GetLegacyAwaitedOperand(Type const *operand);
    class CompoundTypeRelation;
    bool CheckCompoundIdentity(Type const *first, Type const *second);
    bool CheckCompoundIdentityInclusion(Type const *sub, Type const *super);
    bool CheckCompoundSubtype(Type const *sub, Type const *super);
    bool CanRemoveUnionMember(Type const *member, Type const *other);
    Type const *NormalizeRelationOperand(Type const *type);
    Type const *GetConversionBound(Type const *type, std::vector<Type const *> &active);
    bool SameOrigin(Type const *first, Type const *second) const;
    bool HasSameNominalConstructor(ObjectType const *first, ObjectType const *second) const;
    bool IsStructuralGuard(Type const *first, Type const *second) const;
    bool CheckIdentity(Type const *first, Type const *second);
    bool CheckFunctionIdentity(Signature const *first, Signature const *second);
    bool CanExpandAlias(TypeAliasType const *alias) const;
    AssignmentConversion CheckImplicitConversion(Type const *source, Type const *target);
    bool CheckSubtype(Type const *sub, Type const *super);
    bool CheckObjectSubtype(ObjectType const *sub, Type const *super);
    void PreventCaching() const;

    // Relation operands can include temporary, non-arena type views.
    using TypePair = std::pair<Type const *, Type const *>;
    struct TypePairHash {
        size_t operator()(TypePair const &types) const noexcept
        {
            return ark::MergeHashes(std::hash<Type const *> {}(types.first), std::hash<Type const *> {}(types.second));
        }
    };
    // Relations own their tables. Rehash releases old buckets immediately,
    // including for short-lived comparisons of separately checked modules.
    using Cache = std::unordered_map<TypePair, bool, TypePairHash>;
    using AssignmentCache = std::unordered_map<TypePair, AssignmentConversion, TypePairHash>;

    std::vector<Type const *> reducingTypes_;
    std::unordered_map<Type const *, Type const *> reducedTypes_;
    std::unordered_map<Type const *, NullishDomain> nullishDomains_;
    std::unordered_map<UnionType const *, std::vector<Type const *>> unionMembers_;
    std::unordered_map<Type const *, std::vector<ArrowType const *>> arrowTypes_;
    std::vector<UnionType const *> normalizingUnions_;
    Checker *const checker_;
    OriginMap const *const origins_;
    Cache identicalResults_;
    AssignmentCache assignableResults_;
    Cache subtypeResults_;
    Cache disjointResults_;
    // Active identity obligations stay separate from completed cache entries.
    ArenaVector<TypePair> identicalRelationStack_;
    ArenaVector<TypePair> subtypeRelationStack_;
};
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_RELATION_H
