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

#include "etsUnionType.h"
#include "checker/ets/conversion.h"
#include "checker/ETSchecker.h"

namespace ark::es2panda::checker {
void ETSUnionType::ToString(std::stringstream &ss, bool precise) const
{
    for (auto it = constituentTypes_.begin(); it != constituentTypes_.end(); it++) {
        if ((*it)->IsETSFunctionType()) {
            ss << "(";
        }
        (*it)->ToString(ss, precise);
        if ((*it)->IsETSFunctionType()) {
            ss << ")";
        }
        if (std::next(it) != constituentTypes_.end()) {
            ss << "|";
        }
    }
}

void ETSUnionType::ToAssemblerType(std::stringstream &ss) const
{
    ss << GetAssemblerType();
}

void ETSUnionType::ToDebugInfoType(std::stringstream &ss) const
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

void ETSUnionType::InitAssemblerTypeCache(ETSChecker *checker)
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
            if (assemblerConstituentTypes_[idx]->IsETSNullType()) {
                ss << compiler::Signatures::NULL_ASSEMBLY_TYPE;
                continue;
            }
            assemblerConstituentTypes_[idx]->ToAssemblerTypeWithRank(ss);
        }
        ss << "}";
    }
    assemblerTypeCache_ = util::UString(ss.str(), checker->ProgramAllocator()).View();
}

void ETSUnionType::CanonicalizedAssemblerType(ETSChecker *checker)
{
    auto *const apparent = checker->GetApparentType(this);
    if (!apparent->IsETSUnionType()) {
        assemblerConstituentTypes_.push_back(apparent);
        return;
    }
    if (apparent != this) {
        const auto &types = apparent->AsETSUnionType()->GetAssemblerTypes();
        assemblerConstituentTypes_.insert(assemblerConstituentTypes_.begin(), types.begin(), types.end());
        return;
    }

    ES2PANDA_ASSERT(constituentTypes_.size() > 1);
    bool hasNull = false;
    for (auto *type : constituentTypes_) {
        ES2PANDA_ASSERT(!type->IsETSUnionType());
        if (type->IsETSUndefinedType()) {
            continue;
        }
        if (type->IsETSNullType() && !hasNull) {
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
        assemblerConstituentTypes_.push_back(checker->GlobalETSObjectType());
        return;
    }
    if (assemblerConstituentTypes_.size() == 1) {
        return;
    }

    std::sort(assemblerConstituentTypes_.begin(), assemblerConstituentTypes_.end(),
              [](Type *a, Type *b) { return GetAssemblerTypeString(a) < GetAssemblerTypeString(b); });
}

ETSUnionType::ETSUnionType(ETSChecker *checker, ArenaVector<Type *> &&constituentTypes, Type *normalizedType)
    : Type(TypeFlag::ETS_UNION),
      constituentTypes_(std::move(constituentTypes)),
      assemblerConstituentTypes_(checker->ProgramAllocator()->Adapter()),
      normalizedType_(normalizedType == nullptr ? this : normalizedType)
{
    // Issue #1 all fields in ETSUnionType should be const.
    InitCanonicalAsmTypeCache(checker);
}

void ETSUnionType::InitCanonicalAsmTypeCache(ETSChecker *checker)
{
    ES2PANDA_ASSERT(constituentTypes_.size() > 1);
    if (IsNormalizedUnion()) {
        CanonicalizedAssemblerType(checker);
        InitAssemblerTypeCache(checker);
        return;
    }

    if (!normalizedType_->IsETSUnionType()) {
        assemblerTypeCache_ = util::UString(normalizedType_->ToAssemblerType(), checker->ProgramAllocator()).View();
        return;
    }

    assemblerConstituentTypes_.assign(normalizedType_->AsETSUnionType()->assemblerConstituentTypes_.begin(),
                                      normalizedType_->AsETSUnionType()->assemblerConstituentTypes_.end());
    InitAssemblerTypeCache(checker);
}

bool ETSUnionType::EachTypeRelatedToSomeType(TypeRelation *relation, ETSUnionType *source, ETSUnionType *target)
{
    return std::all_of(source->constituentTypes_.begin(), source->constituentTypes_.end(),
                       [relation, target](auto *s) { return TypeRelatedToSomeType(relation, s, target); });
}

bool ETSUnionType::TypeRelatedToSomeType(TypeRelation *relation, Type *source, ETSUnionType *target)
{
    return std::any_of(target->constituentTypes_.begin(), target->constituentTypes_.end(),
                       [relation, source](auto *t) { return relation->IsIdenticalTo(source, t); });
}

void ETSUnionType::Identical(TypeRelation *relation, Type *other)
{
    if (other->IsETSUnionType()) {
        if (EachTypeRelatedToSomeType(relation, this, other->AsETSUnionType()) &&
            EachTypeRelatedToSomeType(relation, other->AsETSUnionType(), this)) {
            relation->Result(true);
            return;
        }
    }

    relation->Result(false);
}

static void AmbiguousUnionOperation(TypeRelation *relation)
{
    auto checker = relation->GetChecker()->AsETSChecker();
    checker->LogError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, relation->GetNode()->Start());
    conversion::Forbidden(relation);
}

