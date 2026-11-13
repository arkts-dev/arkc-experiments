/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "tupleType.h"

#include "checker/ets/conversion.h"

namespace ark::es2panda::checker {

TupleType::TupleType(Checker *checker, ArenaVector<Type *> &&typeList)
    : Type(checker::TypeFlag::TUPLE), typeList_(std::move(typeList))
{
    typeFlags_ |= TypeFlag::TUPLE;

    auto typeSize = typeList_.size();
    auto *type = checker->GlobalBuiltinTupleType(typeSize);

    auto const &typeArguments = type->TypeArguments();
    typeSize = typeArguments.size();  // We can have more actual parameters than type arguments!

    Substitution substitution {};
    for (std::size_t i = 0U; i < typeSize; ++i) {
        ES2PANDA_ASSERT(typeArguments[i]->IsTypeParameter());
        substitution.emplace(typeArguments[i]->AsTypeParameter(), typeList_[i]);
    }

    wrapperType_ = type->Substitute(checker->Relation(), &substitution);
}

void TupleType::ToString(std::stringstream &ss, bool precise) const
{
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }

    ss << "[";

    for (auto it = typeList_.begin(); it != typeList_.end(); it++) {
        (*it)->ToString(ss, precise);

        if (std::next(it) != typeList_.end()) {
            ss << ", ";
        }
    }

    ss << "]";
}

void TupleType::ToAssemblerType(std::stringstream &ss) const
{
    wrapperType_->ToAssemblerType(ss);
}

void TupleType::ToDebugInfoType(std::stringstream &ss) const
{
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }

    ss << "[";

    for (auto it = typeList_.begin(); it != typeList_.end(); it++) {
        (*it)->ToDebugInfoType(ss);

        if (std::next(it) != typeList_.end()) {
            ss << ", ";
        }
    }

    ss << "]";
}

Type *TupleType::GetTypeAtIndex(const TupleSizeType index) const
{
    if (index >= GetTupleSize()) {  // happens when dealing with type errors
        return nullptr;
    }
    return GetTupleTypesList().at(index);
}

bool TupleType::CheckElementsIdentical(TypeRelation *relation, const TupleType *other) const
{
    ES2PANDA_ASSERT(GetTupleSize() <= other->GetTupleSize());
    for (TupleSizeType idx = 0U; idx < GetTupleSize(); ++idx) {
        if (!relation->IsIdenticalTo(GetTypeAtIndex(idx), other->GetTypeAtIndex(idx))) {
            return false;
        }
    }
    return true;
}

// CC-OFFNXT(G.FMT.14-CPP) project code style
bool TupleType::IsBridgeContext(TypeRelation *relation) const
{
    auto status = relation->GetChecker()->Analyzer().State().Status();
    return (status & CheckerStatus::IN_BRIDGE_TEST) != 0U;
}

bool TupleType::CheckElementsCovariant(TypeRelation *relation, const TupleType *source) const
{
    ES2PANDA_ASSERT(GetTupleSize() <= source->GetTupleSize());
    for (TupleSizeType idx = 0U; idx < GetTupleSize(); ++idx) {
        if (!relation->IsSupertypeOf(GetTypeAtIndex(idx), source->GetTypeAtIndex(idx))) {
            return false;
        }
    }
    return true;
}

void TupleType::Identical(TypeRelation *const relation, Type *const other)
{
    relation->Result(false);

    if (other->IsTupleType() && HasTypeFlag(TypeFlag::READONLY) == other->HasTypeFlag(TypeFlag::READONLY)) {
        auto *tupleType = other->AsTupleType();
        if (GetTupleSize() == tupleType->GetTupleSize() && CheckElementsIdentical(relation, tupleType)) {
            relation->Result(true);
        }
    }
}

bool TupleType::AssignmentSource(TypeRelation *const relation, Type *const target)
{
    IsSubtypeOf(relation, target);
    return relation->IsTrue();
}

void TupleType::AssignmentTarget(TypeRelation *const relation, Type *const source)
{
    IsSupertypeOf(relation, source);
}

