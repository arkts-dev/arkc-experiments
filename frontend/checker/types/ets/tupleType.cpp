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


namespace ark::es2panda::checker {

TupleType::TupleType(const GlobalTypeContext &types, ArenaVector<Type *> &&typeList, ObjectType *wrapper)
    : Type(types, checker::TypeFlag::TUPLE), typeList_(std::move(typeList)), wrapperType_(wrapper)
{
    CheckDomain(wrapper);
    for (auto *type : typeList_) {
        CheckDomain(type);
    }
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
bool TupleType::Identical(TypeRelation *const relation, Type *const other)
{
    return other->IsTupleType() && HasTypeFlag(TypeFlag::READONLY) == other->HasTypeFlag(TypeFlag::READONLY) &&
           GetTupleSize() == other->AsTupleType()->GetTupleSize() &&
           CheckElementsIdentical(relation, other->AsTupleType());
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

void TupleType::Iterate(const TypeTraverser &func) const
{
    for (auto const *const type : typeList_) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
