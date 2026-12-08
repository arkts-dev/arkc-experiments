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
#include "checker/semanticAnalyzer.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static void CollectWrites(ir::AstNode const *node, AssignedVariables &variables, bool &hasAwait)
{
    if (node == nullptr) {
        return;
    }
    if (node->IsAwaitExpression()) {
        hasAwait = true;
    } else if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier()) && node->Variable() != nullptr) {
        variables.insert(node->Variable());
    }
    node->Iterate([&](ir::AstNode *child) { CollectWrites(child, variables, hasAwait); });
}

AssignedVariables FlowState::GetReassignedVariablesInNode(const ir::AstNode *node) const
{
    AssignedVariables variables;
    bool hasAwait = false;
    CollectWrites(node, variables, hasAwait);
    if (!hasAwait) {
        return variables;
    }
    // LEGACY summary: explicit writes in nested bodies are included too. The
    // structured condition computers still consume this conservative
    // inventory rather than a shared execution state. Suspension must be in
    // that inventory, otherwise they can resurrect a pre-suspension guard.
    auto *root = node->IsScriptFunction() ? node->AsScriptFunction()->Body() : node;
    auto *function = root != nullptr ? util::Helpers::GetContainingFunction(root) : nullptr;
    auto *body = function != nullptr ? CheckedOperations::BoundBody(parent_, function) : nullptr;
    std::optional<ControlFlowGraph> region;
    auto *graph = body;
    if (graph == nullptr || root != function->Body()) {
        region.emplace(root);
        graph = &*region;
    }
    bool suspended = false;
    for (FlowPoint point = 0; point < graph->Nodes().size(); ++point) {
        if (graph->Nodes()[point].operation == FlowOperation::SUSPEND && graph->IsReachable(point)) {
            suspended = true;
            break;
        }
    }
    if (suspended) {
        AssignedVariables candidates;
        for (auto const &[variable, type] : smartCasts_) {
            (void)type;
            candidates.insert(variable);
        }
        if (function != nullptr && function->HasBody()) {
            std::optional<ControlFlowGraph> detachedBody;
            if (body == nullptr) {
                if (root == function->Body()) {
                    body = graph;
                } else {
                    detachedBody.emplace(function->Body());
                    body = &*detachedBody;
                }
            }
            for (auto const &point : body->Nodes()) {
                if (point.operation == FlowOperation::READ && point.source->IsIdentifier()) {
                    candidates.insert(point.source->AsIdentifier()->Variable());
                }
            }
        }
        for (auto *variable : candidates) {
            if (HasLocalStorage(variable) && variable->TsType() != nullptr &&
                !parent_->Relation()->IsSubtypeOf(
                    CheckedOperations::ExternalReplacementType(parent_, variable, function),
                    parent_->GlobalNeverType())) {
                variables.insert(variable);
            }
        }
    }
    return variables;
}

FlowState::FlowState(Checker *checker) : parent_(checker), smartCasts_(parent_->Allocator()->Adapter()) {}

void FlowState::SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    // Immutable initialized copies denote the same value at this point.
    auto *binding = GetRefinementOrigin(*this, variable);
    if (CanRefineVariable(binding)) {
        smartCasts_.insert_or_assign(binding, smartType);
    }
}

void FlowState::RefineByPredicate(varbinder::Variable const *variable, Type *type)
{
    ES2PANDA_ASSERT(variable != nullptr);
    if (type == nullptr) {
        return;
    }
    auto *binding = GetRefinementOrigin(*this, variable);
    if (!HasLocalStorage(binding)) {
        return;
    }
    if (binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) &&
        !CheckedOperations::AllWritesPreserveType(parent_, binding, type)) {
        return;
    }
    // Facts retain immutable set expressions. Normalization belongs to a read;
    // recording membership need not prove a distinct normal form first.
    if (binding->TsType() == type) {
        smartCasts_.erase(binding);
    } else {
        smartCasts_.insert_or_assign(binding, type);
    }
}

FlowFacts FlowState::SaveFlowFacts() const
{
    FlowFacts facts {};

    if (!smartCasts_.empty()) {
        facts.types.reserve(smartCasts_.size());

        for (auto const [variable, type] : smartCasts_) {
            facts.types.emplace_back(variable, type);
        }
    }

    facts.conditions = conditions_;
    facts.aliases = aliases_;
    facts.reachable = normalPathReachable_;
    return facts;
}

void FlowState::RestoreFlowFacts(FlowFacts const &other)
{
    normalPathReachable_ = other.reachable;
    conditions_ = other.conditions;
    aliases_ = other.aliases;
    if (other.types.empty()) {
        smartCasts_.clear();
        return;
    }
    std::unordered_map<varbinder::Variable const *, checker::Type *> restored;
    restored.reserve(other.types.size());
    // Preserve the first value if a snapshot contains a repeated variable.
    for (auto [variable, type] : other.types) {
        restored.emplace(variable, type);
    }

    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        if (auto saved = restored.find(it->first); saved != restored.end()) {
            it->second = saved->second;
            restored.erase(saved);
            ++it;
        } else {
            it = smartCasts_.erase(it);
        }
    }
    smartCasts_.insert(restored.begin(), restored.end());
}

static ConditionAlias const *CommonAliases(ConditionAlias const *left, ConditionAlias const *right)
{
    while (left != right) {
        if (left != nullptr && (right == nullptr || left->depth >= right->depth)) {
            left = left->previous;
        } else {
            right = right->previous;
        }
    }
    return left;
}

void FlowState::JoinFlowFacts(FlowFacts const &other)
{
    aliases_ = CommonAliases(aliases_, other.aliases);
    conditions_.erase(std::remove_if(conditions_.begin(), conditions_.end(),
                                     [&](auto const &condition) {
                                         return std::find(other.conditions.begin(), other.conditions.end(),
                                                          condition) == other.conditions.end();
                                     }),
                      conditions_.end());
    std::unordered_map<varbinder::Variable const *, Type *> incoming;
    incoming.reserve(other.types.size());
    for (auto const &[variable, type] : other.types) {
        incoming.emplace(variable, type);
    }
    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        auto candidate = incoming.find(it->first);
        if (candidate == incoming.end()) {
            it = smartCasts_.erase(it);
            continue;
        }
        ES2PANDA_ASSERT(it->second != nullptr && candidate->second != nullptr);
        if (it->second != candidate->second) {
            auto *joined = CreateUnionType(parent_, {it->second, candidate->second});
            if (it->first->TsType() == joined) {
                it = smartCasts_.erase(it);
                continue;
            }
            it->second = joined;
        }
        ++it;
    }
}

checker::Type *FlowState::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = smartCasts_.find(GetRefinementOrigin(*this, variable));
    return it == smartCasts_.end() ? nullptr : it->second;
}

void FlowState::ApplyTransfer(FlowTransfer const &transfer)
{
    ES2PANDA_ASSERT(&parent_->Analyzer().State() == this);
    RestoreFlowFacts(transfer.facts);
    // LEGACY saved Boolean aliases still use the observation solver. Direct
    // predicate bounds were already applied to the values on this path.
    for (auto const &guard : transfer.guards) {
        ApplyConditionObservation(parent_, guard.expression, guard.value);
    }
}

}  // namespace ark::es2panda::checker
