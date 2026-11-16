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

#include "typeRelation.h"

#include <algorithm>

#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/ets/conversion.h"
#include "checker/types/ets/types.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/signature.h"

namespace ark::es2panda::checker {
static bool IsUnresolvedRecursiveAlias(Type const *type)
{
    return type->IsTypeAliasType() && type->AsTypeAliasType()->IsUnresolvedRecursive();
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

    void Publish(RelationHolder &holder, RelationHolder::RelationKey const &key, bool result) const
    {
        if (cacheable_) {
            holder.Insert(key, result);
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
    return checker_->Allocator();
}

bool TypeRelation::IsIdenticalRelationInProgress(RelationHolder::TypePair key) const
{
    return std::find(identicalRelationStack_.begin(), identicalRelationStack_.end(), key) !=
           identicalRelationStack_.end();
}

RelationHolder::RelationKey TypeRelation::CacheKey(Type const *source, Type const *target, TypeRelationFlag flags) const
{
    ES2PANDA_ASSERT(source != nullptr);
    ES2PANDA_ASSERT(target != nullptr);
    return {{source, target}, flags, helpers::ToUnderlying(checker_->Analyzer().State().Status())};
}

bool TypeRelation::IsIdenticalTo(Type *source, Type *target)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    CacheScope cacheScope(this);
    if (source == nullptr || target == nullptr) {
        return false;
    }
    if (source == target) {
        return true;
    }

    auto const key = CacheKey(source, target, flags_);
    RelationHolder::TypePair const reversePair {target, source};
    // Recursive types are equal coinductively: reaching the same proof obligation closes the cycle.
    if (IsIdenticalRelationInProgress(key.types) || IsIdenticalRelationInProgress(reversePair)) {
        PreventCaching();
        return true;
    }
    if (auto *cached = checker_->IdenticalResults().Find(key); cached != nullptr) {
        return *cached;
    }

    identicalRelationStack_.push_back(key.types);
    bool identical = target->Identical(this, source);
    if (!identical && source->IsTypeAliasType() && source->AsTypeAliasType()->IsRecursive()) {
        identical = source->Identical(this, target);
    }
    if (identical || (!IsUnresolvedRecursiveAlias(source) && !IsUnresolvedRecursiveAlias(target))) {
        cacheScope.Publish(checker_->IdenticalResults(), key, identical);
    }
    identicalRelationStack_.pop_back();
    return identical;
}

enum class EnumAssignment { REJECT, REFERENCE, VALUE };

static EnumAssignment CheckEnumAssignment(TypeRelation *relation, EnumType *source, Type *target)
{
    auto *checker = relation->GetChecker();
    if (target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()) {
        return EnumAssignment::REFERENCE;
    }
    bool converts = false;
    if (source->IsStringEnumType()) {
        converts = target->IsStringType();
    } else if (target->IsObjectType()) {
        if (relation->IsIdenticalTo(target, checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType())) {
            return EnumAssignment::REFERENCE;
        }
        if (source->EnumAnnotedType() != nullptr || target->IsBuiltinNumeric()) {
            auto *element = source->EnumAnnotedType() != nullptr ? source->EnumAnnotedType() : source->Underlying();
            converts = relation->IsAssignableTo(element, target) ||
                       checker->CheckUnboxedTypeWidenable(target, checker->MaybeUnboxType(element));
        }
    } else if (target->HasTypeFlag(TypeFlag::NUMERIC)) {
        converts = relation->CheckBoxedPrimitiveConversion(checker->MaybeBoxType(target), source).kind ==
                   AssignmentKind::ACCEPTED;
    }
    return converts ? EnumAssignment::VALUE : EnumAssignment::REJECT;
}

static AssignmentResult Assignment(bool accepted)
{
    return accepted ? AssignmentKind::ACCEPTED : AssignmentKind::REJECTED;
}

static AssignmentResult AssignUnion(TypeRelation *relation, Type *source, UnionType *target)
{
    auto *checker = relation->GetChecker();
    auto *boxed = checker->MaybeBoxType(source);
    if (target->AnyOfConstituentTypes([&](auto *type) { return relation->IsIdenticalTo(boxed, type); })) {
        return AssignmentKind::ACCEPTED;
    }
    AssignmentKind result = AssignmentKind::REJECTED;
    for (auto *type : target->ConstituentTypes()) {
        auto candidate = relation->Assign(boxed, type);
        if (candidate.kind == AssignmentKind::ACCEPTED) {
            return candidate;
        }
        if (candidate.kind == AssignmentKind::AMBIGUOUS) {
            result = candidate.kind;
        }
    }
    if (boxed == source) {
        return relation->IsSupertypeOf(target, source) ? AssignmentKind::ACCEPTED : result;
    }
    bool related = false;
    for (auto *type : target->ConstituentTypes()) {
        auto candidate = relation->Assign(source, checker->MaybeUnboxType(type));
        if (candidate.kind != AssignmentKind::ACCEPTED) {
            if (candidate.kind == AssignmentKind::AMBIGUOUS) {
                result = candidate.kind;
            }
            continue;
        }
        if (related) {
            return AssignmentKind::AMBIGUOUS;
        }
        related = true;
    }
    return related ? AssignmentKind::ACCEPTED : result;
}

AssignmentResult TypeRelation::CheckAssignment(Type *source, Type *target)
{
    auto *relation = this;
    auto *checker = relation->GetChecker();
    // Preserve error recovery; candidate validity must not be inferred from this acceptance.
    if (source->IsTypeError() || target->IsTypeError() || source->IsNeverType() || target->IsAnyType()) {
        return AssignmentKind::ACCEPTED;
    }
    if (source->IsTypeAliasType()) {
        auto *alias = source->AsTypeAliasType();
        if (!alias->CanExpandRelation(relation)) {
            return AssignmentKind::REJECTED;
        }
        TypeExpansionContext::Scope expansion {*checker->ExpansionContext(), alias->GetBaseType()};
        return relation->Assign(alias->GetTargetType(), target);
    }
    if (target->IsTypeAliasType()) {
        auto *alias = target->AsTypeAliasType();
        if (!alias->CanExpandRelation(relation)) {
            return AssignmentKind::REJECTED;
        }
        TypeExpansionContext::Scope expansion {*checker->ExpansionContext(), alias->GetBaseType()};
        return relation->Assign(source, alias->GetTargetType());
    }
    if (source->IsUnionType()) {
        if (target->IsPrimitiveType()) {
            return AssignmentKind::REJECTED;
        }
        AssignmentResult result {AssignmentKind::ACCEPTED};
        for (auto *type : source->AsUnionType()->ConstituentTypes()) {
            auto constituent = relation->Assign(type, target);
            if (constituent.kind != AssignmentKind::ACCEPTED) {
                return constituent;
            }
            result.enumValues.insert(result.enumValues.end(), constituent.enumValues.begin(),
                                     constituent.enumValues.end());
        }
        return result;
    }
    if (target->IsUnionType()) {
        return AssignUnion(relation, source, target->AsUnionType());
    }
    if (target->IsReadonlyType()) {
        return Assignment(source->IsTypeParameter() &&
                          source->AsTypeParameter()->GetOriginal() == target->AsReadonlyType()->GetUnderlying());
    }
    if (target->IsNonNullishType() && !target->AsNonNullishType()->GetUnderlying()->IsTypeParameter()) {
        return Type::PossiblyETSNullishInRelation(source, relation)
                   ? AssignmentKind::REJECTED
                   : relation->Assign(source, target->AsNonNullishType()->GetUnderlying());
    }
    if (source->IsReadonlyType()) {
        // A readonly projection can be erased to Object, but not to its mutable underlying parameter.
        return Assignment(target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType());
    }
    if (source->IsTypeParameter() || source->IsWildcardType()) {
        relation->PreventCaching();
        auto *parameter =
            source->IsTypeParameter() ? source->AsTypeParameter() : source->AsWildcardType()->GetUnderlying();
        return Assignment(relation->IsSupertypeOf(target, parameter->GetConstraintType()));
    }
    if (target->IsTypeParameter()) {
        relation->PreventCaching();
        return Assignment(relation->IsSupertypeOf(target, source));
    }
    if (target->IsExtensionFuncHelperType()) {
        auto *helper = target->AsExtensionFuncHelperType();
        return Assignment(source->IsFunctionType() &&
                          (relation->IsAssignableTo(source, helper->ClassMethodType()) ||
                           relation->IsAssignableTo(source, helper->ExtensionMethodType())));
    }
    if (target->IsEnumType()) {
        return AssignmentKind::REJECTED;  // Enum identity was checked before entering this operation.
    }
    if (source->IsEnumType()) {
        auto conversion = CheckEnumAssignment(relation, source->AsEnumType(), target);
        auto result = Assignment(conversion != EnumAssignment::REJECT);
        if (conversion == EnumAssignment::VALUE) {
            result.enumValues.push_back(source);
        }
        return result;
    }
    if (source->IsPrimitiveType()) {
        if (target->IsPrimitiveType()) {
            return Assignment(conversion::CanWidenPrimitive(source, target));
        }
        if (!target->IsObjectType() || source->IsVoidType()) {
            return AssignmentKind::REJECTED;
        }
        if (!source->IsBooleanType() && relation->InAssignmentContext() &&
            !checker->CheckUnboxedTypeWidenable(target, source)) {
            return AssignmentKind::REJECTED;
        }
        return checker->CheckBoxedSourceTypeAssignable(relation, source, target);
    }
    if (target->IsPrimitiveType() || target->IsWildcardType() || target->IsNeverType()) {
        return AssignmentKind::REJECTED;
    }
    if (source->IsStringType() && target->IsStringType()) {
        return Assignment(
            !target->IsConstantType() ||
            (source->IsConstantType() && source->AsStringType()->GetValue() == target->AsStringType()->GetValue()));
    }
    if (target->IsBigIntType()) {
        return Assignment(source->IsBigIntType());
    }
    return Assignment(relation->IsSupertypeOf(target, source));
}

AssignmentResult TypeRelation::Assign(Type *source, Type *target)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    CacheScope cacheScope(this);
    if (source == target) {
        return AssignmentKind::ACCEPTED;
    }
    ES2PANDA_ASSERT(source != nullptr);
    ES2PANDA_ASSERT(target != nullptr);
    auto const key = CacheKey(source, target, flags_);
    // Boolean cache entries do not carry conversion plans.
    bool const cacheable = key.flags == TypeRelationFlag::NONE && !source->IsEnumType();
    if (auto *cached = cacheable ? checker_->AssignableResults().Find(key) : nullptr; cached != nullptr) {
        return Assignment(*cached);
    }

    bool const dropsReadonly = source->HasTypeFlag(TypeFlag::READONLY) && !target->HasTypeFlag(TypeFlag::READONLY);
    if (!dropsReadonly && IsIdenticalTo(source, target)) {
        if (cacheable) {
            cacheScope.Publish(checker_->AssignableResults(), key, true);
        }
        return AssignmentKind::ACCEPTED;
    }
    auto result = CheckAssignment(source, target);
    if (result.kind == AssignmentKind::AMBIGUOUS || !result.enumValues.empty()) {
        // Boolean cache entries cannot preserve diagnostic or conversion outcomes.
        PreventCaching();
    } else if (cacheable) {
        cacheScope.Publish(checker_->AssignableResults(), key, result.kind == AssignmentKind::ACCEPTED);
    }
    return result;
}

static bool CanCastPrimitive(TypeRelation *relation, Type *source, Type *target)
{
    if (source->IsVoidType() || !target->IsObjectType()) {
        return false;
    }
    auto *object = target->AsObjectType();
    auto *checker = relation->GetChecker();
    if (object->IsUnboxableObject() &&
        Checker::TypeKind(checker->MaybeUnboxType(target)) == Checker::TypeKind(source)) {
        return true;
    }
    return source->IsBooleanType() && !object->HasObjectFlag(ObjectFlags::BUILTIN_TYPE) &&
           relation->IsSupertypeOf(target, checker->GlobalBooleanBuiltinType());
}

static bool CanCastUnboxedPrimitive(const Type *source, const Type *target)
{
    if (Checker::TypeKind(source) == Checker::TypeKind(target) || conversion::CanWidenPrimitive(source, target)) {
        return true;
    }
    return (source->IsByteType() && target->IsCharType()) ||
           (source->IsCharType() && target->HasTypeFlag(TypeFlag::SHORT | TypeFlag::INT | TypeFlag::LONG |
                                                       TypeFlag::FLOAT | TypeFlag::DOUBLE));
}

static bool CanCastTuple(TypeRelation *relation, TupleType *source, Type *target)
{
    if (target->IsArrayType()) {
        auto *element = target->AsArrayType()->ElementType();
        return element->IsObjectType() &&
               std::all_of(source->GetTupleTypesList().begin(), source->GetTupleTypesList().end(),
                           [&](auto *type) { return relation->IsSupertypeOf(element, type); });
    }
    if (!target->IsTupleType() || source->GetTupleSize() != target->AsTupleType()->GetTupleSize()) {
        return false;
    }
    for (size_t index = 0; index < source->GetTupleSize(); ++index) {
        if (!relation->IsSupertypeOf(source->GetTypeAtIndex(index), target->AsTupleType()->GetTypeAtIndex(index))) {
            return false;
        }
    }
    return true;
}

TypeRelation::CastResult TypeRelation::CheckObjectCast(ObjectType *source, Type *target, bool explicitCast)
{
    if (checker_->Analyzer().HasStatus(CheckerStatus::IN_BRIDGE_TEST)) {
        SavedTypeRelationFlagsContext flags(this, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
        return IsSupertypeOf(source, target) ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (target->IsPrimitiveType()) {
        return source->IsUnboxableObject() && CanCastUnboxedPrimitive(checker_->MaybeUnboxType(source), target)
                   ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (target->HasTypeFlag(TypeFlag::ARRAY | TypeFlag::TUPLE)) {
        return conversion::CanNarrowReference(this, source, target) ? CastResult::CHECKED : CastResult::INVALID;
    }
    if (!target->IsObjectType()) {
        return CastResult::INVALID;
    }
    if (IsSupertypeOf(target, source)) {
        return CastResult::UNCHECKED;
    }
    if (conversion::CanNarrowReference(this, source, target)) {
        return CastResult::CHECKED;
    }
    if (!source->IsGeneric()) {
        return CastResult::INVALID;
    }
    {
        SavedTypeRelationFlagsContext flags(this, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
        if (!IsIdenticalTo(source, target)) {
            return CastResult::INVALID;
        }
    }
    PreventCaching();
    auto const &sourceArguments = source->TypeArguments();
    auto const &targetArguments = target->AsObjectType()->TypeArguments();
    if (sourceArguments.size() != targetArguments.size()) {
        return CastResult::INVALID;
    }
    for (size_t index = 0; index < sourceArguments.size(); ++index) {
        auto result = CheckCast(checker_->GetApparentType(sourceArguments[index]),
                                checker_->GetApparentType(targetArguments[index]), explicitCast);
        if (!CastAccepted(result)) {
            return result;
        }
    }
    return CastResult::UNCHECKED;
}

TypeRelation::CastResult TypeRelation::CheckUnionCast(Type *source, UnionType *target, bool explicitCast)
{
    auto *boxed = checker_->MaybeBoxType(source);
    for (auto *type : target->ConstituentTypes()) {
        if (IsIdenticalTo(boxed, type)) {
            return CastResult::UNCHECKED;
        }
    }
    auto failure = CastResult::INVALID;
    for (auto *type : target->ConstituentTypes()) {
        auto result = CheckCast(boxed, type, explicitCast);
        if (CastAccepted(result)) {
            return result;
        }
        if (result == CastResult::AMBIGUOUS) {
            failure = result;
        }
    }
    if (boxed == source) {
        return IsSupertypeOf(target, source) ? CastResult::UNCHECKED : failure;
    }
    auto found = CastResult::INVALID;
    for (auto *type : target->ConstituentTypes()) {
        auto result = CheckCast(source, checker_->MaybeUnboxType(type), explicitCast);
        if (!CastAccepted(result)) {
            continue;
        }
        if (CastAccepted(found)) {
            return CastResult::AMBIGUOUS;
        }
        found = result;
    }
    return CastAccepted(found) ? found : failure;
}

TypeRelation::CastResult TypeRelation::CheckCast(Type *source, Type *target, bool explicitCast)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    if (source->IsFunctionType() || target->IsFunctionType()) {
        ES2PANDA_ASSERT(!source->IsMethodType());
        ES2PANDA_ASSERT(!target->IsMethodType());
    }
    if (IsIdenticalTo(source, target)) {
        return source->IsArrayType() || source->IsFunctionType() || source->IsTypeParameter() ||
                       source->IsNonNullishType() || source->IsReadonlyType() || source->IsAwaitedType() ||
                       source->IsReturnTypeUtilityType()
                   ? CastResult::CHECKED : CastResult::UNCHECKED;
    }
    if (source->IsTypeAliasType() || target->IsTypeAliasType()) {
        bool sourceAlias = source->IsTypeAliasType();
        auto *alias = (sourceAlias ? source : target)->AsTypeAliasType();
        if (!alias->CanExpandRelation(this)) {
            return CastResult::INVALID;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return CheckCast(sourceAlias ? alias->GetTargetType() : source,
                         sourceAlias ? target : alias->GetTargetType(), explicitCast);
    }
    if (source->IsWildcardType()) {
        PreventCaching();
        return CheckCast(source->AsWildcardType()->GetUnderlying()->GetConstraintType(), target, explicitCast);
    }
    if (target->IsAnyType() || (source->IsAnyType() && explicitCast)) {
        return CastResult::UNCHECKED;
    }
    if (source->IsUnionType()) {
        ES2PANDA_ASSERT(!target->IsPrimitiveType());
        if (explicitCast && source->AsUnionType()->HasSpecificType(
                                [&](auto *type) { return IsIdenticalTo(type, target); })) {
            return CastResult::UNCHECKED;
        }
        bool accepted = false;
        auto outcome = CastResult::CHECKED;
        auto failure = CastResult::INVALID;
        for (auto *type : source->AsUnionType()->ConstituentTypes()) {
            auto result = CheckCast(type, target, explicitCast);
            if (CastAccepted(result)) {
                if (explicitCast) {
                    return result;
                }
                accepted = true;
                if (result == CastResult::UNCHECKED) {
                    outcome = result;
                }
            } else if (!explicitCast) {
                return result;
            } else if (result == CastResult::AMBIGUOUS) {
                failure = result;
            }
        }
        return accepted ? outcome : failure;
    }
    if (target->IsUnionType()) {
        return CheckUnionCast(source, target->AsUnionType(), explicitCast);
    }
    bool sourceProjection = source->IsAwaitedType() || source->IsReturnTypeUtilityType() || source->IsReadonlyType();
    bool sourceParameter = source->IsTypeParameter() || source->IsNonNullishType();
    bool targetProjection = target->IsAwaitedType() || target->IsReturnTypeUtilityType() ||
                            target->IsTypeParameter() || target->IsNonNullishType() || target->IsReadonlyType();
    if (sourceProjection || sourceParameter || targetProjection) {
        if (((sourceProjection || sourceParameter || !target->IsReadonlyType()) && IsSupertypeOf(target, source)) ||
            (target->IsReadonlyType() && IsAssignableTo(source, target)) ||
            (source->IsNonNullishType() && IsIdenticalTo(source->AsNonNullishType()->GetUnderlying(), target))) {
            return CastResult::CHECKED;
        }
        if (!explicitCast || !(sourceProjection || targetProjection || (sourceParameter && target->IsReferenceType()))) {
            return CastResult::INVALID;
        }
        return (target->IsNonNullishType() && IsIdenticalTo(source, target->AsNonNullishType()->GetUnderlying())) ||
                       (source->IsReadonlyType() && target->IsObjectType() && target->HasTypeFlag(TypeFlag::READONLY))
                   ? CastResult::CHECKED : CastResult::UNCHECKED;
    }
    if (source->IsArrayType()) {
        if (IsSupertypeOf(source, target) ||
            (target->IsArrayType() && conversion::CanNarrowReference(this, source, target))) {
            return CastResult::CHECKED;
        }
        return explicitCast || (target->IsArrayType() && source->AsArrayType()->ElementType()->IsTypeParameter())
                   ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (source->IsTupleType()) {
        return CanCastTuple(this, source->AsTupleType(), target) ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (target->IsFunctionType()) {
        return IsSupertypeOf(target, source) || (explicitCast && IsSupertypeOf(source, target))
                   ? CastResult::CHECKED : CastResult::INVALID;
    }
    if (target->IsNeverType() || target->IsNullType() || target->IsUndefinedType()) {
        return IsSupertypeOf(source, target) ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (source->IsFunctionType()) {
        return target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()
                   ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (source->IsEnumType()) {
        return CastResult::INVALID;
    }
    if (source->IsPrimitiveType()) {
        return CanCastPrimitive(this, source, target) ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (source->IsObjectType()) {
        return CheckObjectCast(source->AsObjectType(), target, explicitCast);
    }
    return CastResult::INVALID;
}

bool TypeRelation::IsCastableTo(Type *source, Type *target)
{
    return CastAccepted(CheckCast(source, target, InCastingContext()));
}

static Type *GetNumericEnumBaseType(Checker *checker, EnumType *enumType)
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

AssignmentResult TypeRelation::CheckBoxedPrimitiveConversion(Type *target, Type *source)
{
    Checker *checker = this->GetChecker();

    if (target == nullptr || source == nullptr) {
        return AssignmentKind::REJECTED;
    }

    if (target->IsUnionType() && source->IsObjectType()) {
        Type *sourceUnboxedType = checker->MaybeUnboxType(source);
        if (sourceUnboxedType == nullptr || !sourceUnboxedType->IsPrimitiveType()) {
            return AssignmentKind::REJECTED;
        }
        if (!target->AsUnionType()->AnyOfConstituentTypes([checker](Type *const constituent) {
                auto *targetUnboxedType = checker->MaybeUnboxType(constituent);
                return targetUnboxedType != nullptr && targetUnboxedType->IsPrimitiveType();
            })) {
            return AssignmentKind::REJECTED;
        }
        return Assign(sourceUnboxedType, target);
    }

    if (!target->IsObjectType() || !source->IsObjectType()) {
        return AssignmentKind::REJECTED;
    }

    if (!target->AsObjectType()->IsBoxedPrimitive() && !source->AsObjectType()->IsBoxedPrimitive()) {
        return AssignmentKind::REJECTED;
    }

    Type *targetUnboxedType = checker->MaybeUnboxType(target);
    Type *sourceUnboxedType = checker->MaybeUnboxType(source);

    if (source->IsNumericEnumType()) {
        auto *enumBaseType = GetNumericEnumBaseType(checker, source->AsEnumType());
        if (enumBaseType == nullptr) {
            return AssignmentKind::REJECTED;
        }
        sourceUnboxedType = checker->MaybeUnboxType(enumBaseType);
    }

    if (targetUnboxedType == nullptr || sourceUnboxedType == nullptr) {
        return AssignmentKind::REJECTED;
    }
    if (!targetUnboxedType->IsPrimitiveType() || !sourceUnboxedType->IsPrimitiveType()) {
        return AssignmentKind::REJECTED;
    }

    return Assign(sourceUnboxedType, targetUnboxedType);
}

bool TypeRelation::CanCrossPrimitiveReferenceBoundary(Type *super, Type *sub)
{
    if (super->IsPrimitiveType() == sub->IsPrimitiveType()) {
        return true;
    }

    auto *const primitive = super->IsPrimitiveType() ? super : sub;
    auto *const reference = super->IsPrimitiveType() ? sub : super;

    return primitive->IsVoidType() && Type::PossiblyETSUndefinedInRelation(reference, this);
}

static bool MatchTypeArguments(TypeRelation *relation, ObjectType *super, ObjectType *sub)
{
    ES2PANDA_ASSERT(super->HasTypeFlag(TypeFlag::GENERIC));
    auto const &arguments = super->TypeArguments();
    auto const &sourceArguments = sub->TypeArguments();
    if (arguments.size() > sourceArguments.size()) {
        return false;
    }
    ES2PANDA_ASSERT(super->GetDeclNode() == sub->GetDeclNode());
    auto *parameters = super->GetTypeParams();
    ES2PANDA_ASSERT(parameters != nullptr || arguments.empty());
    if (parameters == nullptr) {
        return true;
    }
    ES2PANDA_ASSERT(parameters->Params().size() == arguments.size());
    for (size_t index = 0; index < arguments.size(); ++index) {
        auto *parameter = parameters->Params()[index];
        bool matches = parameter->HasAnyModifier(ir::ModifierFlags::OUT)
                           ? relation->IsSupertypeOf(arguments[index], sourceArguments[index])
                       : parameter->HasAnyModifier(ir::ModifierFlags::IN)
                           ? relation->IsSupertypeOf(sourceArguments[index], arguments[index])
                           : relation->IsIdenticalTo(arguments[index], sourceArguments[index]);
        if (!matches) {
            return false;
        }
    }
    return true;
}

bool TypeRelation::CheckObjectSubtype(Type *super, ObjectType *sub)
{
    if (super->IsObjectType()) {
        auto *object = super->AsObjectType();
        if (!sub->HasTypeFlag(TypeFlag::READONLY) || object->IsGlobalObjectType()) {
            if (object->IsPartial()) {
                if (sub->IsPartial() && IsSupertypeOf(object->GetBaseType(), sub->GetBaseType())) {
                    return true;
                }
            } else if (object->GetConstOriginalBaseType() == checker_->GlobalAnyType() ||
                       (sub->HasObjectFlag(ObjectFlags::CLASS | ObjectFlags::INTERFACE) &&
                        object->IdenticalUptoTypeArguments(this, sub) &&
                        (!object->HasTypeFlag(TypeFlag::GENERIC) || IgnoreTypeParameters() ||
                         MatchTypeArguments(this, object, sub)))) {
                return true;
            }
        }
        sub->EnsureTransitiveSupertypesInitialized();
        if (sub->TransitiveSupertypes().count(object->GetOriginalBaseType()) == 0) {
            return false;
        }
    }
    if (sub->SuperType() != nullptr && IsSupertypeOf(super, sub->SuperType())) {
        return true;
    }
    return std::any_of(sub->Interfaces().begin(), sub->Interfaces().end(),
                       [&](auto *interface) { return IsSupertypeOf(super, interface); });
}

bool TypeRelation::CheckSubtype(Type *super, Type *sub)
{
    if (sub->IsNeverType() || super->IsAnyType()) {
        return true;  // The primitive/reference boundary was checked by the caller.
    }
    if (super->IsTypeParameter() || sub->IsTypeParameter()) {
        PreventCaching();
        bool superUnknown = super->IsTypeParameter() && super->AsTypeParameter()->UnderInference();
        bool subUnknown = sub->IsTypeParameter() && sub->AsTypeParameter()->UnderInference();
        // Preserve provisional parameter acceptance until inference owns these unknowns.
        if (superUnknown != subUnknown) {
            return true;
        }
    }
    if (super->IsTypeAliasType() || sub->IsTypeAliasType()) {
        bool superAlias = super->IsTypeAliasType();
        auto *alias = (superAlias ? super : sub)->AsTypeAliasType();
        if (!alias->CanExpandRelation(this)) {
            return false;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return IsSupertypeOf(superAlias ? alias->GetTargetType() : super,
                             superAlias ? sub : alias->GetTargetType());
    }
    if (sub->IsUnionType()) {
        return sub->AsUnionType()->AllOfConstituentTypes([&](auto *type) { return IsSupertypeOf(super, type); });
    }
    if (super->IsUnionType() &&
        super->AsUnionType()->AnyOfConstituentTypes([&](auto *type) { return IsSupertypeOf(type, sub); })) {
        return true;
    }
    // Try union membership before expanding a parameter: T is below T|undefined.
    // If no member suffices, the whole union may still contain the parameter's bound.
    if (sub->IsTypeParameter()) {
        return IsSupertypeOf(super, sub->AsTypeParameter()->GetConstraintType());
    }
    if (sub->IsNonNullishType()) {
        return IsSupertypeOf(super, sub->AsNonNullishType()->GetUnderlying());
    }
    if (sub->IsReadonlyType()) {
        return IsSupertypeOf(super, sub->AsReadonlyType()->GetUnderlying());
    }
    if (super->IsUnionType()) {
        return false;
    }
    if (super->IsNonNullishType()) {
        auto *underlying = super->AsNonNullishType()->GetUnderlying();
        return !underlying->IsTypeParameter() && !Type::PossiblyETSNullishInRelation(sub, this) &&
               IsSupertypeOf(underlying, sub);
    }
    if (sub->IsAwaitedType()) {
        return super->IsAwaitedType() &&
               IsSupertypeOf(super->AsAwaitedType()->GetUnderlying(), sub->AsAwaitedType()->GetUnderlying());
    }
    if (sub->IsReturnTypeUtilityType()) {
        return super->IsReturnTypeUtilityType() &&
               IsSupertypeOf(super->AsReturnTypeUtilityType()->GetUnderlying(),
                              sub->AsReturnTypeUtilityType()->GetUnderlying());
    }
    if (super->IsVoidType()) {
        return sub->IsUndefinedType();
    }
    if (sub->IsArrayType()) {
        if (super->IsObjectType() && super->AsObjectType()->IsGlobalObjectType()) {
            return true;
        }
        if (!super->IsArrayType() || (sub->HasTypeFlag(TypeFlag::READONLY) && !super->HasTypeFlag(TypeFlag::READONLY))) {
            return false;
        }
        auto *source = sub->AsArrayType();
        auto *target = super->AsArrayType();
        return source->IsValueArray() == target->IsValueArray() &&
               (target->IsValueArray() ? IsIdenticalTo(target->ElementType(), source->ElementType())
                                       : IsSupertypeOf(target->ElementType(), source->ElementType()));
    }
    if (super->IsTupleType() || sub->IsTupleType()) {
        if (super->IsObjectType() && super->AsObjectType()->IsGlobalObjectType()) {
            return true;
        }
        if (sub->HasTypeFlag(TypeFlag::READONLY) && !super->HasTypeFlag(TypeFlag::READONLY)) {
            return false;
        }
        if (super->IsObjectType()) {
            return IsSupertypeOf(super, sub->AsTupleType()->GetWrapperType());
        }
        if (sub->IsObjectType()) {
            return IsSupertypeOf(super->AsTupleType()->GetWrapperType(), sub);
        }
        if (!super->IsTupleType() || !sub->IsTupleType()) {
            return false;
        }
        auto *target = super->AsTupleType();
        auto *source = sub->AsTupleType();
        if (target->GetTupleSize() > source->GetTupleSize()) {
            return false;
        }
        bool covariant = checker_->Analyzer().HasStatus(CheckerStatus::IN_BRIDGE_TEST);
        for (size_t index = 0; index < target->GetTupleSize(); ++index) {
            bool matches = covariant ? IsSupertypeOf(target->GetTypeAtIndex(index), source->GetTypeAtIndex(index))
                                     : IsIdenticalTo(target->GetTypeAtIndex(index), source->GetTypeAtIndex(index));
            if (!matches) {
                return false;
            }
        }
        return true;
    }
    if (super->IsStringType() && !super->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_STRING)) {
        return !super->IsConstantType() && IsSupertypeOf(checker_->GlobalBuiltinStringType(), sub);
    }
    if (sub->IsStringType() && !sub->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_STRING)) {
        return !super->IsConstantType() && IsSupertypeOf(super, checker_->GlobalBuiltinStringType());
    }
    if (super->IsFunctionType() || sub->IsFunctionType()) {
        ES2PANDA_ASSERT(!super->IsMethodType());
        ES2PANDA_ASSERT(!sub->IsMethodType());
        if (super->IsFunctionType()) {
            auto *source = sub->IsFunctionType() ? sub->AsFunctionType() : nullptr;
            if (sub->IsObjectType() && sub->AsObjectType()->HasObjectFlag(ObjectFlags::FUNCTIONAL)) {
                source = MethodToArrow(checker_, sub->AsObjectType()->GetFunctionalInterfaceInvokeType(checker_));
            }
            if (source != nullptr && ArrowSignatureIsSupertypeOf(this, super->AsFunctionType()->ArrowSignature(),
                                                            source->ArrowSignature())) {
                return true;
            }
        }
        if (sub->IsFunctionType()) {
            return IsSupertypeOf(super, checker_->GlobalBuiltinFunctionType()) ||
                   (!super->IsFunctionType() &&
                    IsSupertypeOf(super, ArrowToFunctionalInterface(checker_, sub->AsFunctionType())));
        }
    }
    return sub->IsObjectType() && CheckObjectSubtype(super, sub->AsObjectType());
}

bool TypeRelation::IsSupertypeOf(Type *super, Type *sub)
{
    checker_->Types().CheckType(super);
    checker_->Types().CheckType(sub);
    CacheScope cacheScope(this);
    if (super == nullptr || sub == nullptr) {
        return false;
    }
    if (LIKELY(super == sub)) {
        return true;
    }
    if (!CanCrossPrimitiveReferenceBoundary(super, sub)) {
        return false;
    }
    auto const key = CacheKey(super, sub, flags_);
    if (auto *cached = checker_->SupertypeResults().Find(key); cached != nullptr) {
        return *cached;
    }
    bool related = IsIdenticalTo(super, sub) || CheckSubtype(super, sub);
    cacheScope.Publish(checker_->SupertypeResults(), key, related);
    return related;
}

bool TypeRelation::IsReadonlyTypeOf(Type *source, Type *target)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    if (!source->HasTypeFlag(TypeFlag::READONLY)) {
        return false;
    }

    if (IsIdenticalTo(source, target)) {
        return true;
    }

    return IsSupertypeOf(source, target);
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
