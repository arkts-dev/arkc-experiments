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
#include "lexer/token/sourceLocation.h"
#include "util/enumbitops.h"
#include "util/diagnosticEngine.h"

namespace ark::es2panda::ir {
class Expression;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::checker {
class Signature;
class Type;
class Checker;
class ObjectType;
class UnionType;

using ENUMBITOPS_OPERATORS;

enum class TypeRelationFlag : uint32_t {
    NONE = 0U,
    CAPTURE = 1U << 1U,
    STRING = 1U << 2U,
    VALUE_SET = 1U << 3U,
    UNCHECKED = 1U << 4U,
    SELF_REFERENCE = 1U << 5U,
    NO_RETURN_TYPE_CHECK = 1U << 6U,
    DIRECT_RETURN = 1U << 7U,
    IN_ASSIGNMENT_CONTEXT = 1U << 8U,
    IN_CASTING_CONTEXT = 1U << 9U,
    UNCHECKED_CAST = 1U << 10U,  // Retained plugin enum value; cast outcomes no longer use this flag.
    IGNORE_TYPE_PARAMETERS = 1U << 11U,
    CHECK_PROXY = 1U << 12U,
    NO_CHECK_TRAILING_LAMBDA = 1U << 13U,
    OVERRIDING_CONTEXT = 1U << 14U,
    IGNORE_REST_PARAM = 1U << 15U,
    STRING_TO_CHAR = 1U << 16U,
    OVERLOADING_CONTEXT = 1U << 17U,
    NO_SUBSTITUTION_NEEDED = 1U << 18U,

    ASSIGNMENT_CONTEXT = NONE,
    BRIDGE_CHECK = OVERRIDING_CONTEXT | IGNORE_TYPE_PARAMETERS,
    CASTING_CONTEXT = UNCHECKED_CAST,
};

// Retained for the published plugin enum; relation execution uses boolean answers.
enum class VarianceFlag { COVARIANT, CONTRAVARIANT, INVARIANT };

}  // namespace ark::es2panda::checker

template <>
struct enumbitops::IsAllowedType<ark::es2panda::checker::TypeRelationFlag> final : std::true_type {};

namespace ark::es2panda::checker {

class RelationHolder final {
public:
    using TypePair = std::pair<const Type *, const Type *>;

    struct RelationKey {
        TypePair types;
        TypeRelationFlag flags;
        uint32_t checkerStatus;

        bool operator==(RelationKey const &other) const
        {
            return types == other.types && flags == other.flags && checkerStatus == other.checkerStatus;
        }
    };

    struct RelationKeyHash {
        size_t operator()(RelationKey const &key) const
        {
            auto const modeHash = ark::MergeHashes(static_cast<uint32_t>(key.flags), key.checkerStatus);
            auto const typeHash = ark::MergeHashes(std::hash<const Type *> {}(key.types.first),
                                                   std::hash<const Type *> {}(key.types.second));
            return ark::MergeHashes(typeHash, static_cast<size_t>(modeHash));
        }
    };

    explicit RelationHolder(ArenaAllocator *allocator) : cached_(allocator->Adapter()) {}

    const bool *Find(RelationKey key) const
    {
        auto it = cached_.find(key);
        if (it == cached_.cend()) {
            return nullptr;
        }
        return &it->second;
    }

    void Insert(RelationKey key, bool result)
    {
        cached_.insert({key, result});
    }

    void Clear()
    {
        cached_.clear();
    }

private:
    ArenaUnorderedMap<RelationKey, bool, RelationKeyHash> cached_;
};

enum class AssignmentKind { REJECTED, ACCEPTED, AMBIGUOUS };

struct AssignmentResult {
    AssignmentResult(AssignmentKind value) : kind(value) {}

    AssignmentKind kind;
    // Enum source types whose values are required by this accepted conversion.
    std::vector<Type *> enumValues;
};

class TypeRelation final {
public:
    explicit TypeRelation(Checker *checker) : checker_(checker), identicalRelationStack_(Allocator()->Adapter()) {}

    bool NoReturnTypeCheck() const
    {
        return (flags_ & TypeRelationFlag::NO_RETURN_TYPE_CHECK) != 0;
    }

    bool InAssignmentContext() const
    {
        return (flags_ & TypeRelationFlag::IN_ASSIGNMENT_CONTEXT) != 0;
    }

    bool IgnoreTypeParameters() const
    {
        return (flags_ & TypeRelationFlag::IGNORE_TYPE_PARAMETERS) != 0;
    }

