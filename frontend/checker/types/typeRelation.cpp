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

#include "checker/checker.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/nonNullishType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/signature.h"
#include "checker/types/typeFlag.h"
#include "libarkbase/compat/macros.h"
#include "typeRelation.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"

#include <algorithm>
#include <cstddef>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {
static bool IsUnresolvedRecursiveAlias(Type const *type);
static bool RemovesNullishFields(ObjectType const *type);
static bool IsSignatureSubtypeOf(TypeRelation *relation, Signature const *sub, Signature const *super);
static bool PreservesReadonlyAccess(Checker *checker, Type const *target);
// A subquery may still rely on an active recursive proof assumption or an unfinished alias.
// Propagate that dependency to enclosing queries without disabling unrelated cache entries.
class TypeRelation::CacheScope final {
public:
    explicit CacheScope(TypeRelation *relation) : relation_(relation), parent_(relation->cacheScope_)
    {
        relation_->cacheScope_ = this;
    }

    ~CacheScope()
    {
        relation_->cacheScope_ = parent_;
        if (!cacheable_ && parent_ != nullptr) {
            parent_->cacheable_ = false;
        }
    }

    NO_COPY_SEMANTIC(CacheScope);
    NO_MOVE_SEMANTIC(CacheScope);

    template <typename Map, typename Key, typename Result>
    void Publish(Map &cache, Key const &key, Result const &result) const
    {
        if (cacheable_) {
            cache.insert({key, result});
        }
    }

    void PreventCaching()
    {
        cacheable_ = false;
    }

private:
    TypeRelation *const relation_;
    CacheScope *const parent_;
    bool cacheable_ {true};
};

// Every judgment consumes the same normal form. Runtime projection is separate.
Type const *TypeRelation::SourceJudgmentType(Type const *type)
{
    if (type->IsUnionType()) {
        auto members = GetUnionMembers(type->AsUnionType());
        if (members.empty()) {
            return checker_->GlobalNeverType();
        }
        if (members.size() == 1 && members.front() != type) {
            return SourceJudgmentType(members.front());
        }
    }
    return type->IsVoidType() ? checker_->GlobalUndefinedType() : type;
}

Type const *TypeRelation::GetDeclaredBound(Type const *type)
{
    checker_->Types().CheckType(type);
    auto next = [this](Type const *current) -> Type const * {
        if (current == nullptr) {
            return nullptr;
        }
        if (current->IsUnionType()) {
            auto members = GetUnionMembers(current->AsUnionType());
            return members.size() == 1 ? members.front() : nullptr;
        }
        if (current->IsTypeAliasType()) {
            return current->AsTypeAliasType()->GetTargetType();
        }
        return current->IsTypeParameter() ? current->AsTypeParameter()->GetConstraintType() : nullptr;
    };
    // A single chain needs no allocated visited set. The second cursor catches
    // malformed construction cycles without publishing a successful bound read.
    auto *fast = type;
    while (type != nullptr) {
        if (type->IsUnionType() && next(type) == nullptr) {
            return type;
        }
        if (!type->IsUnionType() && !type->IsTypeAliasType() && !type->IsTypeParameter()) {
            return type;
        }
        type = next(type);
        fast = next(next(fast));
        if (type != nullptr && type == fast) {
            PreventCaching();
            return nullptr;
        }
    }
    PreventCaching();
    return nullptr;
}

std::vector<Type const *> TypeRelation::GetUnionMembers(UnionType const *type)
{
    checker_->Types().CheckType(type);
    if (auto found = unionMembers_.find(type); found != unionMembers_.end()) {
        return found->second;
    }
    CacheScope scope(this);
    if (std::find(normalizingUnions_.begin(), normalizingUnions_.end(), type) != normalizingUnions_.end()) {
        PreventCaching();
        return {type->ConstituentTypes().begin(), type->ConstituentTypes().end()};
    }
    normalizingUnions_.push_back(type);
    std::vector<Type const *> members;
    std::vector<Type const *> active;
    auto append = [&](auto &&self, Type const *member) -> void {
        if (member == nullptr) {
            PreventCaching();
            return;
        }
        if (std::find(active.begin(), active.end(), member) != active.end()) {
            PreventCaching();
            members.push_back(member);
            return;
        }
        active.push_back(member);
        if (member->IsTypeAliasType()) {
            if (auto *target = member->AsTypeAliasType()->GetTargetType(); target != nullptr) {
                self(self, target);
            } else {
                // Even a single surviving member depends on alias publication;
                // there may be no pairwise proof below to observe that dependency.
                PreventCaching();
                members.push_back(member);
            }
        } else if (member->IsUnionType()) {
            for (auto *part : member->AsUnionType()->ConstituentTypes()) {
                self(self, part);
            }
        } else if (!member->IsNeverType()) {
            members.push_back(member->IsVoidType() ? checker_->GlobalUndefinedType() : member);
        }
        active.pop_back();
    };
    append(append, type);
    for (size_t i = 0; i < members.size();) {
        bool redundant = false;
        for (size_t j = 0; j < members.size(); ++j) {
            if (i == j) {
                continue;
            }
            // Subtyping is a preorder. Mutual subtyping alone does not establish
            // identity: physical arrow parameter layouts can still differ.
            bool identical = IsIdenticalTo(members[i], members[j]);
            if ((identical && j < i) ||
                (!identical && IsSubtypeOf(members[i], members[j]) && !IsSubtypeOf(members[j], members[i]))) {
                redundant = true;
                break;
            }
        }
        if (redundant) {
            members.erase(members.begin() + i);
        } else {
            ++i;
        }
    }
    normalizingUnions_.pop_back();
    scope.Publish(unionMembers_, type, members);
    return members;
}

