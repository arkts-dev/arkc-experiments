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

#include "checker/checkedOperations.h"
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/flowState.h"
#include "checker/flowTypes.h"
#include "checker/typeCreation.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <utility>

namespace ark::es2panda::checker {

FlowState::FlowState(Checker *checker) : parent_(checker) {}

void FlowState::SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    if (CanRefineVariable(variable)) {
        facts_.types.insert_or_assign(variable, smartType);
    }
}

void FlowFacts::Refine(Checker *checker, varbinder::Variable const *variable, Type *type)
{
    ES2PANDA_ASSERT(variable != nullptr);
    if (type == nullptr) {
        return;
    }
    auto *binding = GetRefinementOrigin(checker, variable);
    if (!CanRefineVariable(binding)) {
        return;
    }
    // Facts retain immutable set expressions. Normalization belongs to a read;
    // recording membership need not prove a distinct normal form first.
    if (binding->TsType() == type) {
        types.erase(binding);
    } else {
        types.insert_or_assign(binding, type);
    }
}

void FlowState::RefineByPredicate(varbinder::Variable const *variable, Type *type)
{
    facts_.Refine(parent_, variable, type);
}

void FlowState::ApplySuspension(ir::ScriptFunction const *function)
{
    if (!facts_.reachable || diagnosticOnly_) {
        return;
    }
    for (auto fact = facts_.types.begin(); fact != facts_.types.end();) {
        auto *binding = fact->first;
        if (!CanRefineVariable(binding) || binding->TsType() == nullptr ||
            CheckedOperations::MayBeReplaced(parent_, binding, function)) {
            fact = facts_.types.erase(fact);
        } else {
            ++fact;
        }
    }
    // Observations about unreplaced values remain valid at resumption.
}

void FlowState::JoinFacts(FlowFacts facts)
{
    if (!facts.reachable) {
        return;
    }
    auto other = std::exchange(facts_, std::move(facts));
    if (!other.reachable) {
        return;
    }
    auto &conditions = facts_.conditions;
    conditions.erase(std::remove_if(conditions.begin(), conditions.end(),
                                    [&](auto const &condition) {
                                        return std::find(other.conditions.begin(), other.conditions.end(),
                                                         condition) == other.conditions.end();
                                    }),
                     conditions.end());
    for (auto it = facts_.types.begin(); it != facts_.types.end();) {
        auto candidate = other.types.find(it->first);
        if (candidate == other.types.end()) {
            it = facts_.types.erase(it);
            continue;
        }
        ES2PANDA_ASSERT(it->second != nullptr && candidate->second != nullptr);
        if (it->second != candidate->second) {
            auto *joined = CreateUnionType(parent_, {it->second, candidate->second});
            if (it->first->TsType() == joined) {
                it = facts_.types.erase(it);
                continue;
            }
            it->second = joined;
        }
        ++it;
    }
}

Type *FlowFacts::GetType(Checker *checker, varbinder::Variable const *variable) const noexcept
{
    if (types.empty()) {
        return nullptr;
    }
    auto const it = types.find(GetRefinementOrigin(checker, variable));
    return it == types.end() ? nullptr : it->second;
}

Type *FlowState::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    return facts_.GetType(parent_, variable);
}

}  // namespace ark::es2panda::checker
