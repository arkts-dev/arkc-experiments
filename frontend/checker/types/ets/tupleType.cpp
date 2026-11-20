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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "tupleType.h"

namespace ark::es2panda::checker {

TupleType::TupleType(const GlobalTypeContext &types, ArenaVector<Type *> &&typeList, ObjectType *wrapper, bool readonly)
    : Type(types, static_cast<TypeFlag>(TypeFlag::TUPLE | (readonly ? TypeFlag::READONLY : TypeFlag::NONE))),
      typeList_(std::move(typeList)),
      wrapperType_(wrapper)
{
    CheckDomain(wrapper);
    for (auto *type : typeList_) {
        CheckDomain(type);
    }
}

Type *TupleType::GetTypeAtIndex(const TupleSizeType index) const
{
    if (index >= GetTupleSize()) {  // happens when dealing with type errors
        return nullptr;
    }
    return GetTupleTypesList().at(index);
}

// CC-OFFNXT(G.FMT.14-CPP) project code style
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
