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
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/typeRelation.h"

#include <algorithm>
#include <set>
#include <vector>

namespace ark::es2panda::checker {

static bool HasIdentityEquality(Checker *checker, Type const *type)
{
    if (type->IsArrayType() || type->IsTupleType()) {
        return true;
    }
    if (!type->IsObjectType()) {
        return false;
    }
    auto const *object = type->AsObjectType()->GetConstOriginalBaseType();
    if (!object->IsHeaderComplete()) {
        QueryCacheScope::MarkIncomplete();
        return false;
    }
    if (!object->HasObjectFlag(ObjectFlags::CLASS) ||
        object->HasObjectFlag(ObjectFlags::VALUE_TYPED | ObjectFlags::INTERFACE | ObjectFlags::FUNCTIONAL_REFERENCE)) {
        return false;
    }

    // Only the boxed numbers have intermediate base classes between a
    // value class and Object. Int and Double cover the two superclass
    // chains (Integral and Floating). A user subclass of either base is
    // still an ordinary object. The source of a declaration is immaterial.
    auto *relation = checker->Relation();
    return !relation->IsRuntimeSubtypeOf(checker->GlobalIntBuiltinType(), object) &&
           !relation->IsRuntimeSubtypeOf(checker->GlobalDoubleBuiltinType(), object) &&
           !RuntimeTypeQuery::IsNullClass(object);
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
        bool finite = part->IsEnumType() || part->IsNullType() ||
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

// A runtime test can refine the array class but cannot grant write access.
static bool HasReadonlyAccess(Type const *type, std::set<Type const *> &visited)
{
    if (type == nullptr) {
        return true;
    }
    if (type->HasTypeFlag(TypeFlag::READONLY)) {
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
        bound = checker->GetReadonlyCollectionType(bound);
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
            auto *tested =
                HasReadonlyAccess(alternative, visited) ? checker->GetReadonlyCollectionType(accepted) : accepted;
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
        yes = HasReadonlyAccess(source, visited) ? checker->GetReadonlyCollectionType(target) : target;
    }
    return yes;
}

Type *ExcludeInstanceof(Checker *checker, Type *source, Type *target)
{
    return checker->Relation()->IsCoveredByInstanceof(target, GetInstanceofCheck(checker, target))
               ? CreateDifferenceType(checker, source, target) : nullptr;
}

// The same tags are emitted for primitive operands and observed through
// references. A successful tag test identifies the boxed source type.
struct PrimitiveTag {
    TypeFlag flag;
    char const *name;
    Type *(Checker::*type)() const;
};

static constexpr PrimitiveTag PRIMITIVE_TAGS[] = {
    {TypeFlag::BOOLEAN, "boolean", &Checker::GlobalBooleanBuiltinType},
    {TypeFlag::BYTE, "byte", &Checker::GlobalByteBuiltinType},
    {TypeFlag::CHAR, "char", &Checker::GlobalCharBuiltinType},
    {TypeFlag::SHORT, "short", &Checker::GlobalShortBuiltinType},
    {TypeFlag::INT, "int", &Checker::GlobalIntBuiltinType},
    {TypeFlag::LONG, "long", &Checker::GlobalLongBuiltinType},
    {TypeFlag::FLOAT, "float", &Checker::GlobalFloatBuiltinType},
    {TypeFlag::DOUBLE, "number", &Checker::GlobalDoubleBuiltinType},
    {TypeFlag::VOID, "undefined", &Checker::GlobalUndefinedType},
};

util::StringView PrimitiveTypeofTag(TypeFlag flag)
{
    for (auto const &tag : PRIMITIVE_TAGS) {
        if (tag.flag == flag) {
            return tag.name;
        }
    }
    ES2PANDA_UNREACHABLE();
}

static Type *TypeofBound(Checker *checker, util::StringView name)
{
    for (auto const &tag : PRIMITIVE_TAGS) {
        if (name == tag.name) {
            return (checker->*tag.type)();
        }
    }
    if (name.Is("string")) {
        return checker->GlobalBuiltinStringType();
    }
    if (name.Is("bigint")) {
        return checker->GlobalBigIntType();
    }
    if (name.Is("function")) {
        return checker->GlobalBuiltinFunctionType();
    }
    return checker->GlobalNeverType();
}

static bool IsScalar(Type const *type)
{
    return type->IsPrimitiveType() ||
           (type->IsObjectType() && type->AsObjectType()->HasObjectFlag(ObjectFlags::VALUE_TYPED));
}

Type *NarrowByTypeof(Checker *checker, Type *source, util::StringView tag, bool matched)
{
    // "object" includes null and excludes functions. No class test has
    // this meaning. In particular, an array subclass can be callable.
    if (tag.Is("object")) {
        if (matched) {
            auto *objects = CreateUnionType(checker, {checker->GlobalObjectType(), checker->GlobalNullType()});
            source = NarrowToTypeBound(checker, source, objects);
        }
        return NarrowValues(checker, source, [&](Type *part) {
            if (IsScalar(part) || part->IsUndefinedType() ||
                checker->Relation()->IsSubtypeOf(part, checker->GlobalBuiltinFunctionType())) {
                return matched ? checker->GlobalNeverType() : part;
            }
            if (part->IsNullType() ||
                (HasIdentityEquality(checker, part) &&
                 checker->Relation()->IsIntersectionSubtypeOf(part, checker->GlobalBuiltinFunctionType(),
                                                               checker->GlobalNeverType()))) {
                return matched ? part : checker->GlobalNeverType();
            }
            return part;
        });
    }
    auto *bound = TypeofBound(checker, tag);
    source = checker->MaybeBoxType(source);
    return matched ? NarrowToTypeBound(checker, source, bound)
                   : checker->GetNormalizedType(CreateDifferenceType(checker, source, bound));
}

static bool IsNumber(Checker *checker, Type *type)
{
    return checker->MaybeUnboxType(type)->HasTypeFlag(TypeFlag::NUMERIC);
}

static Type *EqualAlternative(Checker *checker, Type *value, Type *marker, Type *tested, bool strict)
{
    if (!strict && (marker->IsNullType() || marker->IsUndefinedType())) {
        return CreateIntersectionType(checker, {value, checker->GlobalUnionUndefinedNull()});
    }
    // Identity transfers all established memberships, including other
    // conjuncts and the parameter itself, not just its upper bound.
    if (HasIdentityEquality(checker, value) || HasIdentityEquality(checker, marker)) {
        return NarrowToTypeBound(checker, value, tested);
    }
    // A numeric match does not establish a width. Retain every possible
    // numeric alternative, including a parameter bounded by Numeric.
    if (IsNumber(checker, marker)) {
        if (IsNumber(checker, value)) {
            return value;
        }
        if (IsScalar(value) || value->IsNullType() || value->IsUndefinedType() || value->IsArrowType()) {
            return checker->GlobalNeverType();
        }
        return value;
    }
    // Strings, booleans, characters and bigints only match their own
    // class. Bound method references compare the method and receiver.
    if (IsScalar(marker) || marker->IsNullType() || marker->IsUndefinedType()) {
        return NarrowToTypeBound(checker, value, marker);
    }
    if (value->IsNullType() || value->IsUndefinedType()) {
        auto *required = strict ? value : checker->GlobalUnionUndefinedNull();
        return checker->Relation()->IsIntersectionSubtypeOf(marker, required, checker->GlobalNeverType())
                   ? checker->GlobalNeverType() : value;
    }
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
    auto *floating = CreateUnionType(checker, {checker->GlobalFloatBuiltinType(), checker->GlobalDoubleBuiltinType()});
    return NarrowToTypeBound(checker, source, floating);
}

Type *NarrowByTruthiness(Checker *checker, Type *source, bool truthy)
{
    if (truthy) {
        source = checker->GetNonNullishType(source);
    }
    return NarrowValues(checker, source, [&](Type *part) -> Type * {
        if (!truthy && (part->IsArrowType() || HasIdentityEquality(checker, part))) {
            return checker->GlobalNeverType();
        }
        return part;
    });
}

}  // namespace ark::es2panda::checker
