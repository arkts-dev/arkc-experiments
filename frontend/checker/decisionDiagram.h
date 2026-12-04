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

#ifndef ES2PANDA_CHECKER_DECISION_DIAGRAM_H
#define ES2PANDA_CHECKER_DECISION_DIAGRAM_H

#include <cstddef>
#include <cstdint>
#include <limits>
#include <map>
#include <tuple>
#include <unordered_map>
#include <vector>

namespace ark::es2panda::checker {

// A reduced, ordered binary decision diagram. A formula is an index in this
// diagram. Zero and one denote false and true. Callers give atoms their order.
class DecisionDiagram final {
public:
    using Formula = size_t;
    struct Node {
        size_t variable;
        Formula low;
        Formula high;
    };

    Formula Atom(size_t variable)
    {
        return Make(variable, 0, 1);
    }
    // The distinct positive atoms are supplied in increasing variable order.
    Formula AtMostOne(std::vector<Formula> const &atoms);
    Formula Not(Formula value);
    Formula And(Formula first, Formula second)
    {
        return Apply(first, second, true);
    }
    Formula Or(Formula first, Formula second)
    {
        return Apply(first, second, false);
    }
    Formula Apply(Formula first, Formula second, bool conjunction);
    std::vector<int8_t> ForcedValues(Formula value, size_t variableCount) const;

    std::vector<Node> const &Nodes() const
    {
        return nodes_;
    }

private:
    Formula Make(size_t variable, Formula low, Formula high);
    static constexpr size_t TERMINAL = std::numeric_limits<size_t>::max();
    std::vector<Node> nodes_ {{TERMINAL, 0, 0}, {TERMINAL, 1, 1}};
    std::map<std::tuple<size_t, Formula, Formula>, Formula> nodesByKey_;
    std::map<std::tuple<Formula, Formula, bool>, Formula> applications_;
    std::unordered_map<Formula, Formula> negations_;
};

}  // namespace ark::es2panda::checker

#endif
