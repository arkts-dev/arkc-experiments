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

#include "ir/astNodeFlags.h"
#include "typeRelation.h"

#include <algorithm>

#include "checker/checker.h"
#include "checker/ETSchecker.h"
#include "checker/types/ets/etsEnumType.h"
#include "checker/types/signature.h"

namespace ark::es2panda::checker {
static bool IsUnresolvedRecursiveAlias(Type const *type)
{
    return type->IsETSTypeAliasType() && type->AsETSTypeAliasType()->IsUnresolvedRecursive();
}

// A completed subquery may still rely on an active proof assumption or an expression effect.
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

    void Publish(RelationHolder &holder, RelationHolder::RelationKey const &key, RelationResult result) const
    {
        if (cacheable_) {
            holder.Insert(key, {result});
        }
    }

    void PreventCaching()
    {
        cacheable_ = false;
    }

private:
    TypeRelation *relation_;
    CacheScope *parent_;
    bool cacheable_ {true};
};

void TypeRelation::PreventCaching() const
{
    if (cacheScope_ != nullptr) {
        cacheScope_->PreventCaching();
    }
}

ArenaAllocator *TypeRelation::Allocator()
{
    return checker_->ProgramAllocator();
}

bool TypeRelation::IsIdenticalRelationInProgress(uint64_t key) const
{
    return std::find(identicalRelationStack_.begin(), identicalRelationStack_.end(), key) !=
           identicalRelationStack_.end();
}

RelationHolder::RelationKey TypeRelation::CacheKey(Type const *source, Type const *target,
                                                  TypeRelationFlag flags) const
{
    ES2PANDA_ASSERT(source != nullptr);
    ES2PANDA_ASSERT(target != nullptr);
    return {RelationHolder::MakeTypePair(source->Id(), target->Id()), flags,
            helpers::ToUnderlying(checker_->Context().Status())};
}

RelationResult TypeRelation::CacheLookup(RelationHolder::RelationKey const &key, RelationHolder const &holder)
{
    auto const *entry = holder.Find(key);
    return entry == nullptr ? RelationResult::CACHE_MISS : entry->result;
}

bool TypeRelation::CheckTypeParameterConstraints(ArenaVector<Type *> const &typeParameters1,
                                                 ArenaVector<Type *> const &typeParameters2)
{
    auto const paramNumber = typeParameters1.size();
    if (paramNumber != typeParameters2.size()) {
        return false;
    }

    if (paramNumber > 0U) {
        PreventCaching();
        for (std::size_t i = 0U; i < paramNumber; ++i) {
            auto const *const c1 = typeParameters1[i]->AsETSTypeParameter()->GetConstraintType();
            auto const *const c2 = typeParameters2[i]->AsETSTypeParameter()->GetConstraintType();
            if (!IsSupertypeOf(c1, c2)) {  // contravariance check
                return false;
            }
        }
    }
    return true;
}

bool TypeRelation::IsIdenticalTo(Type *source, Type *target)
{
    CacheScope cacheScope(this);
    if (source == nullptr || target == nullptr) {
        return Result(false);
    }

    if (source == target) {
        return Result(true);
    }

    auto const key = CacheKey(source, target, flags_);
    auto const reversePair = RelationHolder::MakeTypePair(target->Id(), source->Id());
    // Recursive types are equal coinductively: reaching the same proof obligation closes the cycle.
    if (IsIdenticalRelationInProgress(key.typeIds) || IsIdenticalRelationInProgress(reversePair)) {
        PreventCaching();
        return Result(true);
    }

    result_ = CacheLookup(key, checker_->IdenticalResults());
    if (result_ == RelationResult::CACHE_MISS) {
        identicalRelationStack_.push_back(key.typeIds);
        checker_->ResolveStructuredTypeMembers(source);
        checker_->ResolveStructuredTypeMembers(target);
        result_ = RelationResult::FALSE;
        target->Identical(this, source);
        if (!IsTrue() && source->IsETSTypeAliasType() && source->AsETSTypeAliasType()->IsRecursive()) {
            source->Identical(this, target);
        }
        if (IsTrue() || (!IsUnresolvedRecursiveAlias(source) && !IsUnresolvedRecursiveAlias(target))) {
            cacheScope.Publish(checker_->IdenticalResults(), key, result_);
        }
        identicalRelationStack_.pop_back();
    }

    return IsTrue();
}

bool TypeRelation::SignatureIsIdenticalTo(Signature const *source, Signature const *target)
{
    if (source == target) {
        return Result(true);
    }

    Result(false);
    if (target->IsSubtypeOf(this, source), IsTrue()) {
        if (source->IsSubtypeOf(this, target), IsTrue()) {
            return Result(true);
        }
    }
    return Result(false);
}

bool TypeRelation::SignatureIsSupertypeOf(Signature const *super, Signature const *sub)
{
    if (super == sub) {
        return Result(true);
    }

    Result(false);
    sub->IsSubtypeOf(this, super);
    return IsTrue();
}

