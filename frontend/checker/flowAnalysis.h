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

// Check the inputs to all reachable targets. A visitor returning true proves
// the path, false refutes it, and nullopt continues towards the entry.
// Mark predecessors on arrival: a target can itself occur on a loop backedge.
template <class Allowed, class Visit>
bool AllPathsTo(ControlFlowGraph const &graph, FlowPoint entry, std::vector<FlowPoint> work, Allowed allowed,
                Visit visit)
{
    if (work.empty()) {
        return false;
    }
    auto const &predecessors = graph.Predecessors();
    auto const &nodes = graph.Nodes();
    std::vector<bool> visited(nodes.size());
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        if (point == entry) {
            return false;
        }
        for (auto prior : predecessors[point]) {
            if (visited[prior] || !allowed(prior, point)) {
                continue;
            }
            visited[prior] = true;
            auto result = visit(prior, nodes[prior]);
            if (!result.has_value()) {
                work.push_back(prior);
            } else if (!*result) {
                return false;
            }
        }
    }
    return true;
}

// Each analysis supplies a convergent domain and the effect of executing a
// point. An absent input has no incoming execution. Reverse postorder keeps
// a changing loop header ahead of later regions in the worklist.
template <class State, class Transfer, class Join>
std::vector<std::optional<State>> SolveForward(ControlFlowGraph const &graph, FlowPoint entry, State initial,
                                               Transfer transfer, Join join,
                                               ControlFlowGraph::EdgeFilter const &allowed = {},
                                               FlowPoint first = 0, std::optional<FlowPoint> last = std::nullopt)
{
    auto const &nodes = graph.Nodes();
    auto const limit = last.value_or(nodes.size() - 1U);
    auto const count = limit - first + 1U;
    auto const begin = entry - first;
    auto traversed = [&](FlowPoint from, FlowPoint to) {
        return to >= first && to <= limit && (!allowed || allowed(from, to));
    };
    std::vector<size_t> rank(count, count);
    std::vector<std::pair<size_t, size_t>> stack {{begin, nodes[entry].successors.size()}};
    rank[begin] = 0;
    size_t nextRank = count;
    while (!stack.empty()) {
        auto &[index, remaining] = stack.back();
        if (remaining == 0) {
            rank[index] = --nextRank;
            stack.pop_back();
            continue;
        }
        auto point = first + index;
        auto successor = nodes[point].successors[--remaining];
        if (!traversed(point, successor)) {
            continue;
        }
        auto next = successor - first;
        if (rank[next] == count) {
            rank[next] = 0;
            stack.emplace_back(next, nodes[successor].successors.size());
        }
    }

    std::vector<std::optional<State>> inputs(count);
    inputs[begin] = std::move(initial);
    auto compare = [&rank](size_t left, size_t right) { return rank[left] > rank[right]; };
    std::priority_queue<size_t, std::vector<size_t>, decltype(compare)> work(compare);
    std::vector<bool> queued(count);
    work.push(begin);
    queued[begin] = true;
    while (!work.empty()) {
        auto index = work.top();
        work.pop();
        queued[index] = false;
        auto point = first + index;
        auto output = *inputs[index];
        transfer(point, output);
        for (auto successor : nodes[point].successors) {
            if (!traversed(point, successor)) {
                continue;
            }
            auto next = successor - first;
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
