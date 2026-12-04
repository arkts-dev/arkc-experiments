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

#include "checker/decisionDiagram.h"

#include <algorithm>

namespace ark::es2panda::checker {

DecisionDiagram::Formula DecisionDiagram::Make(size_t variable, Formula low, Formula high)
{
    if (low == high) {
        return low;
    }
    auto key = std::make_tuple(variable, low, high);
    if (auto it = nodesByKey_.find(key); it != nodesByKey_.end()) {
        return it->second;
    }
    auto result = nodes_.size();
    nodes_.push_back({variable, low, high});
    nodesByKey_.emplace(key, result);
    return result;
}

DecisionDiagram::Formula DecisionDiagram::AtMostOne(std::vector<Formula> const &atoms)
{
    Formula none = 1;
    Formula valid = 1;
    for (auto it = atoms.rbegin(); it != atoms.rend(); ++it) {
        auto variable = nodes_[*it].variable;
        valid = Make(variable, valid, none);
        none = Make(variable, none, 0);
    }
    return valid;
}

DecisionDiagram::Formula DecisionDiagram::Not(Formula value)
{
    if (value < 2U) {
        return 1U - value;
    }
    if (auto it = negations_.find(value); it != negations_.end()) {
        return it->second;
    }
    auto node = nodes_[value];
    auto low = Not(node.low);
    auto high = Not(node.high);
    auto result = Make(node.variable, low, high);
    negations_.emplace(value, result);
    return result;
}

DecisionDiagram::Formula DecisionDiagram::Apply(Formula first, Formula second, bool conjunction)
{
    if (first == second) {
        return first;
    }
    if (conjunction) {
        if (first == 0 || second == 0) {
            return 0;
        }
        if (first == 1) {
            return second;
        }
        if (second == 1) {
            return first;
        }
    } else {
        if (first == 1 || second == 1) {
            return 1;
        }
        if (first == 0) {
            return second;
        }
        if (second == 0) {
            return first;
        }
    }
    if (first > second) {
        std::swap(first, second);
    }
    auto key = std::make_tuple(first, second, conjunction);
    if (auto it = applications_.find(key); it != applications_.end()) {
        return it->second;
    }
    auto left = nodes_[first];
    auto right = nodes_[second];
    auto variable = std::min(left.variable, right.variable);
    auto low = Apply(left.variable == variable ? left.low : first, right.variable == variable ? right.low : second,
                     conjunction);
    auto high = Apply(left.variable == variable ? left.high : first, right.variable == variable ? right.high : second,
                      conjunction);
    auto result = Make(variable, low, high);
    applications_.emplace(key, result);
    return result;
}

// A variable has a forced value if every path to true visits it and takes
// the same branch. An edge that skips the variable permits either value.
// Record each skipped interval once, then scan variables in diagram order.
std::vector<int8_t> DecisionDiagram::ForcedValues(Formula value, size_t variableCount) const
{
    std::vector<int8_t> values(variableCount);
    if (value < 2) {
        return values;
    }
    std::vector<size_t> skipped(variableCount + 1);
    std::vector<bool> visited(nodes_.size());
    std::vector<Formula> work {value};
    skipped[0] = nodes_[value].variable;
    while (!work.empty()) {
        auto id = work.back();
        work.pop_back();
        if (visited[id]) {
            continue;
        }
        visited[id] = true;
        auto const &node = nodes_[id];
        for (auto high : {false, true}) {
            auto child = high ? node.high : node.low;
            if (child == 0) {
                continue;
            }
            values[node.variable] |= high ? 2 : 1;
            auto next = child == 1 ? variableCount : nodes_[child].variable;
            auto &end = skipped[node.variable + 1];
            end = std::max(end, next);
            if (child != 1) {
                work.push_back(child);
            }
        }
    }
    size_t end = 0;
    for (size_t i = 0; i < variableCount; ++i) {
        end = std::max(end, skipped[i]);
        values[i] = i < end || values[i] == 3 ? 0 : values[i] == 1 ? -1 : 1;
    }
    return values;
}

}  // namespace ark::es2panda::checker