TypeRelation::TypeRelation(Checker *checker)
    : checker_(checker),
      identicalResults_(checker->Allocator()->Adapter()),
      assignableResults_(checker->Allocator()->Adapter()),
      subtypeResults_(checker->Allocator()->Adapter()),
      identicalRelationStack_(checker->Allocator()->Adapter()),
      subtypeRelationStack_(checker->Allocator()->Adapter())
{
}

bool TypeRelation::IsIdenticalTo(Type const *first, Type const *second)
{
    checker_->Types().CheckType(first);
    checker_->Types().CheckType(second);
    CacheScope cacheScope(this);
    if (first == nullptr || second == nullptr) {
        PreventCaching();
        return false;
    }
    first = SourceJudgmentType(first);
    second = SourceJudgmentType(second);
    if (first == second) {
        return true;
    }

    TypePair const key {first, second};
    TypePair const reversePair {second, first};
    // Completed recursive types may close a coinductive proof cycle. Re-entry
    // while constructing an alias is incomplete evidence, including when union
    // normalization asks about an obligation from the enclosing expansion.
    if (IsIdenticalRelationInProgress(key) || IsIdenticalRelationInProgress(reversePair)) {
        PreventCaching();
        return !IsUnresolvedRecursiveAlias(first) && !IsUnresolvedRecursiveAlias(second);
    }
    if (auto cached = identicalResults_.find(key); cached != identicalResults_.end()) {
        return cached->second;
    }

    identicalRelationStack_.push_back(key);
    bool identical = CheckIdentity(first, second);
    if (identical || (!IsUnresolvedRecursiveAlias(first) && !IsUnresolvedRecursiveAlias(second))) {
        cacheScope.Publish(identicalResults_, key, identical);
        cacheScope.Publish(identicalResults_, reversePair, identical);
    }
    identicalRelationStack_.pop_back();
    return identical;
}

bool TypeRelation::IsSubtypeOf(Type const *sub, Type const *super)
{
    checker_->Types().CheckType(super);
    checker_->Types().CheckType(sub);
    CacheScope cacheScope(this);
    if (super == nullptr || sub == nullptr) {
        // A missing construction input cannot support a completed negative proof.
        PreventCaching();
        return false;
    }
    sub = SourceJudgmentType(sub);
    super = SourceJudgmentType(super);
    if (LIKELY(super == sub)) {
        return true;
    }
    if (sub->IsNeverType()) {
        return true;
    }
    TypePair const key {sub, super};
    if (auto cached = subtypeResults_.find(key); cached != subtypeResults_.end()) {
        return cached->second;
    }
    if (std::find(subtypeRelationStack_.begin(), subtypeRelationStack_.end(), key) != subtypeRelationStack_.end()) {
        // Recursive structural types close a coinductive proof. An inner result
        // depending on that assumption is not an independently cacheable fact.
        PreventCaching();
        return !IsUnresolvedRecursiveAlias(sub) && !IsUnresolvedRecursiveAlias(super);
    }
    subtypeRelationStack_.push_back(key);
    bool related = IsIdenticalTo(super, sub) || CheckSubtype(sub, super);
    subtypeRelationStack_.pop_back();
    cacheScope.Publish(subtypeResults_, key, related);
    return related;
}

AssignmentResult TypeRelation::GetAssignmentResult(Type const *source, Type const *target)
{
    ES2PANDA_ASSERT(source != nullptr && target != nullptr);
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    CacheScope cacheScope(this);
    source = SourceJudgmentType(source);
    target = SourceJudgmentType(target);
    if (source == target) {
        return AssignmentResult::ACCEPTED;
    }
    TypePair const key {source, target};
    if (auto cached = assignableResults_.find(key); cached != assignableResults_.end()) {
        return cached->second;
    }
    auto result = IsSubtypeOf(source, target) ? AssignmentResult::ACCEPTED : CheckImplicitConversion(source, target);
    cacheScope.Publish(assignableResults_, key, result);
    return result;
}

