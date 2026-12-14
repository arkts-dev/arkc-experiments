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
#include "checker/queryCacheScope.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"

#include <algorithm>
#include <set>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {

bool HasOrdinaryClassInstances(Checker *checker, Type const *type)
{
    auto const *root = checker->GlobalObjectType();
    if (!type->IsObjectType()) {
        return false;
    }
    // ets.istrue reads a payload for value classes. A completed chain of
    // ordinary source classes instead guarantees reference truthiness.
    std::unordered_set<ObjectType const *> visited;
    auto const *object = type->AsObjectType()->GetConstOriginalBaseType();
    if (object == root) {
        return false;
    }
    while (object != nullptr && object != root) {
        if (!object->IsHeaderComplete() || !visited.insert(object).second) {
            QueryCacheScope::MarkIncomplete();
            return false;
        }
        auto const *declaration = object->GetDeclNode();
        if (!object->HasObjectFlag(ObjectFlags::CLASS) ||
            object->HasObjectFlag(ObjectFlags::VALUE_TYPED | ObjectFlags::ENUM_OBJECT | ObjectFlags::INTERFACE |
                                  ObjectFlags::FUNCTIONAL | ObjectFlags::FUNCTIONAL_REFERENCE) ||
            declaration == nullptr || !declaration->IsClassDefinition() ||
            declaration->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            return false;
        }
        auto const *super = object->SuperType();
        object = super == nullptr ? nullptr : super->GetConstOriginalBaseType();
    }
    return object == root;
}

// A value drawn from a union can come from any constituent. A value in an
// intersection must satisfy every constituent. A bound constrains possible
// values of a parameter but does not replace the parameter at a narrowed use.
// An excluded input can be skipped before applying the operation. Subtracting
// its *result* would be unsound: typeof null and typeof [] both give "object".
template <typename Map>
static Type *MapValueType(Checker *checker, Type *source, Map map)
{
    struct Path {
        Type const *type;
        Path const *parent;
    };
    auto visit = [&](auto &&self, Type *type, Type *excluded, Path const *parent) -> Type * {
        if (type == nullptr) {
            QueryCacheScope::MarkIncomplete();
            return map(checker->GlobalAnyType());
        }
        if (type->IsNeverType() || (excluded != nullptr && checker->Relation()->IsSubtypeOf(type, excluded))) {
            return checker->GlobalNeverType();
        }
        for (auto *step = parent; step != nullptr; step = step->parent) {
            if (step->type == type) {
                QueryCacheScope::MarkIncomplete();
                return map(checker->GlobalAnyType());
            }
        }
        Path path {type, parent};
        if (type->IsUnionType() || type->IsIntersectionType()) {
            bool const unionType = type->IsUnionType();
            auto const &parts = unionType ? type->AsUnionType()->ConstituentTypes()
                                          : type->AsIntersectionType()->ConstituentTypes();
            std::vector<Type *> values;
            values.reserve(parts.size());
            for (auto *part : parts) {
                values.push_back(self(self, part, excluded, &path));
            }
            return unionType ? CreateUnionType(checker, std::move(values))
                             : CreateIntersectionType(checker, std::move(values));
        }
        if (type->IsDifferenceType()) {
            auto *diff = type->AsDifferenceType();
            auto *omit = diff->Subtrahend();
            return self(self, diff->Minuend(), excluded == nullptr ? omit : CreateUnionType(checker, {excluded, omit}),
                        &path);
        }
        if (type->IsTypeParameter()) {
            return self(self, type->AsTypeParameter()->GetConstraintType(), excluded, &path);
        }
        if (type->IsWildcardType()) {
            return self(self, type->AsWildcardType()->GetUnderlying(), excluded, &path);
        }
        if (type->IsTypeAliasType()) {
            return self(self, type->AsTypeAliasType()->GetTargetType(), excluded, &path);
        }
        return map(type);
    };
    return checker->GetNormalizedType(visit(visit, source, nullptr, nullptr));
}

