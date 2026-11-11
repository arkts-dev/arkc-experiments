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

#include "util/helpers.h"
#include <numeric>

#include "unionType.h"
#include "checker/ets/conversion.h"
#include "checker/checker.h"

namespace ark::es2panda::checker {
void UnionType::ToString(std::stringstream &ss, bool precise) const
{
    for (auto it = constituentTypes_.begin(); it != constituentTypes_.end(); it++) {
        if ((*it)->IsFunctionType()) {
            ss << "(";
        }
        (*it)->ToString(ss, precise);
        if ((*it)->IsFunctionType()) {
            ss << ")";
        }
        if (std::next(it) != constituentTypes_.end()) {
            ss << "|";
        }
    }
}

void UnionType::ToAssemblerType(std::stringstream &ss) const
{
    ss << GetAssemblerType();
}

void UnionType::ToDebugInfoType(std::stringstream &ss) const
{
    if (assemblerConstituentTypes_.size() == 1) {
        assemblerConstituentTypes_[0]->ToDebugInfoType(ss);
        return;
    }
    ss << "{U";
    // NOLINTNEXTLINE(modernize-loop-convert)
    for (size_t idx = 0; idx < assemblerConstituentTypes_.size(); idx++) {
        assemblerConstituentTypes_[idx]->ToDebugInfoType(ss);
        if (idx != assemblerConstituentTypes_.size() - 1) {
            ss << ",";
        }
    }
    ss << "}";
}

static std::string GetAssemblerTypeString(Type *type)
{
    std::stringstream ss;
    type->ToAssemblerTypeWithRank(ss);
    return ss.str();
}

void UnionType::InitAssemblerTypeCache(Checker *checker)
{
    ES2PANDA_ASSERT(!assemblerConstituentTypes_.empty());
    std::stringstream ss;
    if (assemblerConstituentTypes_.size() == 1) {
        assemblerConstituentTypes_[0]->ToAssemblerTypeWithRank(ss);
    } else {
        ss << "{U";
        for (size_t idx = 0; idx < assemblerConstituentTypes_.size(); idx++) {
            if (idx != 0) {
                ss << ",";
            }
            if (assemblerConstituentTypes_[idx]->IsNullType()) {
                ss << compiler::Signatures::NULL_ASSEMBLY_TYPE;
                continue;
            }
            assemblerConstituentTypes_[idx]->ToAssemblerTypeWithRank(ss);
        }
        ss << "}";
    }
    assemblerTypeCache_ = util::UString(ss.str(), checker->Allocator()).View();
}

void UnionType::CanonicalizedAssemblerType(Checker *checker)
{
    auto *const apparent = checker->GetApparentType(this);
    if (!apparent->IsUnionType()) {
        assemblerConstituentTypes_.push_back(apparent);
        return;
    }
    if (apparent != this) {
        const auto &types = apparent->AsUnionType()->GetAssemblerTypes();
        assemblerConstituentTypes_.insert(assemblerConstituentTypes_.begin(), types.begin(), types.end());
        return;
    }

    ES2PANDA_ASSERT(constituentTypes_.size() > 1);
    bool hasNull = false;
    for (auto *type : constituentTypes_) {
        ES2PANDA_ASSERT(!type->IsUnionType());
        if (type->IsUndefinedType()) {
            continue;
        }
        if (type->IsNullType() && !hasNull) {
            hasNull = true;
            assemblerConstituentTypes_.push_back(type);
            continue;
        }
        if (type->IsTypeError()) {
            assemblerConstituentTypes_.clear();
            assemblerConstituentTypes_.push_back(checker->GlobalTypeError());
            return;
        }
        auto found =
            std::find_if(assemblerConstituentTypes_.begin(), assemblerConstituentTypes_.end(),
                         [&type](Type *t) { return GetAssemblerTypeString(type) == GetAssemblerTypeString(t); });
        if (found == assemblerConstituentTypes_.end()) {
            assemblerConstituentTypes_.push_back(type);
        }
    }
    if (assemblerConstituentTypes_.empty()) {
        assemblerConstituentTypes_.push_back(checker->GlobalObjectType());
        return;
    }
    if (assemblerConstituentTypes_.size() == 1) {
        return;
    }

    std::sort(assemblerConstituentTypes_.begin(), assemblerConstituentTypes_.end(),
              [](Type *a, Type *b) { return GetAssemblerTypeString(a) < GetAssemblerTypeString(b); });
}

UnionType::UnionType(Checker *checker, ArenaVector<Type *> &&constituentTypes, Type *normalizedType)
    : Type(TypeFlag::UNION),
      constituentTypes_(std::move(constituentTypes)),
      assemblerConstituentTypes_(checker->Allocator()->Adapter()),
      normalizedType_(normalizedType == nullptr ? this : normalizedType)
{
    // Issue #1 all fields in UnionType should be const.
    InitCanonicalAsmTypeCache(checker);
}

void UnionType::InitCanonicalAsmTypeCache(Checker *checker)
{
    ES2PANDA_ASSERT(constituentTypes_.size() > 1);
    if (IsNormalizedUnion()) {
        CanonicalizedAssemblerType(checker);
        InitAssemblerTypeCache(checker);
        return;
    }

    if (!normalizedType_->IsUnionType()) {
        assemblerTypeCache_ = util::UString(normalizedType_->ToAssemblerType(), checker->Allocator()).View();
        return;
    }

    assemblerConstituentTypes_.assign(normalizedType_->AsUnionType()->assemblerConstituentTypes_.begin(),
                                      normalizedType_->AsUnionType()->assemblerConstituentTypes_.end());
    InitAssemblerTypeCache(checker);
}

bool UnionType::EachTypeRelatedToSomeType(TypeRelation *relation, UnionType *source, UnionType *target)
{
    return std::all_of(source->constituentTypes_.begin(), source->constituentTypes_.end(),
                       [relation, target](auto *s) { return TypeRelatedToSomeType(relation, s, target); });
}

bool UnionType::TypeRelatedToSomeType(TypeRelation *relation, Type *source, UnionType *target)
{
    return std::any_of(target->constituentTypes_.begin(), target->constituentTypes_.end(),
                       [relation, source](auto *t) { return relation->IsIdenticalTo(source, t); });
}

void UnionType::Identical(TypeRelation *relation, Type *other)
{
    if (other->IsUnionType()) {
        if (EachTypeRelatedToSomeType(relation, this, other->AsUnionType()) &&
            EachTypeRelatedToSomeType(relation, other->AsUnionType(), this)) {
            relation->Result(true);
            return;
        }
    }

    relation->Result(false);
}

static void AmbiguousUnionOperation(TypeRelation *relation)
{
    auto checker = relation->GetChecker();
    checker->LogError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, relation->GetNode()->Start());
    conversion::Forbidden(relation);
}