TypeRelation::CastResult TypeRelation::GetCastResult(Type const *source, Type const *target)
{
    ES2PANDA_ASSERT(source != nullptr && target != nullptr);
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    source = SourceJudgmentType(source);
    target = SourceJudgmentType(target);
    if (IsSubtypeOf(source, target)) {
        return CastResult::ACCEPTED;
    }
    if (source->IsTypeAliasType() || target->IsTypeAliasType()) {
        bool sourceAlias = source->IsTypeAliasType();
        auto const *alias = (sourceAlias ? source : target)->AsTypeAliasType();
        if (!CanExpandAlias(alias)) {
            return CastResult::REJECTED;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return GetCastResult(sourceAlias ? alias->GetTargetType() : source,
                             sourceAlias ? target : alias->GetTargetType());
    }

    // A source assertion is not a value-conversion request. Literal contextual
    // typing has already selected its numeric type before this judgment runs.
    // In particular, Int as Long must not turn into unbox/widen/box in lowering.
    auto const *unboxedSource = checker_->MaybeUnboxType(source);
    auto const *unboxedTarget = checker_->MaybeUnboxType(target);
    constexpr auto NUMERIC = TypeFlag::NUMERIC | TypeFlag::CHAR;
    if (unboxedSource->HasTypeFlag(NUMERIC) && unboxedTarget->HasTypeFlag(NUMERIC) &&
        !IsIdenticalTo(unboxedSource, unboxedTarget)) {
        return CastResult::REJECTED;
    }
    if (source->IsPrimitiveType() && target->IsPrimitiveType()) {
        return CastResult::REJECTED;
    }

    // Do not try to prove that a reference assertion can succeed. Even disjoint
    // source types have a defined runtime check, and unions require no search
    // for a supposedly overlapping constituent or implicit-conversion target.
    return CastResult::ACCEPTED;
}

bool TypeRelation::IsRuntimeIdenticalTo(Type const *first, Type const *second)
{
    RuntimeTypeQuery query(checker_->Types());
    return query.Get(first) == query.Get(second);
}

bool TypeRelation::IsRuntimeSubtypeOf(GlobalTypeContext const &types, RuntimeType const &sub, RuntimeType const &super)
{
    RuntimeTypeQuery query(types);
    auto lock = query.Lock();
    std::vector<std::pair<ObjectType const *, RuntimeType const *>> hierarchyProofs;
    auto relate = [&](auto &&self, RuntimeType const &source, RuntimeType const &target, uint32_t sourceRank,
                      uint32_t targetRank) -> bool {
        using Kind = RuntimeType::Kind;
        if (target.kind == Kind::INVALID || source.kind == Kind::INVALID)
            return false;
        if (sourceRank == targetRank && target == source)
            return true;
        if (target.kind == Kind::PRIMITIVE || source.kind == Kind::PRIMITIVE)
            return false;
        if (target.kind == Kind::ANY)
            return true;
        if (source.kind == Kind::ANY)
            return false;
        if (target.kind == Kind::NEVER)
            return false;
        if (source.kind == Kind::NEVER)
            return true;
        if (source.kind == Kind::UNION) {
            return std::all_of(source.members.begin(), source.members.end(), [&](auto const *member) {
                return self(self, *member, target, member->rank, targetRank);
            });
        }
        if (target.kind == Kind::UNION) {
            return std::any_of(target.members.begin(), target.members.end(), [&](auto const *member) {
                return self(self, source, *member, sourceRank, member->rank);
            });
        }
        if (target.kind == Kind::ARRAY) {
            if (source.kind != Kind::ARRAY)
                return false;
            auto const &sourceElement = sourceRank == 1 ? *source.members[0] : source;
            auto const &targetElement = targetRank == 1 ? *target.members[0] : target;
            return self(self, sourceElement, targetElement, sourceRank == 1 ? sourceElement.rank : sourceRank - 1,
                        targetRank == 1 ? targetElement.rank : targetRank - 1);
        }
        if (source.kind == Kind::ARRAY) {
            return target.kind == Kind::NOMINAL && target == query.Get(types.GlobalTypes()->GlobalObjectType());
        }
        if (source.kind != Kind::NOMINAL)
            return false;
        auto const *object = source.nominal;
        auto proof = std::make_pair(object, &target);
        if (std::find(hierarchyProofs.begin(), hierarchyProofs.end(), proof) != hierarchyProofs.end())
            return false;
        hierarchyProofs.push_back(proof);
        auto extends = [&](ObjectType const *base) {
            auto const &view = query.Get(base);
            return self(self, view, target, view.rank, targetRank);
        };
        auto result = (object->SuperType() != nullptr && extends(object->SuperType())) ||
                      std::any_of(object->Interfaces().begin(), object->Interfaces().end(), extends);
        hierarchyProofs.pop_back();
        return result;
    };
    return relate(relate, sub, super, sub.rank, super.rank);
}

bool TypeRelation::IsRuntimeSubtypeOf(Type const *sub, Type const *super)
{
    RuntimeTypeQuery query(checker_->Types());
    return IsRuntimeSubtypeOf(checker_->Types(), query.Get(sub), query.Get(super));
}

bool TypeRelation::IsRuntimeSubtypeOf(RuntimeType const &sub, RuntimeType const &super)
{
    return IsRuntimeSubtypeOf(checker_->Types(), sub, super);
}

// Judgment implementation and proof/cache helpers.
static bool IsUnresolvedRecursiveAlias(Type const *type)
{
    return type->IsTypeAliasType() && type->AsTypeAliasType()->IsUnresolvedRecursive();
}

void TypeRelation::PreventCaching() const
{
    if (cacheScope_ != nullptr) {
        cacheScope_->PreventCaching();
    }
}

bool TypeRelation::IsIdenticalRelationInProgress(TypePair key) const
{
    return std::find(identicalRelationStack_.begin(), identicalRelationStack_.end(), key) !=
           identicalRelationStack_.end();
}

// Alias expansion is a construction dependency, not a property of identity.
bool TypeRelation::CanExpandAlias(TypeAliasType const *alias) const
{
    if (alias->targetType_ == nullptr) {
        // The declaration builder has not published this target yet.
        PreventCaching();
        return false;
    }
    return true;
}

static bool RemovesNullishFields(ObjectType const *type)
{
    auto const *projection = type->GetUtilityProjection();
    return projection != nullptr && projection->removeNullish;
}

static bool HasSameNominalOrigin(ObjectType const *first, ObjectType const *second)
{
    // Recheck may reuse editable declaration syntax for a different completed
    // semantic header. Applications and qualifiers retain their immutable
    // declaration origin; an AST address alone is not a semantic identity.
    return first->GetConstOriginalBaseType() == second->GetConstOriginalBaseType();
}

bool TypeRelation::CheckIdentity(Type const *first, Type const *second)
{
    auto equalArguments = [this](auto const &left, auto const &right) {
        return left.size() == right.size() &&
               std::equal(left.begin(), left.end(), right.begin(),
                          [this](auto const *a, auto const *b) { return this->IsIdenticalTo(a, b); });
    };
    // A declaration AST can survive a public edit while its semantic target
    // changes. Only a shared immutable alias origin permits the argument-only
    // shortcut; distinct origins must compare their actual recursive graphs.
    if (first->IsTypeAliasType() || second->IsTypeAliasType()) {
        auto const *alias = (first->IsTypeAliasType() ? first : second)->AsTypeAliasType();
        auto const *other = first->IsTypeAliasType() ? second : first;
        if (other->IsTypeAliasType() && alias->IsRecursive() && other->AsTypeAliasType()->IsRecursive() &&
            alias->GetBaseType() == other->AsTypeAliasType()->GetBaseType()) {
            return equalArguments(alias->typeArguments_, other->AsTypeAliasType()->typeArguments_);
        }
        auto const *target = alias->GetTargetType();
        if (target == nullptr)
            PreventCaching();
        return target != nullptr && IsIdenticalTo(target, other);
    }
    if (first->HasTypeFlag(TypeFlag::READONLY) != second->HasTypeFlag(TypeFlag::READONLY))
        return false;
    if (first->IsUndefinedType())
        return second->IsUndefinedType();
    if (first->IsTypeParameter()) {
        return second->IsTypeParameter() &&
               first->AsTypeParameter()->GetOriginal() == second->AsTypeParameter()->GetOriginal();
    }
    if (first->IsWildcardType()) {
        return second->IsWildcardType() &&
               IsIdenticalTo(first->AsWildcardType()->GetUnderlying(), second->AsWildcardType()->GetUnderlying());
    }
    if (first->IsArrayType()) {
        return second->IsArrayType() && first->AsArrayType()->IsValueArray() == second->AsArrayType()->IsValueArray() &&
               IsIdenticalTo(first->AsArrayType()->ElementType(), second->AsArrayType()->ElementType());
    }
    if (first->IsTupleType()) {
        if (!second->IsTupleType() || first->AsTupleType()->GetTupleSize() != second->AsTupleType()->GetTupleSize())
            return false;
        for (size_t i = 0; i < first->AsTupleType()->GetTupleSize(); ++i) {
            if (!IsIdenticalTo(first->AsTupleType()->GetTypeAtIndex(i), second->AsTupleType()->GetTypeAtIndex(i)))
                return false;
        }
        return true;
    }
    if (first->IsUnionType()) {
        if (!second->IsUnionType())
            return false;
        auto left = GetUnionMembers(first->AsUnionType());
        auto right = GetUnionMembers(second->AsUnionType());
        auto included = [this](auto const &a, auto const &b) {
            return std::all_of(a.begin(), a.end(), [&](auto *member) {
                return std::any_of(b.begin(), b.end(), [&](auto *other) { return IsIdenticalTo(member, other); });
            });
        };
        return included(left, right) && included(right, left);
    }
    if (first->IsReadonlyType())
        return second->IsReadonlyType() &&
               IsIdenticalTo(first->AsReadonlyType()->GetUnderlying(), second->AsReadonlyType()->GetUnderlying());
    if (first->IsNonNullishType())
        return second->IsNonNullishType() &&
               IsIdenticalTo(first->AsNonNullishType()->GetUnderlying(), second->AsNonNullishType()->GetUnderlying());
    if (first->IsAwaitedType())
        return second->IsAwaitedType() &&
               IsIdenticalTo(first->AsAwaitedType()->GetUnderlying(), second->AsAwaitedType()->GetUnderlying());
    if (first->IsReturnTypeUtilityType())
        return second->IsReturnTypeUtilityType() && IsIdenticalTo(first->AsReturnTypeUtilityType()->GetUnderlying(),
                                                                  second->AsReturnTypeUtilityType()->GetUnderlying());
    if (first->IsArrowType()) {
        ES2PANDA_ASSERT(!first->IsMethodType());
        ES2PANDA_ASSERT(!second->IsMethodType());
        return second->IsArrowType() &&
               CheckFunctionIdentity(first->AsArrowType()->ArrowSignature(), second->AsArrowType()->ArrowSignature());
    }
    if (first->IsStringType()) {
        return second->IsStringType() && first->IsStringLiteralType() == second->IsStringLiteralType() &&
               (!first->IsStringLiteralType() ||
                first->AsStringType()->GetValue() == second->AsStringType()->GetValue());
    }
    if (first->IsBigIntType())
        return second->IsBigIntType();
    if (first->IsObjectType()) {
        return second->IsObjectType() && !second->IsStringType() && !second->IsBigIntType() &&
               HasSameNominalOrigin(first->AsObjectType(), second->AsObjectType()) &&
               RemovesNullishFields(first->AsObjectType()) == RemovesNullishFields(second->AsObjectType()) &&
               first->AsObjectType()->IsRequired() == second->AsObjectType()->IsRequired() &&
               equalArguments(first->AsObjectType()->TypeArguments(), second->AsObjectType()->TypeArguments());
    }
    // Primitive constants have the same source type as their nonconstant form.
    constexpr auto ATOMIC =
        TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN | TypeFlag::ANY | TypeFlag::NEVER | TypeFlag::NULL_TYPE;
    return (first->TypeFlags() & ATOMIC) != 0 && (first->TypeFlags() & ATOMIC) == (second->TypeFlags() & ATOMIC);
}

bool TypeRelation::CheckFunctionIdentity(Signature const *first, Signature const *second)
{
    // Function values are instantiated by expression checking. Parameters of
    // enclosing declarations retain their own identities; a relation must not
    // infer arguments or manufacture a substituted signature to make them fit.
    if (first->MinArgCount() != second->MinArgCount() || first->TypeParams().size() != second->TypeParams().size()) {
        return false;
    }
    for (size_t i = 0; i < first->TypeParams().size(); ++i) {
        if (!IsIdenticalTo(first->TypeParams()[i], second->TypeParams()[i]))
            return false;
    }
    return SignatureIsIdenticalTo(this, first, second);
}

static bool CanWidenPrimitive(Type const *source, Type const *target)
{
    // Character conversions have separate explicit-cast rules.
    constexpr auto TO_SHORT = TypeFlag::BYTE;
    constexpr auto TO_INT = TO_SHORT | TypeFlag::SHORT;
    constexpr auto TO_LONG = TO_INT | TypeFlag::INT;
    constexpr auto TO_FLOAT = TO_LONG | TypeFlag::LONG;
    constexpr auto TO_DOUBLE = TO_FLOAT | TypeFlag::FLOAT;
    switch (Checker::TypeKind(target)) {
        case TypeFlag::SHORT:
            return source->HasTypeFlag(TO_SHORT);
        case TypeFlag::INT:
            return source->HasTypeFlag(TO_INT);
        case TypeFlag::LONG:
            return source->HasTypeFlag(TO_LONG);
        case TypeFlag::FLOAT:
            return source->HasTypeFlag(TO_FLOAT);
        case TypeFlag::DOUBLE:
            return source->HasTypeFlag(TO_DOUBLE);
        default:
            return false;
    }
}

static AssignmentResult Assignment(bool accepted)
{
    return accepted ? AssignmentResult::ACCEPTED : AssignmentResult::REJECTED;
}

static AssignmentResult CheckUnionAssignment(TypeRelation *relation, Type const *source, UnionType const *target)
{
    // Prefer preserving a reference representation over converting its value.
    if (relation->IsSubtypeOf(relation->GetChecker()->MaybeBoxType(source), target)) {
        return AssignmentResult::ACCEPTED;
    }
    AssignmentResult result {AssignmentResult::REJECTED};
    for (auto const *member : relation->GetUnionMembers(target)) {
        auto candidate = relation->GetAssignmentResult(source, member);
        if (candidate == AssignmentResult::AMBIGUOUS ||
            (candidate == AssignmentResult::ACCEPTED && result == AssignmentResult::ACCEPTED)) {
            return AssignmentResult::AMBIGUOUS;
        }
        if (candidate == AssignmentResult::ACCEPTED) {
            result = candidate;
        }
    }
    return result;
}

AssignmentResult TypeRelation::CheckImplicitConversion(Type const *source, Type const *target)
{
    // Recovery acceptance must not be mistaken for a subtype proof.
    if (source->IsTypeError() || target->IsTypeError()) {
        return AssignmentResult::ACCEPTED;
    }
    if (source->IsTypeAliasType() || target->IsTypeAliasType()) {
        bool sourceAlias = source->IsTypeAliasType();
        auto const *alias = (sourceAlias ? source : target)->AsTypeAliasType();
        if (!CanExpandAlias(alias)) {
            return AssignmentResult::REJECTED;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return GetAssignmentResult(sourceAlias ? alias->GetTargetType() : source,
                                   sourceAlias ? target : alias->GetTargetType());
    }
    if (source->IsTypeParameter()) {
        // A read can use conversions established by the declared upper bound.
        // This does not replace the symbolic type in identity/subtyping, and a
        // bound on a write target never licenses assigning an arbitrary value to T.
        auto const *bound = GetDeclaredBound(source);
        if (bound == nullptr) {
            PreventCaching();
            return AssignmentResult::REJECTED;
        }
        return GetAssignmentResult(bound, target);
    }
    if (source->IsUnionType()) {
        // Subtype membership was already checked. A reference union has no
        // per-member value conversion without a runtime dispatch operation.
        return AssignmentResult::REJECTED;
    }
    if (source->IsEnumType()) {
        // The whole enum has its declared underlying value type. No member
        // introduces a separate type or refines that underlying type.
        return GetAssignmentResult(source->AsEnumType()->Underlying(), target);
    }
    if (target->IsUnionType()) {
        return CheckUnionAssignment(this, source, target->AsUnionType());
    }
    auto const *unboxedSource = checker_->MaybeUnboxType(source);
    auto const *unboxedTarget = checker_->MaybeUnboxType(target);
    if (unboxedSource->IsPrimitiveType() && unboxedTarget->IsPrimitiveType()) {
        return Assignment(IsIdenticalTo(unboxedSource, unboxedTarget) ||
                          CanWidenPrimitive(unboxedSource, unboxedTarget));
    }
    if (source->IsPrimitiveType()) {
        return Assignment(IsSubtypeOf(checker_->MaybeBoxType(source), target));
    }
    return AssignmentResult::REJECTED;
}

static bool MatchSubtypeArguments(TypeRelation *relation, ObjectType const *sub, ObjectType const *super)
{
    auto const &arguments = super->TypeArguments();
    auto const &sourceArguments = sub->TypeArguments();
    if (arguments.size() != sourceArguments.size()) {
        return false;
    }
    ES2PANDA_ASSERT(super->GetDeclNode() == sub->GetDeclNode());
    auto const &parameters = super->GetConstOriginalBaseType()->TypeArguments();
    ES2PANDA_ASSERT(!parameters.empty() || arguments.empty());
    if (parameters.empty()) {
        return true;
    }
    ES2PANDA_ASSERT(parameters.size() == arguments.size());
    for (size_t index = 0; index < arguments.size(); ++index) {
        auto const *parameter = parameters[index]->AsTypeParameter();
        auto const *source = sourceArguments[index];
        auto const *target = arguments[index];
        if (target->IsWildcardType()) {
            // A capture denotes an arbitrary valid argument of this binder.
            // The application's construction owns bound validation; this is not
            // a proof that the capture equals any particular argument.
            if (target->AsWildcardType()->GetUnderlying()->GetOriginal() != parameter->GetOriginal()) {
                return false;
            }
            continue;
        }
        if (source->IsWildcardType()) {
            bool matches =
                parameter->GetVariance() == TypeParameter::Variance::OUT
                    ? relation->IsSubtypeOf(source->AsWildcardType()->GetUnderlying()->GetConstraintType(), target)
                : parameter->GetVariance() == TypeParameter::Variance::IN
                    ? relation->IsSubtypeOf(target, relation->GetChecker()->GlobalNeverType())
                    : false;
            if (!matches) {
                return false;
            }
            continue;
        }
        auto variance = parameter->GetVariance();
        bool matches = variance == TypeParameter::Variance::OUT
                           ? relation->IsSubtypeOf(sourceArguments[index], arguments[index])
                       : variance == TypeParameter::Variance::IN
                           ? relation->IsSubtypeOf(arguments[index], sourceArguments[index])
                           : relation->IsIdenticalTo(arguments[index], sourceArguments[index]);
        if (!matches) {
            return false;
        }
    }
    return true;
}

bool TypeRelation::CheckObjectSubtype(ObjectType const *sub, Type const *super)
{
    if (super->IsObjectType()) {
        auto const *object = super->AsObjectType();
        if (!sub->HasTypeFlag(TypeFlag::READONLY) || PreservesReadonlyAccess(checker_, object)) {
            if (sub->HasObjectFlag(ObjectFlags::CLASS | ObjectFlags::INTERFACE) && HasSameNominalOrigin(object, sub) &&
                (!RemovesNullishFields(object) || RemovesNullishFields(sub)) &&
                (!object->IsRequired() || sub->IsRequired()) && MatchSubtypeArguments(this, sub, object)) {
                return true;
            }
        }
    }
    if (sub->SuperType() != nullptr && IsSubtypeOf(sub->SuperType(), super)) {
        return true;
    }
    bool result = std::any_of(sub->Interfaces().begin(), sub->Interfaces().end(),
                              [&](auto const *interface) { return IsSubtypeOf(interface, super); });
    if (!result && !sub->IsHeaderComplete()) {
        // Construction can reserve a recursive application before its source
        // header completes. A missing ancestor here is an unfinished dependency,
        // not a completed negative subtype fact.
        PreventCaching();
    }
    return result;
}

static bool PreservesReadonlyAccess(Checker *checker, Type const *target)
{
    std::vector<Type const *> active;
    auto stable = [&](auto &&self, Type const *type) -> bool {
        if (type == nullptr) {
            return false;
        }
        if (type->IsReadonlyType() || type->HasTypeFlag(TypeFlag::READONLY) || type->IsAnyType() ||
            type->IsNeverType() || type->IsNullType() || type->IsUndefinedType() || type->IsVoidType() ||
            type == checker->GlobalObjectType()) {
            return true;
        }
        if (type->IsObjectType() && type->AsObjectType()->IsGlobalObjectType()) {
            // LEGACY: Object-origin utility views retain the existing root
            // access policy. Both callers still require an ordinary underlying
            // subtype proof; this does not make those qualified views top types.
            return true;
        }
        if (!type->IsUnionType() && !type->IsTypeAliasType() && !type->IsNonNullishType()) {
            return false;
        }
        if (std::find(active.begin(), active.end(), type) != active.end()) {
            return false;
        }
        active.push_back(type);
        bool result = [&]() {
            if (type->IsTypeAliasType()) {
                return self(self, type->AsTypeAliasType()->GetTargetType());
            }
            if (type->IsNonNullishType()) {
                return self(self, type->AsNonNullishType()->GetUnderlying());
            }
            auto const &members = type->AsUnionType()->ConstituentTypes();
            return std::all_of(members.begin(), members.end(), [&](auto *member) { return self(self, member); });
        }();
        active.pop_back();
        return result;
    };
    return stable(stable, target);
}

bool TypeRelation::CheckSubtype(Type const *sub, Type const *super)
{
    if (super->IsTypeAliasType() || sub->IsTypeAliasType()) {
        bool superAlias = super->IsTypeAliasType();
        auto const *alias = (superAlias ? super : sub)->AsTypeAliasType();
        if (!CanExpandAlias(alias)) {
            return false;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return IsSubtypeOf(superAlias ? sub : alias->GetTargetType(), superAlias ? alias->GetTargetType() : super);
    }
    if (sub->IsPrimitiveType() != super->IsPrimitiveType()) {
        return false;
    }
    if (super->IsAnyType())
        return true;
    if (sub->IsUnionType()) {
        return sub->AsUnionType()->AllOfConstituentTypes([&](auto const *type) { return IsSubtypeOf(type, super); });
    }
    if (super->IsUnionType() &&
        super->AsUnionType()->AnyOfConstituentTypes([&](auto const *type) { return IsSubtypeOf(sub, type); })) {
        return true;
    }
    if (sub->IsReadonlyType()) {
        return PreservesReadonlyAccess(checker_, super) &&
               IsSubtypeOf(sub->AsReadonlyType()->GetUnderlying(),
                           super->IsReadonlyType() ? super->AsReadonlyType()->GetUnderlying() : super);
    }
    if (super->IsReadonlyType()) {
        return IsSubtypeOf(sub, super->AsReadonlyType()->GetUnderlying());
    }
    // Try union membership before expanding a parameter: T is below T|undefined.
    // If no member suffices, the whole union may still contain the parameter's bound.
    if (sub->IsTypeParameter()) {
        return IsSubtypeOf(sub->AsTypeParameter()->GetConstraintType(), super);
    }
    if (sub->IsWildcardType()) {
        // Reading a captured argument exposes its upper bound. The reverse
        // direction remains invalid: an arbitrary bound value cannot be written
        // into an unknown type argument.
        return IsSubtypeOf(sub->AsWildcardType()->GetUnderlying(), super);
    }
    if (sub->IsNonNullishType()) {
        auto const *underlying = sub->AsNonNullishType()->GetUnderlying();
        if (super->IsNonNullishType()) {
            return IsSubtypeOf(underlying, super->AsNonNullishType()->GetUnderlying());
        }
        // LEGACY: this specialized walker covers only the representable cases
        // of nullish exclusion. It is not a general difference-type proof.
        // Removing nullish values from a symbolic bound must not discard the
        // binder itself. Try that fact first, then read its non-nullish bound
        // structurally; the relation does not construct a replacement type.
        std::vector<Type const *> active;
        auto check = [&](auto &&self, Type const *value) -> bool {
            if (value == nullptr) {
                PreventCaching();
                return false;
            }
            if (value->DefinitelyNullish() || IsSubtypeOf(value, super)) {
                return true;
            }
            if (std::find(active.begin(), active.end(), value) != active.end()) {
                PreventCaching();
                return false;
            }
            active.push_back(value);
            bool result = [&]() {
                if (value->IsAnyType()) {
                    // Excluding null and undefined from Any does not establish
                    // Object membership or any nominal declaration surface.
                    return false;
                }
                if (value->IsTypeAliasType()) {
                    return self(self, value->AsTypeAliasType()->GetTargetType());
                }
                if (value->IsReadonlyType() && PreservesReadonlyAccess(checker_, super)) {
                    return self(self, value->AsReadonlyType()->GetUnderlying());
                }
                if (value->IsTypeParameter()) {
                    return self(self, value->AsTypeParameter()->GetConstraintType());
                }
                if (value->IsUnionType()) {
                    return value->AsUnionType()->AllOfConstituentTypes(
                        [&](auto const *member) { return self(self, member); });
                }
                return false;
            }();
            active.pop_back();
            return result;
        };
        return check(check, underlying);
    }
    if (super->IsUnionType()) {
        return false;
    }
    if (super->IsNonNullishType()) {
        auto const *underlying = super->AsNonNullishType()->GetUnderlying();
        return !underlying->IsTypeParameter() && !sub->PossiblyNullish() && IsSubtypeOf(sub, underlying);
    }
    if (sub->IsAwaitedType()) {
        if (super->IsAwaitedType()) {
            return IsSubtypeOf(sub->AsAwaitedType()->GetUnderlying(), super->AsAwaitedType()->GetUnderlying());
        }
        bool result = true;
        VisitAwaitedConstituents(checker_->Types(), sub, [&](Type const *value) {
            if (value == nullptr) {
                PreventCaching();
                result = false;
            } else {
                result = IsSubtypeOf(value, super) && result;
            }
        });
        return result;
    }
    if (sub->IsReturnTypeUtilityType()) {
        return super->IsReturnTypeUtilityType() && IsSubtypeOf(sub->AsReturnTypeUtilityType()->GetUnderlying(),
                                                               super->AsReturnTypeUtilityType()->GetUnderlying());
    }
    if (sub->IsArrayType()) {
        if (super->IsObjectType()) {
            return IsSubtypeOf(checker_->GlobalObjectType(), super);
        }
        if (!super->IsArrayType() ||
            (sub->HasTypeFlag(TypeFlag::READONLY) && !super->HasTypeFlag(TypeFlag::READONLY))) {
            return false;
        }
        auto const *source = sub->AsArrayType();
        auto const *target = super->AsArrayType();
        return source->IsValueArray() == target->IsValueArray() &&
               (target->IsValueArray() ? IsIdenticalTo(target->ElementType(), source->ElementType())
                                       : IsSubtypeOf(source->ElementType(), target->ElementType()));
    }
    if (super->IsTupleType() || sub->IsTupleType()) {
        if (super->IsObjectType() && IsSubtypeOf(checker_->GlobalObjectType(), super)) {
            return true;
        }
        if (sub->HasTypeFlag(TypeFlag::READONLY) && !super->HasTypeFlag(TypeFlag::READONLY)) {
            return false;
        }
        if (super->IsObjectType()) {
            return IsSubtypeOf(sub->AsTupleType()->GetWrapperType(), super);
        }
        if (sub->IsObjectType()) {
            return IsSubtypeOf(sub, super->AsTupleType()->GetWrapperType());
        }
        if (!super->IsTupleType() || !sub->IsTupleType()) {
            return false;
        }
        auto const *target = super->AsTupleType();
        auto const *source = sub->AsTupleType();
        if (target->GetTupleSize() > source->GetTupleSize()) {
            return false;
        }
        for (size_t index = 0; index < target->GetTupleSize(); ++index) {
            bool matches = IsIdenticalTo(target->GetTypeAtIndex(index), source->GetTypeAtIndex(index));
            if (!matches) {
                return false;
            }
        }
        return true;
    }
    if (super->IsStringType() && !super->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_STRING)) {
        return !super->IsStringLiteralType() && IsSubtypeOf(sub, checker_->GlobalBuiltinStringType());
    }
    if (sub->IsStringType() && !sub->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_STRING)) {
        return !super->IsStringLiteralType() && IsSubtypeOf(checker_->GlobalBuiltinStringType(), super);
    }
    // Arrows describe one source call shape. Nominal FunctionN/FunctionRN
    // interfaces describe independent named invocation methods; an implementation
    // of one does not necessarily implement another, even for equal call shapes.
    // Only arrow-to-arrow subtyping is structural. Lambda lowering supplies its
    // runtime protocols, and explicit assertions check those protocols at runtime.
    // Treating an arbitrary nominal invocation interface as an arrow also creates
    // transitive paths to interfaces the original object does not implement.
    if (sub->IsArrowType()) {
        return super->IsArrowType() ? IsSignatureSubtypeOf(this, sub->AsArrowType()->ArrowSignature(),
                                                           super->AsArrowType()->ArrowSignature())
                                    : IsSubtypeOf(checker_->GlobalBuiltinFunctionType(), super);
    }
    return sub->IsObjectType() && CheckObjectSubtype(sub->AsObjectType(), super);
}

static Type const *ParameterAt(TypeRelation *relation, Signature const *signature, size_t index)
{
    if (index < signature->ArgCount()) {
        return signature->Params()[index]->TsType();
    }
    if (!signature->HasRestParameter()) {
        return nullptr;
    }
    auto const *rest = signature->RestVar()->TsType();
    if (rest->IsTupleType()) {
        auto const *tuple = rest->AsTupleType();
        index -= signature->ArgCount();
        return index < tuple->GetTupleSize() ? tuple->GetTypeAtIndex(index) : nullptr;
    }
    return relation->GetChecker()->GetElementTypeOfArray(rest);
}

static bool IsSignatureSubtypeOf(TypeRelation *relation, Signature const *sub, Signature const *super)
{
    if (super->MinimumParameterCount() < sub->MinimumParameterCount() ||
        (sub->HasRestParameter() && !super->HasRestParameter())) {
        return false;
    }
    // Compare each fixed position and one position past both finite prefixes.
    // Beyond that point, either a signature ignores arguments or its array-rest
    // element repeats forever. A function may ignore extra arguments, but every
    // argument it consumes must be accepted without an implicit conversion.
    // Rest containers are packed by call/lambda lowering; mutable tuple subtype
    // rules do not describe the contravariance of the individual arguments.
    auto positions = std::max(sub->FixedParameterCount(), super->FixedParameterCount());
    for (size_t index = 0; index <= positions; ++index) {
        auto const *source = ParameterAt(relation, sub, index);
        auto const *target = ParameterAt(relation, super, index);
        // Subtyping must preserve every position consumed by the source,
        // including optional positions. Accepting Any at a missing target
        // position would discard the source call shape. This restriction is
        // independent of the parameter's type.
        if (source != nullptr && (target == nullptr || !relation->IsSubtypeOf(target, source))) {
            return false;
        }
    }
    return relation->IsSubtypeOf(sub->ReturnType(), super->ReturnType());
}

// LEGACY overload coverage approximation; see SignatureParametersCoveredBy.
// This compares accepted assignments, not normalized callable-domain inclusion.
static bool IsCoveredByDetailedCheck(TypeRelation *relation, Signature const *super, Signature const *sub)
{
    auto const *checker = relation->GetChecker();
    // Signature coverage compares types; it must not convert the caller's expression.

    auto const checkCompatibility = [relation](Type const *subT, Type const *superT) -> bool {
        if (subT->IsTypeError() || superT->IsTypeError()) {
            return false;
        }

        if (subT == superT) {
            return true;
        }

        return relation->IsAssignableTo(superT, subT);
    };

    size_t const argsToProcess =
        std::max(sub->ArgCount(), super->ArgCount()) + (sub->HasRestParameter() || super->HasRestParameter());

    for (size_t idx = 0; idx < argsToProcess; ++idx) {
        Type const *subParamType = nullptr;
        Type const *superParamType = nullptr;

        if (idx < sub->ArgCount()) {
            subParamType = sub->Params()[idx]->TsType();
        } else if (sub->HasRestParameter() && util::Helpers::IsArrayType(sub->RestVar()->TsType())) {
            subParamType = checker->GetElementTypeOfArray(sub->RestVar()->TsType());
        } else {
            return false;
        }

        if (idx < super->ArgCount()) {
            superParamType = super->Params()[idx]->TsType();
        } else if (super->HasRestParameter() && util::Helpers::IsArrayType(super->RestVar()->TsType())) {
            superParamType = checker->GetElementTypeOfArray(super->RestVar()->TsType());
        } else {
            break;
        }

        if (!checkCompatibility(subParamType, superParamType)) {
            return false;
        }
    }

    return true;
}

bool SignatureParametersCoveredBy(TypeRelation *relation, Signature const *super, Signature const *sub)
{
    if (sub->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
        super->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }

    if (sub->GetSignatureInfo()->typeParams.size() != super->GetSignatureInfo()->typeParams.size()) {
        return false;
    }

    if (sub->MinArgCount() > super->MinArgCount()) {
        return false;
    }

    if (super->HasRestParameter() && !sub->HasRestParameter()) {
        return false;
    }

    return IsCoveredByDetailedCheck(relation, super, sub);
}

bool CheckTypeParameterConstraints(TypeRelation *relation, Span<Type const *const> typeParameters1,
                                   Span<Type const *const> typeParameters2)
{
    auto const paramNumber = typeParameters1.Size();
    if (paramNumber != typeParameters2.Size()) {
        return false;
    }

    if (paramNumber > 0U) {
        for (std::size_t i = 0U; i < paramNumber; ++i) {
            auto const *const c1 = typeParameters1[i]->AsTypeParameter()->GetConstraintType();
            auto const *const c2 = typeParameters2[i]->AsTypeParameter()->GetConstraintType();
            if (!relation->IsSubtypeOf(c2, c1)) {  // contravariance check
                return false;
            }
        }
    }
    return true;
}

bool SignatureIsIdenticalTo(TypeRelation *relation, Signature const *source, Signature const *target)
{
    source->CheckDomain(relation->GetChecker()->Types());
    target->CheckDomain(relation->GetChecker()->Types());
    return source == target || (SignatureParametersIdentical(relation, source, target) &&
                                relation->IsIdenticalTo(source->ReturnType(), target->ReturnType()));
}

bool SignatureParametersIdentical(TypeRelation *relation, Signature const *first, Signature const *second)
{
    if (first->ArgCount() != second->ArgCount() || first->HasRestParameter() != second->HasRestParameter() ||
        first->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
            second->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }
    for (size_t i = 0; i < first->ArgCount(); ++i) {
        if (!relation->IsIdenticalTo(first->Params()[i]->TsType(), second->Params()[i]->TsType())) {
            return false;
        }
    }
    return !first->HasRestParameter() ||
           relation->IsIdenticalTo(first->RestVar()->TsType(), second->RestVar()->TsType());
}

bool SignatureParametersCanOverride(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    if (base->ArgCount() != derived->ArgCount() || base->HasRestParameter() != derived->HasRestParameter() ||
        base->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
            derived->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }
    for (size_t i = 0; i < base->ArgCount(); ++i) {
        if (!relation->IsSubtypeOf(base->Params()[i]->TsType(), derived->Params()[i]->TsType())) {
            return false;
        }
    }
    return !base->HasRestParameter() ||
           relation->IsIdenticalTo(base->RestVar()->TsType(), derived->RestVar()->TsType());
}

bool SignatureCanOverride(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    return SignatureParametersCanOverride(relation, base, derived) &&
           relation->IsSubtypeOf(derived->ReturnType(), base->ReturnType());
}

}  // namespace ark::es2panda::checker