bool TypeRelation::SignatureIsCoveredBy(Signature *super, Signature *sub)
{
    if (super == sub) {
        return Result(true);
    }

    Result(false);
    sub->IsCoveredBy(this, super);
    return IsTrue();
}

bool TypeRelation::IsAssignableTo(Type *source, Type *target)
{
    CacheScope cacheScope(this);
    if (source == target) {
        return Result(true);
    }

    ES2PANDA_ASSERT(source);
    ES2PANDA_ASSERT(target);
    auto const key = CacheKey(source, target, flags_);
    // Keep the ordinary-query cache domain, consistently on lookup and every publication path.
    // Enum conversion effects still have to run for the current expression.
    bool const cacheable = key.flags == TypeRelationFlag::NONE && !source->IsETSEnumType();
    result_ = cacheable ? CacheLookup(key, checker_->AssignableResults()) : RelationResult::CACHE_MISS;
    if (result_ == RelationResult::CACHE_MISS) {
        // NOTE: we support assigning T to Readonly<T>, but do not support assigning Readonly<T> to T
        // more details in spec
        ES2PANDA_ASSERT(source != nullptr);
        ES2PANDA_ASSERT(target != nullptr);
        if (source->HasTypeFlag(TypeFlag::READONLY) && !target->HasTypeFlag(TypeFlag::READONLY)) {
            result_ = RelationResult::FALSE;
        }

        if (result_ != RelationResult::FALSE && IsIdenticalTo(source, target)) {
            if (cacheable) {
                cacheScope.Publish(checker_->AssignableResults(), key, result_);
            }
            return true;
        }

        if (result_ == RelationResult::ERROR) {
            // Return early to prevent logging same errors again
            return false;
        }

        result_ = RelationResult::FALSE;
        if (!source->AssignmentSource(this, target)) {
            target->AssignmentTarget(this, source);
        }

        if (cacheable) {
            cacheScope.Publish(checker_->AssignableResults(), key, result_);
        }
    }

    return result_ == RelationResult::TRUE;
}

bool TypeRelation::IsComparableTo(Type *source, Type *target)
{
    CacheScope cacheScope(this);
    auto const key = CacheKey(source, target, flags_);
    result_ = CacheLookup(key, checker_->ComparableResults());
    ES2PANDA_ASSERT(source != nullptr);
    ES2PANDA_ASSERT(target != nullptr);
    if (result_ == RelationResult::CACHE_MISS) {
        if (IsAssignableTo(source, target)) {
            return true;
        }

        result_ = RelationResult::FALSE;
        target->Compare(this, source);
        ES2PANDA_ASSERT(source != nullptr);
        cacheScope.Publish(checker_->ComparableResults(), key, result_);
    }

    return result_ == RelationResult::TRUE;
}

bool TypeRelation::IsCastableTo(Type *const source, Type *const target)
{
    CacheScope cacheScope(this);
    // Uncheckedness is this query's output; do not use a previous cast's output as a cache input.
    auto const key =
        CacheKey(source, target, static_cast<TypeRelationFlag>(flags_ & ~TypeRelationFlag::UNCHECKED_CAST));
    bool const cacheable = node_ != nullptr && !node_->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    result_ = cacheable ? CacheLookup(key, checker_->UncheckedCastableResult()) : RelationResult::CACHE_MISS;
    if (result_ == RelationResult::CACHE_MISS) {
        result_ = RelationResult::FALSE;
        flags_ |= TypeRelationFlag::UNCHECKED_CAST;

        source->Cast(this, target);
        if (!IsTrue()) {
            target->CastTarget(this, source);
        }

        if (!IsTrue()) {
            return false;
        }

        if (cacheable && UncheckedCast() && !node_->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF)) {
            cacheScope.Publish(checker_->UncheckedCastableResult(), key, result_);
        }

        return true;
    }

    // This holder contains only successful unchecked casts. Replay that output on a hit.
    flags_ |= TypeRelationFlag::UNCHECKED_CAST;
    return result_ == RelationResult::TRUE;
}

static Type *GetNumericEnumBaseType(ETSChecker *checker, ETSEnumType *enumType)
{
    ES2PANDA_ASSERT(checker != nullptr);
    ES2PANDA_ASSERT(enumType != nullptr);

    if (auto *enumAnnotatedType = enumType->EnumAnnotedType(); enumAnnotatedType != nullptr) {
        return enumAnnotatedType;
    }

    auto *enumSuperType = checker->GetSuperType(enumType);
    if (enumSuperType == nullptr || enumSuperType->TypeArguments().empty()) {
        return nullptr;
    }

    return enumSuperType->TypeArguments()[0];
}

