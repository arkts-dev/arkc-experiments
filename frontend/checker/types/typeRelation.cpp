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
#include "checker/typeErasure.h"

#include "checker/checker.h"
#include "checker/typeCreation.h"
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

    void Publish(Cache &cache, TypePair const &key, bool result) const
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

bool TypeRelation::IsIdenticalRelationInProgress(TypePair key) const
{
    return std::find(identicalRelationStack_.begin(), identicalRelationStack_.end(), key) !=
           identicalRelationStack_.end();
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

    TypePair const key {source, target};
    TypePair const reversePair {target, source};
    // Completed recursive types may close a coinductive proof cycle. Re-entry
    // while constructing an alias is incomplete evidence, including when union
    // normalization asks about an obligation from the enclosing expansion.
    if (IsIdenticalRelationInProgress(key) || IsIdenticalRelationInProgress(reversePair)) {
        PreventCaching();
        return !IsUnresolvedRecursiveAlias(source) && !IsUnresolvedRecursiveAlias(target);
    }
    if (auto cached = identicalResults_.find(key); cached != identicalResults_.end()) {
        return cached->second;
    }

    identicalRelationStack_.push_back(key);
    bool identical = target->Identical(this, source);
    if (!identical && source->IsTypeAliasType() && source->AsTypeAliasType()->IsRecursive()) {
        identical = source->Identical(this, target);
    }
    if (identical || (!IsUnresolvedRecursiveAlias(source) && !IsUnresolvedRecursiveAlias(target))) {
        cacheScope.Publish(identicalResults_, key, identical);
    }
    identicalRelationStack_.pop_back();
    return identical;
}

static bool CanWidenPrimitive(const Type *source, const Type *target)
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

enum class EnumAssignment { REJECT, REFERENCE, VALUE };

static EnumAssignment CheckEnumAssignment(TypeRelation *relation, EnumType *source, Type *target)
{
    auto *checker = relation->GetChecker();
    if (target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()) {
        return EnumAssignment::REFERENCE;
    }
    if (source->IsStringEnumType()) {
        return target->IsStringType() ? EnumAssignment::VALUE : EnumAssignment::REJECT;
    }
    if (relation->IsIdenticalTo(target, checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType())) {
        return EnumAssignment::REFERENCE;
    }
    if (!target->HasTypeFlag(TypeFlag::NUMERIC) && !target->IsBuiltinNumeric()) {
        return EnumAssignment::REJECT;
    }
    auto *element = source->EnumAnnotedType() != nullptr ? source->EnumAnnotedType() : source->Underlying();
    return relation->IsAssignableTo(element, target) ? EnumAssignment::VALUE : EnumAssignment::REJECT;
}

static AssignmentResult Assignment(bool accepted)
{
    return accepted ? AssignmentKind::ACCEPTED : AssignmentKind::REJECTED;
}

static AssignmentResult AssignUnion(TypeRelation *relation, Type *source, UnionType *target)
{
    // Prefer preserving a reference representation over converting its value.
    if (relation->IsSupertypeOf(target, relation->GetChecker()->MaybeBoxType(source))) {
        return AssignmentKind::ACCEPTED;
    }
    AssignmentResult result {AssignmentKind::REJECTED};
    for (auto *member : target->ConstituentTypes()) {
        auto candidate = relation->Assign(source, member);
        if (candidate.kind == AssignmentKind::AMBIGUOUS ||
            (candidate.kind == AssignmentKind::ACCEPTED && result.kind == AssignmentKind::ACCEPTED)) {
            return AssignmentKind::AMBIGUOUS;
        }
        if (candidate.kind == AssignmentKind::ACCEPTED) {
            result = std::move(candidate);
        }
    }
    return result;
}