template <typename RelFN>
void UnionType::RelationTarget(TypeRelation *relation, Type *source, RelFN const &relFn)
{
    auto *const checker = relation->GetChecker();
    auto *const refsource = checker->MaybeBoxType(source);

    relation->Result(false);

    if (AnyOfConstituentTypes([relation, refsource, relFn](auto *t) { return relFn(relation, refsource, t); })) {
        relation->Result(true);
        return;
    }

    if (refsource == source) {
        relation->IsSupertypeOf(this, refsource);
        return;
    }

    // The remainder only makes sense as part of computation in IsLegalBoxedPrimitiveConversion.

    bool related = false;
    for (auto *ct : ConstituentTypes()) {
        if (relFn(relation, source, checker->MaybeUnboxType(ct))) {
            if (related) {
                AmbiguousUnionOperation(relation);
                return;
            }
            related = true;
        }
    }

    relation->Result(related);
}

bool UnionType::AssignmentSource(TypeRelation *relation, Type *target)
{
    ES2PANDA_ASSERT(!target->IsPrimitiveType());
    return relation->Result(
        AllOfConstituentTypes([relation, target](auto *t) { return relation->IsAssignableTo(t, target); }));
}

void UnionType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    auto const relFn = [](TypeRelation *rel, Type *src, Type *tgt) { return rel->IsAssignableTo(src, tgt); };
    RelationTarget(relation, source, relFn);
}

