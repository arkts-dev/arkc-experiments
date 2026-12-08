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
        for (auto const &[variable, type] : facts_.types) {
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

FlowState::FlowState(Checker *checker) : parent_(checker) {}

void FlowState::SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    // Immutable initialized copies denote the same value at this point.
    auto *binding = GetRefinementOrigin(*this, variable);
    if (CanRefineVariable(binding)) {
        facts_.types.insert_or_assign(binding, smartType);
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
        facts_.types.erase(binding);
    } else {
        facts_.types.insert_or_assign(binding, type);
    }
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

void FlowState::JoinTransfer(FlowTransfer transfer)
{
    if (!transfer.facts.reachable) {
        return;
    }
    auto other = std::move(facts_);
    ApplyTransfer(std::move(transfer));
    if (!other.reachable) {
        return;
    }
    facts_.aliases = CommonAliases(facts_.aliases, other.aliases);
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

checker::Type *FlowState::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = facts_.types.find(GetRefinementOrigin(*this, variable));
    return it == facts_.types.end() ? nullptr : it->second;
}

void FlowState::ApplyTransfer(FlowTransfer transfer)
{
    ES2PANDA_ASSERT(&parent_->Analyzer().State() == this);
    RestoreFlowFacts(std::move(transfer.facts));
    // LEGACY saved Boolean aliases still use the observation solver. Direct
    // predicate bounds were already applied to the values on this path.
    ApplyConditionObservations(parent_, Span<ConditionObservation const>(transfer.guards));
}

}  // namespace ark::es2panda::checker