template <typename RelFN>
void ETSUnionType::RelationTarget(TypeRelation *relation, Type *source, RelFN const &relFn)
{
    auto *const checker = relation->GetChecker()->AsETSChecker();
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

bool ETSUnionType::AssignmentSource(TypeRelation *relation, Type *target)
{
    ES2PANDA_ASSERT(!target->IsETSPrimitiveType());
    return relation->Result(
        AllOfConstituentTypes([relation, target](auto *t) { return relation->IsAssignableTo(t, target); }));
}

void ETSUnionType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    auto const relFn = [](TypeRelation *rel, Type *src, Type *tgt) { return rel->IsAssignableTo(src, tgt); };
    RelationTarget(relation, source, relFn);
}

void ETSUnionType::Cast(TypeRelation *relation, Type *target)
{
    ES2PANDA_ASSERT(!target->IsETSPrimitiveType());

    if (relation->InCastingContext()) {
        relation->Result(
            HasSpecificType([relation, target](auto *t) { return relation->IsIdenticalTo(t, target); }) ||
            AnyOfConstituentTypes([relation, target](auto *t) { return relation->IsCastableTo(t, target); }));
        return;
    }

    relation->Result(AllOfConstituentTypes([relation, target](auto *t) { return relation->IsCastableTo(t, target); }));
}

void ETSUnionType::CastTarget(TypeRelation *relation, Type *source)
{
    auto const relFn = [](TypeRelation *rel, Type *src, Type *tgt) -> bool { return rel->IsCastableTo(src, tgt); };
    RelationTarget(relation, source, relFn);
}

static std::optional<Type *> LightMerge(TypeRelation *relation, Type *const t1, Type *const t2)
{
    auto *const checker = relation->GetChecker()->AsETSChecker();
    auto *const never = checker->GetGlobalTypesHolder()->GlobalETSNeverType();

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
    if (!t1->IsETSStringType() || !t2->IsETSStringType()) {
        return std::nullopt;
    }

    if (t1->HasTypeFlag(TypeFlag::STRING_LITERAL) && t2->HasTypeFlag(TypeFlag::STRING_LITERAL)) {
        // type identical situation had been excluded before.
        return std::nullopt;
    }
    return t1->HasTypeFlag(TypeFlag::STRING_LITERAL) ? t2 : t1;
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

void ETSUnionType::LinearizeAndEraseIdentical(TypeRelation *relation, ArenaVector<Type *> &types,
                                              bool needSubtypeReduction)
{
    std::size_t const initialSz = types.size();
    for (std::size_t i = 0U; i < initialSz; ++i) {
        auto ct = types[i];
        ES2PANDA_ASSERT(ct != nullptr);
        if (ct->IsETSUnionType()) {
            auto const &otherTypes = ct->AsETSUnionType()->ConstituentTypes();
            types.insert(types.end(), otherTypes.begin(), otherTypes.end());
            types[i] = nullptr;
        } else if (ct->IsNeverType()) {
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

void ETSUnionType::NormalizeTypes(TypeRelation *relation, ArenaVector<Type *> &types)
{
    if (types.size() == 1U) {
        return;
    }

    LinearizeAndEraseIdentical(relation, types, true);
}

Type *ETSUnionType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker()->AsETSChecker();
    std::vector<Type *> copiedConstituents;
    for (auto *it : constituentTypes_) {
        copiedConstituents.emplace_back(it->Instantiate(allocator, relation, globalTypes));
    }
    return checker->CreateETSUnionType(std::move(copiedConstituents));
}

Type *ETSUnionType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    auto *const checker = relation->GetChecker()->AsETSChecker();
    std::vector<Type *> substitutedConstituents;
    for (auto *ctype : constituentTypes_) {
        substitutedConstituents.emplace_back(ctype->Substitute(relation, substitution));
    }
    return checker->CreateETSUnionType(std::move(substitutedConstituents));
}

void ETSUnionType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    for (auto const *ctype : ConstituentTypes()) {
        if (relation->IsSupertypeOf(ctype, source)) {
            return;
        }
    }
}

void ETSUnionType::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    for (auto const *ctype : ConstituentTypes()) {
        if (!relation->IsSupertypeOf(target, ctype)) {
            return;
        }
    }
}

void ETSUnionType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    for (auto *ctype : ConstituentTypes()) {
        relation->CheckVarianceRecursively(ctype, relation->TransferVariant(varianceFlag, VarianceFlag::COVARIANT));
    }
}

//  ATTENTION! When calling this method we assume that 'AssignmentTarget(...)' check was passes successfully,
//  thus the required assignable type (or corresponding supertype) always exists.
checker::Type *ETSUnionType::GetAssignableType(checker::ETSChecker *checker, checker::Type *sourceType,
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
    std::map<std::uint32_t, checker::ETSObjectType *> numericTypes {};
    auto *objectType = sourceType->AsETSObjectType();
    if (auto *assignableType = GetAssignableBuiltinType(checker, objectType, numericTypes); assignableType != nullptr) {
        return assignableType;
    }

    if (!numericTypes.empty()) {
        return (*std::prev(numericTypes.end())).second;
    }
    return nullptr;
}