AssignmentResult TypeRelation::CheckImplicitConversion(Type *source, Type *target)
{
    // Recovery acceptance must not be mistaken for a subtype proof.
    if (source->IsTypeError() || target->IsTypeError()) {
        return AssignmentKind::ACCEPTED;
    }
    if (source->IsTypeAliasType() || target->IsTypeAliasType()) {
        bool sourceAlias = source->IsTypeAliasType();
        auto *alias = (sourceAlias ? source : target)->AsTypeAliasType();
        if (!alias->CanExpandRelation(this)) {
            return AssignmentKind::REJECTED;
        }
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return Assign(sourceAlias ? alias->GetTargetType() : source,
                      sourceAlias ? target : alias->GetTargetType());
    }
    if (source->IsUnionType()) {
        AssignmentResult result {AssignmentKind::ACCEPTED};
        for (auto *member : source->AsUnionType()->ConstituentTypes()) {
            if (IsSupertypeOf(target, member)) continue;
            auto conversion = Assign(member, target);
            if (conversion.kind != AssignmentKind::ACCEPTED) return conversion;
            // Enum extraction has an explicit branch conversion plan. Numeric
            // wrapper conversions need runtime dispatch, which is not provided
            // by a reference-union assignment.
            if (conversion.enumValues.empty()) return AssignmentKind::REJECTED;
            result.enumValues.insert(result.enumValues.end(), conversion.enumValues.begin(), conversion.enumValues.end());
        }
        return result;
    }
    if (target->IsUnionType()) {
        return AssignUnion(this, source, target->AsUnionType());
    }
    if (source->IsEnumType()) {
        auto conversion = CheckEnumAssignment(this, source->AsEnumType(), target);
        auto result = Assignment(conversion != EnumAssignment::REJECT);
        if (conversion == EnumAssignment::VALUE) result.enumValues.push_back(source);
        return result;
    }
    auto *unboxedSource = checker_->MaybeUnboxInRelation(source);
    auto *unboxedTarget = checker_->MaybeUnboxInRelation(target);
    if (unboxedSource != nullptr && unboxedTarget != nullptr &&
        unboxedSource->IsPrimitiveType() && unboxedTarget->IsPrimitiveType()) {
        return Assignment(IsIdenticalTo(unboxedSource, unboxedTarget) ||
                          CanWidenPrimitive(unboxedSource, unboxedTarget));
    }
    if (source->IsPrimitiveType() && !source->IsVoidType()) {
        return Assignment(IsSupertypeOf(target, checker_->MaybeBoxType(source)));
    }
    return AssignmentKind::REJECTED;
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
    TypePair const key {source, target};
    // Boolean cache entries do not carry conversion plans.
    bool const cacheable = !source->IsEnumType();
    if (cacheable) {
        if (auto cached = assignableResults_.find(key); cached != assignableResults_.end()) {
            return Assignment(cached->second);
        }
    }

    if (IsSupertypeOf(target, source)) {
        if (cacheable) {
            cacheScope.Publish(assignableResults_, key, true);
        }
        return AssignmentKind::ACCEPTED;
    }
    auto result = CheckImplicitConversion(source, target);
    if (result.kind == AssignmentKind::AMBIGUOUS || !result.enumValues.empty()) {
        // Boolean cache entries cannot preserve diagnostic or conversion outcomes.
        PreventCaching();
    } else if (cacheable) {
        cacheScope.Publish(assignableResults_, key, result.kind == AssignmentKind::ACCEPTED);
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
    if (Checker::TypeKind(source) == Checker::TypeKind(target) || CanWidenPrimitive(source, target)) {
        return true;
    }
    return (source->IsByteType() && target->IsCharType()) ||
           (source->IsCharType() && target->HasTypeFlag(TypeFlag::SHORT | TypeFlag::INT | TypeFlag::LONG |
                                                       TypeFlag::FLOAT | TypeFlag::DOUBLE));
}

bool TypeRelation::CanCompareReferences(Type *first, Type *second)
{
    if (!first->IsReferenceType() || !second->IsReferenceType()) return false;
    if (first->IsUnionType()) {
        return first->AsUnionType()->AnyOfConstituentTypes([&](auto *member) {
            return CanCompareReferences(member, second);
        });
    }
    if (second->IsUnionType()) return CanCompareReferences(second, first);
    if (first->DefinitelyNullish() || second->DefinitelyNullish()) return true;
    if (IsSupertypeOf(first, second) || IsSupertypeOf(second, first) ||
        IsRuntimeSupertypeOf(first, second) || IsRuntimeSupertypeOf(second, first)) return true;
    auto firstRuntime = GetRuntimeType(checker_, first);
    auto secondRuntime = GetRuntimeType(checker_, second);
    auto openInterface = [](RuntimeType const &interface, RuntimeType const &other) {
        return interface.kind == RuntimeType::Kind::NOMINAL && interface.nominal->IsInterface() &&
               (other.kind != RuntimeType::Kind::NOMINAL ||
                !other.nominal->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL));
    };
    return openInterface(firstRuntime, secondRuntime) || openInterface(secondRuntime, firstRuntime);
}

