/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/controlFlow.h"
#include "checker/flowTypes.h"
#include "checker/loopFlow.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/statements/loopStatement.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <optional>

namespace ark::es2panda::checker {

LoopFlow::LoopFlow(Checker *checker, ir::LoopStatement const &loop)
    : checker_(checker), loop_(loop), operations_(checker, loop)
{
    if (operations_.entry_.types.empty()) {
        return;
    }
    auto *graph = CheckedOperations::BoundBody(checker, util::Helpers::GetContainingFunction(&loop));
    auto header = graph != nullptr ? graph->FindPoint(&loop, FlowOperation::LOOP_HEADER) : std::nullopt;
    std::optional<ControlFlowGraph> region;
    if (!header.has_value()) {
        // LEGACY trailing-block resolution can introduce a loop after the
        // enclosing body was indexed in its original syntax.
        graph = &region.emplace(&loop);
        header = graph->FindPoint(&loop, FlowOperation::LOOP_HEADER);
    }
    ES2PANDA_ASSERT(header.has_value());
    AssignedVariables variables;
    for (auto const &fact : operations_.entry_.types) {
        variables.insert(fact.first);
    }
    headerTypes_ = operations_.Prepare(*graph, *header, variables);
    auto &state = checker_->Analyzer().State();
    for (auto const &[variable, type] : headerTypes_) {
        if (checker_->Relation()->IsIdenticalTo(type, variable->TsType())) {
            state.RemoveSmartCast(variable);
        } else {
            state.SetSmartCast(variable, type);
        }
    }
}

bool LoopFlow::Enter(FlowOperation operation) const
{
    auto &state = checker_->Analyzer().State();
    if (!operations_.entry_.reachable) {
        state.RestoreFlowFacts(FlowFacts::Unreachable());
        return false;
    }
    auto const *graph = CheckedOperations::CurrentBodyGraph(checker_, util::Helpers::GetContainingFunction(&loop_));
    auto header = graph != nullptr ? graph->FindPoint(&loop_, FlowOperation::LOOP_HEADER) : std::nullopt;
    std::optional<ControlFlowGraph> region;
    ControlFlowGraph::EdgeFilter enabled;
    if (header.has_value()) {
        enabled = graph->CheckedEdges(checker_, &loop_, *header);
    } else {
        // LEGACY source rewriting may replace a loop after the bound graph was built.
        graph = &region.emplace(checker_, &loop_);
        header = graph->FindPoint(&loop_, FlowOperation::LOOP_HEADER);
    }
    ES2PANDA_ASSERT(header.has_value());
    auto within = [this](ControlFlowGraph::Node const &node) {
        return ir::IsInSubtree(node.source, &loop_);
    };
    auto entry = operations_.entry_;
    if (operation == FlowOperation::LOOP_TAIL) {
        // This expression is about to be checked. Earlier iterations enter the
        // body with the closed header types, independent of its own result.
        entry.types = headerTypes_;
    }
    auto const &nodes = graph->Nodes();
    ControlFlowGraph::EdgeFilter traverse = [&](FlowPoint from, FlowPoint to) {
        return !(nodes[from].source == &loop_ && nodes[from].operation == operation) &&
               (!enabled || enabled(from, to));
    };
    std::vector<FlowPoint> exits;
    for (auto point : graph->PointsFor(&loop_)) {
        if (nodes[point].operation == operation) {
            exits.push_back(point);
        }
    }
    auto transfer = FlowTypes::Transfer(checker_, *graph, *header, std::move(exits), std::move(entry), within, traverse);
    if (operation == FlowOperation::LOOP_EXIT) {
        auto &types = transfer.facts.types;
        types.erase(std::remove_if(types.begin(), types.end(), [&](auto const &fact) {
                        auto *scope = fact.first->GetScope();
                        return scope != nullptr && ir::IsInSubtree(scope->Node(), &loop_);
                    }), types.end());
    }
    state.ApplyTransfer(transfer);
    return state.HasNormalContinuation();
}

}  // namespace ark::es2panda::checker