Type *TupleType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    std::vector<Type *> newTypeList;

    for (auto *const tupleTypeListElement : GetTupleTypesList()) {
        newTypeList.emplace_back(tupleTypeListElement->Substitute(relation, substitution));
    }

    return checker->CreateTupleType(std::move(newTypeList), HasTypeFlag(TypeFlag::READONLY));
}

void TupleType::IsSubtypeOf(TypeRelation *const relation, Type *target)
{
    if (target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()) {
        relation->Result(true);
        return;
    }

    relation->Result(false);

    if (HasTypeFlag(TypeFlag::READONLY) && !target->HasTypeFlag(TypeFlag::READONLY)) {
        return;
    }

    if (target->IsObjectType()) {
        relation->IsSupertypeOf(target, GetWrapperType());
        return;
    }

    if (!target->IsTupleType()) {
        return;
    }

    auto *tupleType = target->AsTupleType();
    if (GetTupleSize() < tupleType->GetTupleSize()) {
        return;
    }

    const bool isCompatible = IsBridgeContext(relation) ? tupleType->CheckElementsCovariant(relation, this)
                                                        : tupleType->CheckElementsIdentical(relation, this);
    if (isCompatible) {
        relation->Result(true);
    }
}

void TupleType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    relation->Result(false);

    if (source->HasTypeFlag(TypeFlag::READONLY) && !HasTypeFlag(TypeFlag::READONLY)) {
        return;
    }

    if (source->IsObjectType()) {
        relation->IsSupertypeOf(GetWrapperType(), source);
        return;
    }

    if (!source->IsTupleType()) {
        return;
    }

    auto *tupleType = source->AsTupleType();
    if (GetTupleSize() > tupleType->GetTupleSize()) {
        return;
    }

    const bool isCompatible = IsBridgeContext(relation) ? CheckElementsCovariant(relation, tupleType)
                                                        : CheckElementsIdentical(relation, tupleType);
    if (isCompatible) {
        relation->Result(true);
    }
}

void TupleType::Cast(TypeRelation *const relation, Type *const target)
{
    if (!(target->IsTupleType() || target->IsArrayType())) {
        conversion::Forbidden(relation);
        return;
    }

    if (target->IsArrayType() && (!target->IsTupleType())) {
        auto *const arrayTarget = target->AsArrayType();

        if (!arrayTarget->ElementType()->IsObjectType()) {
            conversion::Forbidden(relation);
            return;
        }

        const bool elementsAreSupertypes =
            std::all_of(GetTupleTypesList().begin(), GetTupleTypesList().end(),
                        [&relation, &arrayTarget](auto *const tupleTypeAtIdx) {
                            return relation->IsSupertypeOf(arrayTarget->ElementType(), tupleTypeAtIdx);
                        });

        relation->Result(elementsAreSupertypes);
        return;
    }

    const auto *const tupleTarget = target->AsTupleType();

    if (tupleTarget->GetTupleSize() != GetTupleSize()) {
        return;
    }

    for (TupleSizeType idx = 0; idx < GetTupleSize(); ++idx) {
        if (!relation->IsSupertypeOf(GetTypeAtIndex(idx), tupleTarget->GetTypeAtIndex(idx))) {
            return;
        }
    }

    relation->Result(true);
}

Type *TupleType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                             [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker();
    ArenaVector<Type *> copiedElements(checker->Allocator()->Adapter());
    copiedElements.reserve(GetTupleTypesList().size());
    for (auto t : GetTupleTypesList()) {
        copiedElements.push_back(t->Instantiate(allocator, relation, globalTypes));
    }
    auto *const tupleType = allocator->New<TupleType>(checker, std::move(copiedElements));
    ES2PANDA_ASSERT(tupleType != nullptr);
    tupleType->typeFlags_ = typeFlags_;
    return tupleType;
}

void TupleType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    for (auto const &ctype : typeList_) {
        relation->CheckVarianceRecursively(ctype, relation->TransferVariant(varianceFlag, VarianceFlag::INVARIANT));
    }
}

void TupleType::Iterate(const TypeTraverser &func) const
{
    for (auto const *const type : typeList_) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
