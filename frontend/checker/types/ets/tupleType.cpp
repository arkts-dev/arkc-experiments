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

TupleType::TupleType(const GlobalTypeContext &types, ObjectType *wrapper, bool readonly)
    : Type(types, TypeFlag::TUPLE | (readonly ? TypeFlag::READONLY : TypeFlag::NONE)), wrapperType_(wrapper)
{
    CheckDomain(wrapper);
}

ArenaVector<Type *> const &TupleType::GetTupleTypesList() const noexcept
{
    return wrapperType_->TypeArguments();
}

Type *TupleType::GetTypeAtIndex(size_t index) const
{
    if (index >= GetTupleSize()) {  // happens when dealing with type errors
        return nullptr;
    }
    return GetTupleTypesList().at(index);
}

Type *TupleType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    std::vector<Type *> elements;
    elements.reserve(GetTupleSize());
    bool changed = false;
    for (auto *element : GetTupleTypesList()) {
        elements.push_back(element->Substitute(relation, substitution));
        changed |= elements.back() != element;
    }
    return changed ? relation->GetChecker()->CreateTupleType(std::move(elements), HasTypeFlag(TypeFlag::READONLY)) : this;
}

void TupleType::Iterate(const TypeTraverser &func) const
{
    for (auto *type : GetTupleTypesList()) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