bool TypeRelation::IsLegalBoxedPrimitiveConversion(Type *target, Type *source)
{
    ETSChecker *checker = this->GetChecker()->AsETSChecker();

    if (target == nullptr || source == nullptr) {
        return false;
    }

    if (target->IsETSUnionType() && source->IsETSObjectType()) {
        Type *sourceUnboxedType = checker->MaybeUnboxType(source);
        if (sourceUnboxedType == nullptr || !sourceUnboxedType->IsETSPrimitiveType()) {
            return false;
        }
        if (!target->AsETSUnionType()->AnyOfConstituentTypes([checker](Type *const constituent) {
                auto *targetUnboxedType = checker->MaybeUnboxType(constituent);
                return targetUnboxedType != nullptr && targetUnboxedType->IsETSPrimitiveType();
            })) {
            return false;
        }
        bool res = this->Result(this->IsAssignableTo(sourceUnboxedType, target));
        return res;
    }

    if (!target->IsETSObjectType() || !source->IsETSObjectType()) {
        return false;
    }

    if (!target->AsETSObjectType()->IsBoxedPrimitive() && !source->AsETSObjectType()->IsBoxedPrimitive()) {
        return false;
    }

    Type *targetUnboxedType = checker->MaybeUnboxType(target);
    Type *sourceUnboxedType = checker->MaybeUnboxType(source);

    if (source->IsETSNumericEnumType()) {
        auto *enumBaseType = GetNumericEnumBaseType(checker, source->AsETSEnumType());
        if (enumBaseType == nullptr) {
            return false;
        }
        sourceUnboxedType = checker->MaybeUnboxType(enumBaseType);
    }

    if (targetUnboxedType == nullptr || sourceUnboxedType == nullptr) {
        return false;
    }
    if (!targetUnboxedType->IsETSPrimitiveType() || !sourceUnboxedType->IsETSPrimitiveType()) {
        return false;
    }

    bool res = this->Result(this->IsAssignableTo(sourceUnboxedType, targetUnboxedType));
    return res;
}

bool TypeRelation::CanCrossPrimitiveReferenceBoundary(Type *super, Type *sub)
{
    if (super->IsETSPrimitiveType() == sub->IsETSPrimitiveType()) {
        return true;
    }

    auto *const primitive = super->IsETSPrimitiveType() ? super : sub;
    auto *const reference = super->IsETSPrimitiveType() ? sub : super;

    return primitive->IsETSVoidType() && Type::PossiblyETSUndefinedInRelation(reference, this);
}

bool TypeRelation::IsSupertypeOf(Type *super, Type *sub)
{
    CacheScope cacheScope(this);
    if (LIKELY(super == sub)) {
        return Result(true);
    }
    if (sub == nullptr) {
        return false;
    }
    /* Fast false check which is faster than even cache-hit case */
    if (!CanCrossPrimitiveReferenceBoundary(super, sub)) {
        return Result(false);
    }

    auto const key = CacheKey(super, sub, flags_);
    result_ = CacheLookup(key, checker_->SupertypeResults());
    if (result_ == RelationResult::CACHE_MISS) {
        if (!IsIdenticalTo(super, sub)) {
            result_ = RelationResult::FALSE;
            if (super->IsSupertypeOf(this, sub), !IsTrue()) {
                sub->IsSubtypeOf(this, super);
            }
        }

        cacheScope.Publish(checker_->SupertypeResults(), key, result_);
    }

    return result_ == RelationResult::TRUE;
}

bool TypeRelation::IsReadonlyTypeOf(Type *source, Type *target)
{
    if (!source->HasTypeFlag(TypeFlag::READONLY)) {
        return Result(false);
    }

    if (IsIdenticalTo(source, target)) {
        return Result(true);
    }

    IsSupertypeOf(source, target);
    return result_ == RelationResult::TRUE;
}

bool TypeRelation::CheckVarianceRecursively(Type *type, VarianceFlag varianceFlag)
{
    type->CheckVarianceRecursively(this, varianceFlag);
    return result_ == RelationResult::TRUE;
}

VarianceFlag TypeRelation::TransferVariant(VarianceFlag variance, VarianceFlag posVariance)
{
    if (posVariance == VarianceFlag::INVARIANT || variance == VarianceFlag::INVARIANT) {
        return VarianceFlag::INVARIANT;
    }

    if (posVariance == VarianceFlag::COVARIANT) {
        return variance;
    }

    return variance == VarianceFlag::CONTRAVARIANT ? VarianceFlag::COVARIANT : VarianceFlag::CONTRAVARIANT;
}

void TypeRelation::RaiseError(const diagnostic::DiagnosticKind &kind, const lexer::SourcePosition &loc) const
{
    RaiseError(kind, {}, loc);
}

void TypeRelation::RaiseError(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &list,
                              const lexer::SourcePosition &loc) const
{
    PreventCaching();
    checker_->LogError(kind, list, loc);
}
}  // namespace ark::es2panda::checker