bool HasFiniteSwitchDomain(Checker *checker, Type *type)
{
    auto *open = MapValueType(checker, type, [&](Type *part) {
        bool finite = part->IsStringLiteralType() || part->IsEnumType() || part->IsNullType() ||
                      part->IsUndefinedType() || checker->MaybeUnboxType(part)->IsBooleanType();
        return finite ? checker->GlobalNeverType() : checker->GlobalAnyType();
    });
    return open->IsNeverType();
}

template <typename Filter>
static Type *NarrowValues(Checker *checker, Type *source, Filter filter)
{
    auto *cover = MapValueType(checker, source, filter);
    if (cover == source || cover->IsAnyType() || checker->Relation()->IsSubtypeOf(source, cover)) {
        return source;
    }
    if (cover->IsNeverType() || checker->Relation()->IsSubtypeOf(cover, source)) {
        return cover;
    }
    return checker->GetNormalizedType(CreateIntersectionType(checker, {source, cover}));
}

// LEGACY readonly qualification policy. Readonly access is encoded in source
// types, so a runtime check on Readonly<Base> still needs to preserve readonly
// access even when the tested class is Derived.
static bool HasReadonlyAccess(Type const *type, std::set<Type const *> &visited)
{
    if (type == nullptr) {
        return true;
    }
    if (type->HasTypeFlag(TypeFlag::READONLY) || type->IsReadonlyType()) {
        return true;
    }
    if (!visited.insert(type).second) {
        return false;
    }
    if (type->IsTypeAliasType()) {
        return HasReadonlyAccess(type->AsTypeAliasType()->GetTargetType(), visited);
    }
    if (type->IsTypeParameter()) {
        return HasReadonlyAccess(type->AsTypeParameter()->GetConstraintType(), visited);
    }
    if (type->IsWildcardType()) {
        return HasReadonlyAccess(type->AsWildcardType()->GetUnderlying(), visited);
    }
    if (type->IsDifferenceType()) {
        return HasReadonlyAccess(type->AsDifferenceType()->Minuend(), visited);
    }
    if (type->IsAwaitedType()) {
        bool readonly = false;
        VisitAwaitedConstituents(type->Domain(), type,
                                 [&](auto *member) { readonly = readonly || HasReadonlyAccess(member, visited); });
        return readonly;
    }
    if (!type->IsUnionType() && !type->IsIntersectionType()) {
        return false;
    }
    auto const &members =
        type->IsUnionType() ? type->AsUnionType()->ConstituentTypes() : type->AsIntersectionType()->ConstituentTypes();
    return std::any_of(members.begin(), members.end(),
                       [&](auto *member) { return HasReadonlyAccess(member, visited); });
}

Type *NarrowToTypeBound(Checker *checker, Type *source, Type *bound)
{
    if (bound->IsDifferenceType() && bound->AsDifferenceType()->Minuend() == source) {
        return bound;
    }
    auto *relation = checker->Relation();
    if (relation->IsSubtypeOf(source, bound) || !source->IsReferenceType() || !bound->IsReferenceType()) {
        return source;
    }
    std::set<Type const *> visited;
    if (HasReadonlyAccess(source, visited)) {
        auto *domain = checker->GetNormalizedType(source);
        if (domain->IsUnionType()) {
            std::vector<Type *> selected;
            for (auto *part : domain->AsUnionType()->ConstituentTypes()) {
                selected.push_back(NarrowToTypeBound(checker, part, bound));
            }
            return checker->GetNormalizedType(CreateUnionType(checker, std::move(selected)));
        }
        // A test constrains value membership. It cannot grant permissions
        // that this source value lost when it acquired its readonly view.
        bound = checker->GetReadonlyType(bound);
    }
    if (relation->IsSubtypeOf(bound, source)) {
        return bound;
    }
    return checker->GetNormalizedType(CreateIntersectionType(checker, {source, bound}));
}