void UnionType::Cast(TypeRelation *relation, Type *target)
{
    ES2PANDA_ASSERT(!target->IsPrimitiveType());

    if (relation->InCastingContext()) {
        relation->Result(
            HasSpecificType([relation, target](auto *t) { return relation->IsIdenticalTo(t, target); }) ||
            AnyOfConstituentTypes([relation, target](auto *t) { return relation->IsCastableTo(t, target); }));
        return;
    }

    relation->Result(AllOfConstituentTypes([relation, target](auto *t) { return relation->IsCastableTo(t, target); }));
}

void UnionType::CastTarget(TypeRelation *relation, Type *source)
{
    auto const relFn = [](TypeRelation *rel, Type *src, Type *tgt) -> bool { return rel->IsCastableTo(src, tgt); };
    RelationTarget(relation, source, relFn);
}

static std::optional<Type *> LightMerge(TypeRelation *relation, Type *const t1, Type *const t2)
{
    auto *const checker = relation->GetChecker();
    auto *const never = checker->GetGlobalTypesHolder()->GlobalNeverType();

    if (util::Helpers::TypeContainsParameterUnderInference(t1) ||
        util::Helpers::TypeContainsParameterUnderInference(t2)) {
        return std::nullopt;
    }

    // Merge the same type to one in the union.
    if (relation->IsIdenticalTo(t1, t2)) {
        return t1;
    }

    // Clear the non-readonly type or the never type in the union.
    if (relation->IsReadonlyTypeOf(t1, t2) || t2 == never) {
        return t1;
    }

    if (relation->IsReadonlyTypeOf(t2, t1) || t1 == never) {
        return t2;
    }

    // Merge the string literal types to string type in the union.
    if (!t1->IsStringType() || !t2->IsStringType()) {
        return std::nullopt;
    }

    if (t1->IsConstantType() && t2->IsConstantType()) {
        // type identical situation had been excluded before.
        return std::nullopt;
    }
    return t1->IsConstantType() ? t2 : t1;
}

static std::optional<Type *> MergeSubTypes(TypeRelation *relation, Type *const t1, Type *const t2)
{
    if (util::Helpers::TypeContainsParameterUnderInference(t1) ||
        util::Helpers::TypeContainsParameterUnderInference(t2)) {
        return std::nullopt;
    }

    // Do Super-Sub type merge.
    if (relation->IsSupertypeOf(t1, t2)) {
        return t1;
    }
    if (relation->IsSupertypeOf(t2, t1)) {
        return t2;
    }
    return std::nullopt;
}

template <typename MergeFn>
static void MergeTypes(ArenaVector<Type *> &types, TypeRelation *relation, MergeFn &&tryMerge)
{
    for (auto cmpIt = types.begin(); cmpIt != types.end(); ++cmpIt) {
        auto it = std::next(cmpIt);
        while (it != types.end()) {
            if (auto merged = tryMerge(relation, *cmpIt, *it); !merged) {
                ++it;
            } else if (*merged == *cmpIt) {
                it = types.erase(it);
            } else {
                cmpIt = types.erase(cmpIt);
                it = cmpIt != types.end() ? std::next(cmpIt) : cmpIt;
            }
        }
    }
}

