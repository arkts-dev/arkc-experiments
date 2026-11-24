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

#include "checker/typeCreation.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/typeRelation.h"

#include <utility>
#include <vector>

namespace ark::es2panda::checker {

IntersectionType::IntersectionType(GlobalTypeContext const &types, ArenaVector<Type *> &&constituents)
    : Type(types, TypeFlag::INTERSECTION), constituents_(std::move(constituents))
{
    for (auto *type : constituents_) {
        CheckDomain(type);
    }
}

void IntersectionType::Iterate(TypeTraverser const &visitor) const
{
    for (auto *type : constituents_) {
        visitor(type);
    }
}

Type *IntersectionType::Substitute(TypeRelation *relation, Substitution const *substitution)
{
    std::vector<Type *> values;
    values.reserve(constituents_.size());
    bool changed = false;
    for (auto *type : constituents_) {
        auto *value = type->Substitute(relation, substitution);
        values.push_back(value);
        changed = changed || value != type;
    }
    return changed ? CreateIntersectionType(relation->GetChecker(), std::move(values)) : this;
}

}  // namespace ark::es2panda::checker