static Type *NarrowByRuntimeCheck(Checker *checker, Type *source, Type *accepted)
{
    std::set<Type const *> visited;
    source = checker->GetNormalizedType(source);
    std::vector<Type *> alternatives {source};
    if (source->IsUnionType()) {
        auto const &parts = source->AsUnionType()->ConstituentTypes();
        alternatives.assign(parts.begin(), parts.end());
    }
    auto *relation = checker->Relation();
    auto *never = checker->GlobalNeverType();
    std::vector<Type *> matched;
    auto check = GetInstanceofCheck(checker, accepted);
    for (auto *alternative : alternatives) {
        // If every value already passes, the check supplies no new information.
        // In particular a VM class test cannot grant wider field write access.
        if (relation->IsCoveredByInstanceof(alternative, check)) {
            matched.push_back(alternative);
        } else if (!relation->IsIntersectionSubtypeOf(alternative, accepted, never)) {
            visited.clear();
            auto *tested = HasReadonlyAccess(alternative, visited) ? checker->GetReadonlyType(accepted) : accepted;
            matched.push_back(checker->GetNormalizedType(CreateIntersectionType(checker, {alternative, tested})));
        }
    }
    return checker->GetNormalizedType(CreateUnionType(checker, std::move(matched)));
}

Type *NarrowByCast(Checker *checker, Type *source, Type *target, Type *checkedTarget)
{
    // Narrow the original value only when the cast tests that value's
    // reference type. A representation conversion supplies a different value.
    if (!source->IsReferenceType() || !target->IsReferenceType()) {
        return nullptr;
    }
    auto *relation = checker->Relation();
    if (checkedTarget == nullptr) {
        if (relation->IsSubtypeOf(source, target) ||
            relation->GetCastResult(source, target) == TypeRelation::CastResult::REJECTED) {
            return nullptr;
        }
        checkedTarget = EffectiveTypeQuery(checker).GetCastUpperBound(source, target);
    }
    if (ContainsTypeError(checkedTarget) || relation->IsSubtypeOf(source, checkedTarget)) {
        return nullptr;
    }
    return NarrowByRuntimeCheck(checker, source, checkedTarget);
}

Type *NarrowByInstanceof(Checker *checker, Type *source, Type *target, bool diagnostic)
{
    auto *accepted = EffectiveTypeQuery(checker).GetInstanceofUpperBound(target);
    if (ContainsTypeError(accepted)) {
        return nullptr;
    }
    auto *yes = NarrowByRuntimeCheck(checker, source, accepted);
    // Counterfactual member checking on an absent edge uses the tested access
    // view. Executable flow retains the actual empty intersection instead.
    if (diagnostic && yes->IsNeverType()) {
        std::set<Type const *> visited;
        yes = HasReadonlyAccess(source, visited) ? checker->GetReadonlyType(target) : target;
    }
    return yes;
}

Type *ExcludeInstanceof(Checker *checker, Type *source, Type *target)
{
    return checker->Relation()->IsCoveredByInstanceof(target, GetInstanceofCheck(checker, target))
               ? CreateDifferenceType(checker, source, target) : nullptr;
}

static checker::Type *TypeofPrimitive(TypeFlag unboxedFlag, Checker *checker)
{
    switch (unboxedFlag) {
        case TypeFlag::BOOLEAN:
            return checker->CreateStringLiteralType("boolean");
        case TypeFlag::BYTE:
            return checker->CreateStringLiteralType("byte");
        case TypeFlag::CHAR:
            return checker->CreateStringLiteralType("char");
        case TypeFlag::SHORT:
            return checker->CreateStringLiteralType("short");
        case TypeFlag::INT:
            return checker->CreateStringLiteralType("int");
        case TypeFlag::LONG:
            return checker->CreateStringLiteralType("long");
        case TypeFlag::FLOAT:
            return checker->CreateStringLiteralType("float");
        case TypeFlag::DOUBLE:
            return checker->CreateStringLiteralType("number");
        case TypeFlag::VOID:
            return checker->CreateStringLiteralType("undefined");
        default:
            ES2PANDA_UNREACHABLE();
    }
}