void UnionType::LinearizeAndEraseIdentical(TypeRelation *relation, ArenaVector<Type *> &types,
                                           bool needSubtypeReduction)
{
    std::size_t const initialSz = types.size();
    for (std::size_t i = 0U; i < initialSz; ++i) {
        auto ct = types[i];
        ES2PANDA_ASSERT(ct != nullptr);
        if (ct->IsUnionType()) {
            auto const &otherTypes = ct->AsUnionType()->ConstituentTypes();
            types.insert(types.end(), otherTypes.begin(), otherTypes.end());
            types[i] = nullptr;
        }
    }

    // Remove nullptrs
    types.erase(std::remove_if(types.begin(), types.end(), [](Type *ct) { return ct == nullptr; }), types.end());

    // Do normalization
    if (!needSubtypeReduction) {
        MergeTypes(types, relation, LightMerge);
    } else {
        MergeTypes(types, relation, MergeSubTypes);
    }
}

void UnionType::NormalizeTypes(TypeRelation *relation, ArenaVector<Type *> &types)
{
    if (types.size() == 1U) {
        return;
    }

    LinearizeAndEraseIdentical(relation, types, true);
}

Type *UnionType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker();
    std::vector<Type *> copiedConstituents;
    for (auto *it : constituentTypes_) {
        copiedConstituents.emplace_back(it->Instantiate(allocator, relation, globalTypes));
    }
    return checker->CreateUnionType(std::move(copiedConstituents));
}

Type *UnionType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    std::vector<Type *> substitutedConstituents;
    for (auto *ctype : constituentTypes_) {
        substitutedConstituents.emplace_back(ctype->Substitute(relation, substitution));
    }
    return checker->CreateUnionType(std::move(substitutedConstituents));
}

void UnionType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    for (auto const *ctype : ConstituentTypes()) {
        if (relation->IsSupertypeOf(ctype, source)) {
            return;
        }
    }
}

void UnionType::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    for (auto const *ctype : ConstituentTypes()) {
        if (!relation->IsSupertypeOf(target, ctype)) {
            return;
        }
    }
}

void UnionType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    for (auto *ctype : ConstituentTypes()) {
        relation->CheckVarianceRecursively(ctype, relation->TransferVariant(varianceFlag, VarianceFlag::COVARIANT));
    }
}

//  ATTENTION! When calling this method we assume that 'AssignmentTarget(...)' check was passes successfully,
//  thus the required assignable type (or corresponding supertype) always exists.
checker::Type *UnionType::GetAssignableType(checker::Checker *checker, checker::Type *sourceType,
                                            [[maybe_unused]] std::optional<double> value) const
{
    for (auto *ctype : ConstituentTypes()) {
        if (checker->Relation()->IsSupertypeOf(ctype, sourceType)) {
            return ctype;
        }
    }

    if (!sourceType->IsBuiltinNumeric()) {
        return nullptr;
    }

    // NOTE (DZ): we still keep 'numericTypes` collection for possible processing cases like 'let x: short|double = 1`
    //            Waiting for complete clearness in spec - now return the highest type in such a case or type itself.
    //            Maybe 'value' will be used for this purpose
    std::map<std::uint32_t, checker::ObjectType *> numericTypes {};
    auto *objectType = sourceType->AsObjectType();
    if (auto *assignableType = GetAssignableBuiltinType(checker, objectType, numericTypes); assignableType != nullptr) {
        return assignableType;
    }

    if (!numericTypes.empty()) {
        return (*std::prev(numericTypes.end())).second;
    }
    return nullptr;
}

checker::Type *UnionType::GetAssignableBuiltinType(checker::Checker *checker, checker::ObjectType *sourceType,
                                                   std::map<std::uint32_t, checker::ObjectType *> &numericTypes) const
{
    for (auto *constituentType : constituentTypes_) {
        if (!constituentType->IsObjectType() && !constituentType->IsTupleType()) {
            continue;
        }

        ObjectType *objectType = constituentType->AsObjectType();
        if (!objectType->IsBuiltinNumeric()) {
            continue;
        }

        if (checker->Relation()->IsIdenticalTo(objectType, sourceType)) {
            return sourceType;
        }

        numericTypes.emplace(ObjectType::GetPrecedence(checker, objectType), objectType);
    }

    return nullptr;
}