checker::Type *ETSUnionType::GetAssignableBuiltinType(
    checker::ETSChecker *checker, checker::ETSObjectType *sourceType,
    std::map<std::uint32_t, checker::ETSObjectType *> &numericTypes) const
{
    for (auto *constituentType : constituentTypes_) {
        if (!constituentType->IsETSObjectType() && !constituentType->IsETSTupleType()) {
            continue;
        }

        ETSObjectType *objectType = constituentType->AsETSObjectType();
        if (!objectType->IsBuiltinNumeric()) {
            continue;
        }

        if (checker->Relation()->IsIdenticalTo(objectType, sourceType)) {
            return sourceType;
        }

        numericTypes.emplace(ETSObjectType::GetPrecedence(checker, objectType), objectType);
    }

    return nullptr;
}

void ETSUnionType::ExtractTypes(TypeRelation *relation, Type *testedType, std::vector<Type *> &consTypes,
                                std::vector<Type *> &altTypes) noexcept
{
    ES2PANDA_ASSERT(!testedType->IsETSPrimitiveType() && !testedType->IsETSUnionType());

    SavedTypeRelationFlagsContext const savedFlags(relation, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);

    auto it = altTypes.cbegin();
    while (it != altTypes.cend()) {
        auto *constituentType = (*it);
        if (constituentType->IsETSTypeParameter()) {
            constituentType = constituentType->AsETSTypeParameter()->GetConstraintType();
        }

        if (relation->IsIdenticalTo(constituentType, testedType)) {
            //  #33914 (DZ) Temporary hack so that ArkUI demo applications could pass CI
            //  After merging this patch and implementation of corresponding changes in ArkUI
            //  should be returned back to consTypes-.-emplace_back(- constituentType -)
            consTypes.emplace_back(!testedType->IsETSResizableArrayType() ? constituentType : testedType);
            if (!(*it)->IsETSTypeParameter()) {
                it = altTypes.erase(it);
                continue;
            }
        } else if (relation->IsSupertypeOf(constituentType, testedType)) {
            consTypes.emplace_back(testedType);
        } else if (relation->IsSupertypeOf(testedType, constituentType)) {
            consTypes.emplace_back(testedType);
            if (!(*it)->IsETSTypeParameter()) {
                it = altTypes.erase(it);
                continue;
            }
        }

        ++it;
    }
}

//  Returns pair <consequent_path_type, alternative_path_type>
std::pair<Type *, Type *> ETSUnionType::GetComplimentaryType(ETSChecker *const checker, Type *sourceType)
{
    std::vector<Type *> consTypes {};
    std::vector<Type *> altTypes {constituentTypes_.begin(), constituentTypes_.end()};

    if (sourceType->IsETSUnionType()) {
        for (auto *constituentType : sourceType->AsETSUnionType()->ConstituentTypes()) {
            ExtractTypes(checker->Relation(), constituentType, consTypes, altTypes);
        }
    } else {
        ExtractTypes(checker->Relation(), sourceType, consTypes, altTypes);
    }

    if (consTypes.empty()) {
        return std::make_pair(checker->GetGlobalTypesHolder()->GlobalETSNeverType(), this);
    }

    // remove possibly identical types
    std::sort(consTypes.begin(), consTypes.end());
    auto last = std::unique(consTypes.begin(), consTypes.end());
    consTypes.erase(last, consTypes.end());

    auto *consequentType = (consTypes.size() == 1U) ? consTypes[0U] : checker->CreateETSUnionType(std::move(consTypes));

    checker::Type *alternateType;
    if (auto const size = altTypes.size(); size == 0U) {
        alternateType = checker->GetGlobalTypesHolder()->GlobalETSNeverType();
    } else if (size == 1U) {
        alternateType = altTypes[0U];
    } else {
        alternateType = checker->CreateETSUnionType(std::move(altTypes));
    }

    return std::make_pair(consequentType, alternateType);
}

bool ETSUnionType::IsOverlapWith(TypeRelation *relation, Type const *type) const noexcept
{
    // NOTE(aakmaev): replace this func with intersection type when it will be implemented
    for (auto *ct : constituentTypes_) {
        if (type->IsETSUnionType() && type->AsETSUnionType()->IsOverlapWith(relation, ct)) {
            return true;
        }
        if (type->IsETSObjectType() && ct->IsETSObjectType()) {
            if (type->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_NUMERIC) &&
                ct->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_NUMERIC)) {
                return true;
            }
        }
        if (relation->IsSupertypeOf(ct, type) || relation->IsSupertypeOf(type, ct)) {
            return true;
        }
    }
    return false;
}

void ETSUnionType::Iterate(const TypeTraverser &func) const
{
    for (auto const *type : ConstituentTypes()) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