TypeRelation::CastResult TypeRelation::Cast(Type *source, Type *target)
{
    checker_->Types().CheckType(source);
    checker_->Types().CheckType(target);
    if (IsSupertypeOf(target, source)) return CastResult::TRIVIAL;
    if (source->IsTypeAliasType() || target->IsTypeAliasType()) {
        bool sourceAlias = source->IsTypeAliasType();
        auto *alias = (sourceAlias ? source : target)->AsTypeAliasType();
        if (!alias->CanExpandRelation(this)) return CastResult::INVALID;
        TypeExpansionContext::Scope expansion {*checker_->ExpansionContext(), alias->GetBaseType()};
        return Cast(sourceAlias ? alias->GetTargetType() : source, sourceAlias ? target : alias->GetTargetType());
    }
    if (source->IsUnionType()) {
        CastResult failure = CastResult::INVALID;
        for (auto *member : source->AsUnionType()->ConstituentTypes()) {
            auto candidate = Cast(member, target);
            if (CastAccepted(candidate)) return CastResult::CHECKED;
            if (candidate == CastResult::AMBIGUOUS) failure = candidate;
        }
        return failure;
    }
    if (target->IsUnionType()) {
        // Reference-compatible membership needs no value conversion. Numeric
        // boxing alternatives, however, must have a unique target.
        auto *boxed = checker_->MaybeBoxType(source);
        for (auto *member : target->AsUnionType()->ConstituentTypes()) {
            if (IsIdenticalTo(boxed, member)) return CastResult::UNCHECKED;
        }
        CastResult result = CastResult::INVALID;
        for (auto *member : target->AsUnionType()->ConstituentTypes()) {
            auto candidate = Cast(source, member);
            if (!CastAccepted(candidate)) continue;
            if (CastAccepted(result) && source->IsPrimitiveType()) return CastResult::AMBIGUOUS;
            result = candidate;
        }
        return result;
    }
    // Reference equality permits comparisons with absent values. That does not
    // make an unrelated non-nullish value inhabitable as null or undefined.
    if (target->DefinitelyNullish() && !IsSupertypeOf(source, target)) return CastResult::INVALID;
    if (source->IsPrimitiveType()) {
        return CanCastPrimitive(this, source, target) ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (target->IsPrimitiveType()) {
        return source->IsUnboxableObject() && CanCastUnboxedPrimitive(checker_->MaybeUnboxType(source), target)
                   ? CastResult::UNCHECKED : CastResult::INVALID;
    }
    if (!CanCompareReferences(source, target)) return CastResult::INVALID;
    return IsRuntimeSupertypeOf(target, source) ? CastResult::UNCHECKED : CastResult::CHECKED;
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
        if (!sub->HasTypeFlag(TypeFlag::READONLY) || object->HasTypeFlag(TypeFlag::READONLY) ||
            object->IsGlobalObjectType()) {
            if (object->GetConstOriginalBaseType() == checker_->GlobalAnyType() ||
                (sub->HasObjectFlag(ObjectFlags::CLASS | ObjectFlags::INTERFACE) &&
                 object->IdenticalUptoTypeArguments(sub) &&
                 (!object->HasTypeFlag(TypeFlag::GENERIC) || MatchTypeArguments(this, object, sub)))) {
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
    if (sub->IsReadonlyType()) {
        return super->IsReadonlyType()
                   ? IsSupertypeOf(super->AsReadonlyType()->GetUnderlying(), sub->AsReadonlyType()->GetUnderlying())
                   : super->IsObjectType() && super->AsObjectType()->IsGlobalObjectType();
    }
    if (super->IsReadonlyType()) {
        return IsSupertypeOf(super->AsReadonlyType()->GetUnderlying(), sub);
    }
    // Try union membership before expanding a parameter: T is below T|undefined.
    // If no member suffices, the whole union may still contain the parameter's bound.
    if (sub->IsTypeParameter()) {
        return IsSupertypeOf(super, sub->AsTypeParameter()->GetConstraintType());
    }
    if (sub->IsWildcardType()) {
        // Reading a captured argument exposes its upper bound. The reverse
        // direction remains invalid: an arbitrary bound value cannot be written
        // into an unknown type argument.
        return IsSupertypeOf(super, sub->AsWildcardType()->GetUnderlying());
    }
    if (sub->IsNonNullishType()) {
        return IsSupertypeOf(super, sub->AsNonNullishType()->GetUnderlying());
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
        for (size_t index = 0; index < target->GetTupleSize(); ++index) {
            bool matches = IsIdenticalTo(target->GetTypeAtIndex(index), source->GetTypeAtIndex(index));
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
    if (super->IsExtensionFuncHelperType()) {
        auto *helper = super->AsExtensionFuncHelperType();
        return sub->IsFunctionType() &&
               (IsSupertypeOf(helper->ClassMethodType(), sub) || IsSupertypeOf(helper->ExtensionMethodType(), sub));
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
    if (sub->IsNeverType()) {
        return true;
    }
    if (!CanCrossPrimitiveReferenceBoundary(super, sub)) {
        return false;
    }
    TypePair const key {super, sub};
    if (auto cached = supertypeResults_.find(key); cached != supertypeResults_.end()) {
        return cached->second;
    }
    bool related = IsIdenticalTo(super, sub) || CheckSubtype(super, sub);
    cacheScope.Publish(supertypeResults_, key, related);
    return related;
}

bool TypeRelation::IsRuntimeIdenticalTo(Type const *first, Type const *second)
{
    return GetRuntimeType(checker_, const_cast<Type *>(first)) == GetRuntimeType(checker_, const_cast<Type *>(second));
}

bool TypeRelation::IsRuntimeSupertypeOf(Type const *super, Type const *sub)
{
    auto relate = [&](auto &&self, RuntimeType const &target, RuntimeType const &source) -> bool {
        using Kind = RuntimeType::Kind;
        if (target.kind == Kind::INVALID || source.kind == Kind::INVALID) return false;
        if (target == source) return true;
        if (target.kind == Kind::PRIMITIVE || source.kind == Kind::PRIMITIVE) return false;
        if (target.kind == Kind::ANY) return true;
        if (source.kind == Kind::ANY) return false;
        if (target.kind == Kind::NEVER) return false;
        if (source.kind == Kind::NEVER) return true;
        if (target.kind == Kind::ARRAY) {
            if (source.kind != Kind::ARRAY) return false;
            auto component = [](RuntimeType type) {
                return type.rank == 1 ? type.members[0] : RuntimeType {type.kind, type.primitive, type.nominal,
                                                                      type.rank - 1, std::move(type.members)};
            };
            return self(self, component(target), component(source));
        }
        if (source.kind == Kind::UNION) {
            return std::all_of(source.members.begin(), source.members.end(), [&](auto const &member) {
                return self(self, target, member);
            });
        }
        if (target.kind == Kind::UNION) {
            return std::any_of(target.members.begin(), target.members.end(), [&](auto const &member) {
                return self(self, member, source);
            });
        }
        if (source.kind != Kind::NOMINAL) return false;
        auto *object = source.nominal;
        auto extends = [&](ObjectType const *base) { return self(self, target, GetRuntimeType(checker_, base)); };
        return (object->SuperType() != nullptr && extends(object->SuperType())) ||
               std::any_of(object->Interfaces().begin(), object->Interfaces().end(), extends);
    };
    return relate(relate, GetRuntimeType(checker_, const_cast<Type *>(super)),
                          GetRuntimeType(checker_, const_cast<Type *>(sub)));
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

}  // namespace ark::es2panda::checker