    [[nodiscard]] bool InCastingContext() const noexcept
    {
        return (flags_ & TypeRelationFlag::IN_CASTING_CONTEXT) != 0;
    }

    [[nodiscard]] bool IsOverridingCheck() const noexcept
    {
        return (flags_ & TypeRelationFlag::OVERRIDING_CONTEXT) != 0;
    }

    [[nodiscard]] bool IsBridgeCheck() const noexcept
    {
        return (flags_ & TypeRelationFlag::BRIDGE_CHECK) == helpers::ToUnderlying(TypeRelationFlag::BRIDGE_CHECK);
    }

    [[nodiscard]] TypeRelationFlag GetTypeRelationFlags() const noexcept
    {
        return flags_;
    }

    const Checker *GetChecker() const
    {
        return checker_;
    }

    Checker *GetChecker()
    {
        return checker_;
    }

    //  NOTE: special overloading to be used mainly in AstCompiler where types and nodes are 'const'.
    //  Unfortunately now we cannot have only a single method with 'const Types *' because it affects
    //  a lot of non-const references... :(((
    bool IsIdenticalTo(Type const *source, Type const *target)
    {
        return IsIdenticalTo(const_cast<Type *>(source), const_cast<Type *>(target));
    }
    bool IsIdenticalTo(Type *source, Type *target);
    AssignmentResult Assign(Type *source, Type *target);
    bool IsAssignableTo(Type *source, Type *target)
    {
        return Assign(source, target).kind == AssignmentKind::ACCEPTED;
    }
    bool IsCastableTo(Type *const source, Type *const target);
    bool IsSupertypeOf(Type const *super, Type const *sub)
    {
        return IsSupertypeOf(const_cast<Type *>(super), const_cast<Type *>(sub));
    }
    AssignmentResult CheckBoxedPrimitiveConversion(Type *target, Type *source);
    bool IsSupertypeOf(Type *super, Type *sub);
    bool IsReadonlyTypeOf(Type *source, Type *target);

    void RaiseError(const diagnostic::DiagnosticKind &kind, const lexer::SourcePosition &loc) const;
    void RaiseError(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &list,
                    const lexer::SourcePosition &loc) const;

    ArenaAllocator *Allocator();

    friend class SavedTypeRelationFlagsContext;
    friend class TypeRelationContext;
    friend class CastingContext;
    friend class Type;
    friend bool CheckTypeParameterConstraints(TypeRelation *, ArenaVector<Type *> const &, ArenaVector<Type *> const &);

private:
    enum class CastResult { INVALID, AMBIGUOUS, CHECKED, UNCHECKED };

    static bool CastAccepted(CastResult result)
    {
        return result == CastResult::CHECKED || result == CastResult::UNCHECKED;
    }

    CastResult CheckCast(Type *source, Type *target, bool explicitCast);
    CastResult CheckObjectCast(ObjectType *source, Type *target, bool explicitCast);
    CastResult CheckUnionCast(Type *source, UnionType *target, bool explicitCast);
    AssignmentResult CheckAssignment(Type *source, Type *target);
    bool CheckSubtype(Type *super, Type *sub);
    bool CheckObjectSubtype(Type *super, ObjectType *sub);
    class CacheScope;
    void PreventCaching() const;
    bool CanCrossPrimitiveReferenceBoundary(Type *super, Type *sub);

    RelationHolder::RelationKey CacheKey(Type const *source, Type const *target, TypeRelationFlag flags) const;
    bool IsIdenticalRelationInProgress(RelationHolder::TypePair types) const;

    CacheScope *cacheScope_ {nullptr};
    Checker *checker_;
    TypeRelationFlag flags_ {};
    // Active identity obligations stay separate from completed, context-keyed cache entries.
    ArenaVector<RelationHolder::TypePair> identicalRelationStack_;
};
class SavedTypeRelationFlagsContext final {
public:
    explicit SavedTypeRelationFlagsContext(TypeRelation *relation, TypeRelationFlag const newFlag)
        : relation_(relation), prev_(relation->flags_)
    {
        relation_->flags_ |= newFlag;
    }

    NO_COPY_SEMANTIC(SavedTypeRelationFlagsContext);

    NO_MOVE_SEMANTIC(SavedTypeRelationFlagsContext);

    ~SavedTypeRelationFlagsContext()
    {
        relation_->flags_ = prev_;
    }

private:
    TypeRelation *relation_;
    TypeRelationFlag prev_;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_TYPE_RELATION_H */
