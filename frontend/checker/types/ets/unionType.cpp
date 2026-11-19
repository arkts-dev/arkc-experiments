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

#include "unionType.h"
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {

UnionType::UnionType(const GlobalTypeContext &types, ArenaVector<Type *> &&constituentTypes, Type *normalizedType)
    : Type(types, TypeFlag::UNION),
      constituentTypes_(std::move(constituentTypes)),
      normalizedType_(normalizedType == nullptr ? this : normalizedType)
{
    CheckDomain(normalizedType);
    for (auto *type : constituentTypes_) {
        CheckDomain(type);
    }
}

Type *UnionType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    std::vector<Type *> substitutedConstituents;
    for (auto *ctype : constituentTypes_) {
        substitutedConstituents.emplace_back(ctype->Substitute(relation, substitution));
    }
    return checker::CreateUnionType(checker, std::move(substitutedConstituents));
}

void UnionType::Iterate(const TypeTraverser &func) const
{
    for (auto const *type : ConstituentTypes()) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
