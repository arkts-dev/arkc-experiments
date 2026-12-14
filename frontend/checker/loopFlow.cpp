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
#include <iterator>
#include <optional>
#include <utility>

namespace ark::es2panda::checker {

LoopFlow::LoopFlow(Checker *checker, ir::LoopStatement const &loop)
    : checker_(checker), loop_(loop), operations_(checker, loop)
{
    if (!operations_.entry_.reachable) {
        return;
    }
    graph_ = CheckedOperations::BoundBody(checker, util::Helpers::GetContainingFunction(&loop));
    auto header = graph_ != nullptr ? graph_->FindPoint(&loop, FlowOperation::LOOP_HEADER) : std::nullopt;
    if (!header.has_value()) {
        // A generated loop outside the bound body owns a standalone graph.
        graph_ = &operations_.BoundGraph();
        header = graph_->FindPoint(&loop, FlowOperation::LOOP_HEADER);
    }
    ES2PANDA_ASSERT(header.has_value());
    header_ = *header;
    if (operations_.entry_.types.empty()) {
        return;
    }
    AssignedVariables variables;
    for (auto const &fact : operations_.entry_.types) {
        variables.insert(fact.first);
    }
    headerTypes_ = operations_.Prepare(*graph_, header_, variables);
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
    auto entry = operations_.entry_;
    if (operation != FlowOperation::LOOP_EXIT) {
        // Check the next source operation using header types that were
        // established independently of its overload choices.
        entry.types = headerTypes_;
    }
    auto const &nodes = graph_->Nodes();
    std::vector<FlowPoint> exits;
    for (auto point : graph_->PointsFor(&loop_)) {
        if (nodes[point].operation == operation) {
            exits.push_back(point);
        }
    }
    auto transfer = FlowTypes::Transfer(checker_, *graph_, header_, loop_, std::move(exits), std::move(entry));
    if (operation == FlowOperation::LOOP_BODY && !transfer.reachable) {
        return false;
    }
    if (operation == FlowOperation::LOOP_EXIT) {
        auto &types = transfer.types;
        for (auto fact = types.begin(); fact != types.end();) {
            auto *scope = fact->first->GetScope();
            fact = scope != nullptr && ir::IsInSubtree(scope->Node(), &loop_) ? types.erase(fact) : std::next(fact);
        }
    }
    state.RestoreFlowFacts(std::move(transfer));
    return state.HasNormalContinuation();
}

}  // namespace ark::es2panda::checker
