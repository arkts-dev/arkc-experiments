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

#ifndef ES2PANDA_CHECKER_FLOW_TYPES_H
#define ES2PANDA_CHECKER_FLOW_TYPES_H

#include "checker/controlFlow.h"

#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class AwaitExpression;
class Expression;
}

namespace ark::es2panda::checker {
struct FlowFacts;
struct FlowTransfer;
class FlowTypes;

bool HasLocalStorage(varbinder::Variable const *variable);
bool CanRefineVariable(varbinder::Variable const *variable);

// Conditions that hold on every incoming path. A write to any input kills a
// condition before it can reach a later read or an exception handler.
class FlowConditions final {
public:
    struct Guard {
        ir::Expression const *expression;
        bool value;
        std::unordered_set<varbinder::Variable const *> inputs;
    };

    FlowConditions(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts,
                   FlowTypes const *values = nullptr, ControlFlowGraph::EdgeFilter const &allowed = {});
    std::vector<Guard const *> CommonAt(std::vector<FlowPoint> const &points) const;
    bool ContradictsLocalTest(Checker *checker, FlowPoint point, ir::Expression const *expression, bool value) const;

private:
    std::vector<Guard> observations_;
    std::vector<std::optional<std::vector<size_t>>> conditions_;
};

// Value types reaching a graph point. Stores supply the type after conversion
// and predicate edges restrict the value they tested. A copy carries a type
// bound. Runtime equality requires separate evidence.
class FlowTypes final {
public:
    FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts,
              std::vector<Type const *> const *stores = nullptr, ControlFlowGraph::BranchFilter const &possible = {},
              ControlFlowGraph::PointFilter const &within = {}, ControlFlowGraph::EdgeFilter const *allowed = nullptr);
    Type *At(FlowPoint point, varbinder::Variable const *variable) const;
    FlowTransfer TransferTo(std::vector<FlowPoint> exits, FlowFacts facts) const;
    static FlowTransfer Transfer(Checker *checker, ControlFlowGraph const &graph, FlowPoint exit, FlowFacts facts,
                                 ControlFlowGraph::BranchFilter const &possible = {});
    static void ApplySuspension(Checker *checker, ir::AwaitExpression const *source);

    varbinder::Variable const *TypeInputAt(FlowPoint point) const
    {
        auto found = typeInputs_.find(point);
        return found == typeInputs_.end() ? nullptr : found->second;
    }

    bool IsReachable(FlowPoint point) const
    {
        return reachable_[point];
    }

private:
    friend class CheckedOperations;
    friend class FlowConditions;
    friend class LoopFlow;

    Type *EntryType(varbinder::Variable const *variable) const;
    Type *TypeBoundAt(FlowPoint point, varbinder::Variable const *variable) const;

    Checker *const checker_;
    ControlFlowGraph const &graph_;
    FlowPoint const entry_;
    std::vector<Type const *> const *const stores_;
    ControlFlowGraph::EdgeFilter const *const allowed_;
    std::unordered_map<varbinder::Variable const *, Type *> entryTypes_;
    std::vector<FlowPoint> points_;
    std::vector<bool> reachable_;
    std::unordered_map<FlowPoint, varbinder::Variable const *> typeInputs_;
    std::unordered_map<FlowPoint, std::vector<std::pair<varbinder::Variable const *, Type *>>> typeBounds_;
    std::unordered_set<varbinder::Variable const *> needsQuery_;
    std::unordered_set<varbinder::Variable const *> replacements_;
};
}  // namespace ark::es2panda::checker

#endif