void UnionType::ExtractTypes(TypeRelation *relation, Type *testedType, std::vector<Type *> &consTypes,
                             std::vector<Type *> &altTypes) noexcept
{
    ES2PANDA_ASSERT(!testedType->IsPrimitiveType() && !testedType->IsUnionType());

    SavedTypeRelationFlagsContext const savedFlags(relation, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);

    auto it = altTypes.cbegin();
    while (it != altTypes.cend()) {
        auto *constituentType = (*it);
        if (constituentType->IsTypeParameter()) {
            constituentType = constituentType->AsTypeParameter()->GetConstraintType();
        }

        if (relation->IsIdenticalTo(constituentType, testedType)) {
            //  #33914 (DZ) Temporary hack so that ArkUI demo applications could pass CI
            //  After merging this patch and implementation of corresponding changes in ArkUI
            //  should be returned back to consTypes-.-emplace_back(- constituentType -)
            consTypes.emplace_back(!testedType->IsResizableArrayType() ? constituentType : testedType);
            if (!(*it)->IsTypeParameter()) {
                it = altTypes.erase(it);
                continue;
            }
        } else if (relation->IsSupertypeOf(constituentType, testedType)) {
            consTypes.emplace_back(testedType);
        } else if (relation->IsSupertypeOf(testedType, constituentType)) {
            consTypes.emplace_back(testedType);
            if (!(*it)->IsTypeParameter()) {
                it = altTypes.erase(it);
                continue;
            }
        }

        ++it;
    }
}

//  Returns pair <consequent_path_type, alternative_path_type>
std::pair<Type *, Type *> UnionType::GetComplimentaryType(Checker *const checker, Type *sourceType)
{
    std::vector<Type *> consTypes {};
    std::vector<Type *> altTypes {constituentTypes_.begin(), constituentTypes_.end()};

    if (sourceType->IsUnionType()) {
        for (auto *constituentType : sourceType->AsUnionType()->ConstituentTypes()) {
            ExtractTypes(checker->Relation(), constituentType, consTypes, altTypes);
        }
    } else {
        ExtractTypes(checker->Relation(), sourceType, consTypes, altTypes);
    }

    if (consTypes.empty()) {
        return std::make_pair(checker->GetGlobalTypesHolder()->GlobalNeverType(), this);
    }

    // remove possibly identical types
    std::sort(consTypes.begin(), consTypes.end());
    auto last = std::unique(consTypes.begin(), consTypes.end());
    consTypes.erase(last, consTypes.end());

    auto *consequentType = (consTypes.size() == 1U) ? consTypes[0U] : checker->CreateUnionType(std::move(consTypes));

    checker::Type *alternateType;
    if (auto const size = altTypes.size(); size == 0U) {
        alternateType = checker->GetGlobalTypesHolder()->GlobalNeverType();
    } else if (size == 1U) {
        alternateType = altTypes[0U];
    } else {
        alternateType = checker->CreateUnionType(std::move(altTypes));
    }

    return std::make_pair(consequentType, alternateType);
}

bool UnionType::IsOverlapWith(TypeRelation *relation, Type const *type) const noexcept
{
    // NOTE(aakmaev): replace this func with intersection type when it will be implemented
    for (auto *ct : constituentTypes_) {
        if (type->IsUnionType() && type->AsUnionType()->IsOverlapWith(relation, ct)) {
            return true;
        }
        if (type->IsObjectType() && ct->IsObjectType()) {
            if (type->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_NUMERIC) &&
                ct->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_NUMERIC)) {
                return true;
            }
        }
        if (relation->IsSupertypeOf(ct, type) || relation->IsSupertypeOf(type, ct)) {
            return true;
        }
    }
    return false;
}

void UnionType::Iterate(const TypeTraverser &func) const
{
    for (auto const *type : ConstituentTypes()) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