static checker::Type *TypeofAlternative(checker::Type *argType, Checker *checker)
{
    if (auto unboxed = checker->MaybeUnboxType(argType); unboxed->IsPrimitiveType()) {
        return TypeofPrimitive(checker->TypeKind(unboxed), checker);
    }
    if (argType->IsUndefinedType()) {
        return checker->CreateStringLiteralType("undefined");
    }
    if (argType->IsArrayType() || argType->IsNullType()) {
        return checker->CreateStringLiteralType("object");
    }
    if (argType->IsStringType()) {
        return checker->CreateStringLiteralType("string");
    }
    if (argType->IsBigIntType()) {
        return checker->CreateStringLiteralType("bigint");
    }
    if (argType->IsArrowType()) {
        return checker->CreateStringLiteralType("function");
    }
    if (argType->IsNumericEnumType()) {
        auto unboxedType = checker->MaybeUnboxType(argType->AsEnumType()->Underlying());
        return TypeofPrimitive(checker->TypeKind(unboxedType), checker);
    }
    if (argType->IsStringEnumType()) {
        return checker->CreateStringLiteralType("string");
    }
    auto *function = checker->GlobalBuiltinFunctionType();
    auto *relation = checker->Relation();
    if (argType->IsObjectType() && relation->IsSubtypeOf(argType, function)) {
        return checker->CreateStringLiteralType("function");
    }
    if (argType->IsResizableArrayType() || argType->IsTupleType() || HasOrdinaryClassInstances(checker, argType)) {
        auto *objectTag = checker->CreateStringLiteralType("object");
        // The VM inherits the function flag through both the superclass and
        // implemented interfaces. A subclass of an open class can add Function.
        if (relation->IsIntersectionSubtypeOf(argType, function, checker->GlobalNeverType())) {
            return objectTag;
        }
        return CreateUnionType(checker, {objectTag, checker->CreateStringLiteralType("function")});
    }
    return checker->GlobalBuiltinStringType();
}

Type *GetTypeofResult(Checker *checker, Type *source)
{
    return MapValueType(checker, source, [&](Type *part) { return TypeofAlternative(part, checker); });
}

Type *NarrowByTypeof(Checker *checker, Type *source, Type *tag, bool matched)
{
    auto *relation = checker->Relation();
    return NarrowValues(checker, source, [&](Type *part) {
        auto *result = TypeofAlternative(part, checker);
        bool impossible = matched ? relation->IsIntersectionSubtypeOf(result, tag, checker->GlobalNeverType())
                                  : tag->IsStringLiteralType() && relation->IsSubtypeOf(result, tag);
        return impossible ? checker->GlobalNeverType() : part;
    });
}

enum class EqualityKind { UNKNOWN, IDENTITY, STRING, NUMBER, BOOLEAN, BIGINT };

static EqualityKind GetEqualityKind(Checker *checker, Type *type)
{
    if (type->IsStringType() || type->IsStringEnumType()) {
        return EqualityKind::STRING;
    }
    if (type->IsBigIntType()) {
        return EqualityKind::BIGINT;
    }
    auto *unboxed = checker->MaybeUnboxType(type);
    if (unboxed->IsBooleanType()) {
        return EqualityKind::BOOLEAN;
    }
    if (unboxed->HasTypeFlag(TypeFlag::NUMERIC | TypeFlag::CHAR) || type->IsNumericEnumType()) {
        return EqualityKind::NUMBER;
    }
    if (type->IsArrayType() || type->IsTupleType() || HasOrdinaryClassInstances(checker, type)) {
        return EqualityKind::IDENTITY;
    }
    return EqualityKind::UNKNOWN;
}

