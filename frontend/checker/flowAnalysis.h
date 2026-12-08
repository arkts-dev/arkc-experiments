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

#ifndef ES2PANDA_CHECKER_FLOW_ANALYSIS_H
#define ES2PANDA_CHECKER_FLOW_ANALYSIS_H

#include "checker/controlFlow.h"

#include <optional>
#include <queue>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

// Each analysis supplies a convergent domain and the effect of executing a
// point. An absent input has no incoming execution. Reverse postorder keeps
// a changing loop header ahead of later regions in the worklist.
template <class State, class Transfer, class Join>
std::vector<std::optional<State>> SolveForward(ControlFlowGraph const &graph, FlowPoint entry, State initial,
                                               Transfer transfer, Join join, std::vector<bool> const &blocked = {},
                                               ControlFlowGraph::EdgeFilter const &allowed = {})
{
    auto const &nodes = graph.Nodes();
    auto connected = [&](auto from, auto to) {
        return (blocked.empty() || !blocked[to]) && (!allowed || allowed(from, to));
    };
    std::vector<size_t> rank(nodes.size(), nodes.size());
    std::vector<std::pair<FlowPoint, size_t>> stack {{entry, nodes[entry].successors.size()}};
    rank[entry] = 0;
    size_t nextRank = nodes.size();
    while (!stack.empty()) {
        auto &[point, remaining] = stack.back();
        if (remaining == 0) {
            rank[point] = --nextRank;
            stack.pop_back();
            continue;
        }
        auto next = nodes[point].successors[--remaining];
        if (rank[next] == nodes.size() && connected(point, next)) {
            rank[next] = 0;
            stack.emplace_back(next, nodes[next].successors.size());
        }
    }

    std::vector<std::optional<State>> inputs(nodes.size());
    inputs[entry] = std::move(initial);
    auto compare = [&rank](FlowPoint left, FlowPoint right) { return rank[left] > rank[right]; };
    std::priority_queue<FlowPoint, std::vector<FlowPoint>, decltype(compare)> work(compare);
    std::vector<bool> queued(nodes.size());
    work.push(entry);
    queued[entry] = true;
    while (!work.empty()) {
        auto point = work.top();
        work.pop();
        queued[point] = false;
        auto output = *inputs[point];
        transfer(point, output);
        for (auto next : nodes[point].successors) {
            if (!connected(point, next)) {
                continue;
            }
            auto merged = inputs[next].has_value() ? join(*inputs[next], output) : output;
            if (!inputs[next].has_value() || !(merged == *inputs[next])) {
                inputs[next] = std::move(merged);
                if (!queued[next]) {
                    queued[next] = true;
                    work.push(next);
                }
            }
        }
    }
    return inputs;
}

}  // namespace ark::es2panda::checker

#endif