static Type *EqualAlternative(Checker *checker, Type *value, Type *marker, Type *tested, bool strict)
{
    auto *relation = checker->Relation();
    if (marker->IsNullType() || marker->IsUndefinedType() || marker->IsVoidType()) {
        return CreateIntersectionType(checker, {value, strict ? marker : checker->GlobalUnionUndefinedNull()});
    }
    if (value->IsNullType() || value->IsUndefinedType()) {
        auto *required = strict ? value : checker->GlobalUnionUndefinedNull();
        return relation->IsIntersectionSubtypeOf(marker, required, checker->GlobalNeverType())
                   ? checker->GlobalNeverType() : value;
    }
    auto first = GetEqualityKind(checker, value);
    auto second = GetEqualityKind(checker, marker);
    if (first == EqualityKind::IDENTITY || second == EqualityKind::IDENTITY) {
        // Equality with an ordinary instance requires the same reference.
        // Its counterpart retains all its source memberships, including a
        // parameter or interface conjunct from which this alternative came.
        return CreateIntersectionType(checker, {value, tested});
    }
    if (first != EqualityKind::UNKNOWN && second != EqualityKind::UNKNOWN && first != second) {
        return checker->GlobalNeverType();
    }
    if (value->IsStringType() && marker->IsStringType()) {
        return CreateIntersectionType(checker, {value, marker});
    }
    // Numeric equality may compare different widths. Enums compare by
    // payload with other values of their family. Neither changes the type
    // of the operand read after the comparison.
    return value;
}

Type *NarrowByEquality(Checker *checker, Type *source, Type *tested, bool strict)
{
    auto *relation = checker->Relation();
    tested = checker->GetNormalizedType(checker->MaybeBoxType(tested));
    if (relation->IsSubtypeOf(source, tested)) {
        return source;
    }
    if (relation->IsNullishOnly(tested)) {
        return CreateIntersectionType(checker, {source, strict ? tested : checker->GlobalUnionUndefinedNull()});
    }
    return NarrowValues(checker, source, [&](Type *part) {
        return MapValueType(checker, tested,
                            [&](Type *marker) { return EqualAlternative(checker, part, marker, tested, strict); });
    });
}

Type *NarrowByInequality(Checker *checker, Type *source, Type *tested, bool strict)
{
    tested = checker->GetNormalizedType(checker->MaybeBoxType(tested));
    if (tested->IsStringLiteralType()) {
        return CreateDifferenceType(checker, source, tested);
    }
    auto *relation = checker->Relation();
    if (relation->IsNullishOnly(tested) && (!strict || relation->IsSubtypeOf(tested, checker->GlobalNullType()) ||
                                            relation->IsSubtypeOf(tested, checker->GlobalUndefinedType()))) {
        return CreateDifferenceType(checker, source, strict ? tested : checker->GlobalUnionUndefinedNull());
    }
    return source;
}

Type *NarrowBySelfInequality(Checker *checker, Type *source)
{
    // Both reads denote the same value. A boxed Float or Double can still
    // compare unequal to itself through ets.refeq when it contains NaN.
    return NarrowValues(checker, source, [&](Type *part) {
        if (part->IsNullType() || part->IsUndefinedType()) {
            return checker->GlobalNeverType();
        }
        auto kind = GetEqualityKind(checker, part);
        if (kind == EqualityKind::UNKNOWN || part->IsNumericEnumType() || checker->CheckIfFloatingPoint(part)) {
            return part;
        }
        return checker->GlobalNeverType();
    });
}

Type *NarrowByTruthiness(Checker *checker, Type *source, bool truthy)
{
    if (truthy) {
        source = checker->GetNonNullishType(source);
    }
    return NarrowValues(checker, source, [&](Type *part) -> Type * {
        if (part->IsStringLiteralType()) {
            return truthy == part->AsStringType()->GetValue().Empty() ? checker->GlobalNeverType() : part;
        }
        if (part->IsStringType() && !truthy) {
            return checker->CreateStringLiteralType("");
        }
        if (!truthy && (part->IsArrayType() || part->IsResizableArrayType() || part->IsTupleType() ||
                        part->IsArrowType() || HasOrdinaryClassInstances(checker, part))) {
            return checker->GlobalNeverType();
        }
        return part;
    });
}

}  // namespace ark::es2panda::checker
