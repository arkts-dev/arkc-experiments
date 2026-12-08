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

#include "checker/conditionFacts.h"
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
        AssignedVariables inputs;
        AssignedVariables dependencies;

        bool DependsOn(AssignedVariables const &variables) const;
    };

    FlowConditions(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                   FlowTypes const *values = nullptr, ControlFlowGraph::EdgeFilter const &allowed = {},
                   std::vector<FlowPoint> const *points = nullptr, ConditionAlias const *initializers = nullptr);
    std::vector<Guard const *> CommonAt(std::vector<FlowPoint> const &points) const;
    bool ContradictsLocalTest(Checker *checker, FlowPoint point, ir::Expression const *expression, bool value) const;

private:
    FlowPoint first_ {0};
    std::vector<Guard> observations_;
    std::vector<std::optional<std::vector<size_t>>> conditions_;
    std::vector<size_t> const *InputAt(FlowPoint point) const;
};

// Value types reaching a graph point. Stores supply the type after conversion
// and predicate edges restrict the value they tested. A copy carries a type
// bound. Runtime equality requires separate evidence.
class FlowTypes final {
public:
    static FlowTransfer Transfer(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                 ir::AstNode const &scope, std::vector<FlowPoint> exits, FlowFacts facts);
    static std::vector<FlowTransfer> TransferEach(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                                  ir::AstNode const &scope, std::vector<FlowPoint> const &exits,
                                                  FlowFacts const &facts);
    static bool MayReplaceLocal(Checker *checker, ir::Expression const *expression,
                                 varbinder::Variable const *binding, ControlFlowGraph const *graph = nullptr);
    static void ApplySuspension(Checker *checker, ir::AwaitExpression const *source);

private:
    friend class CheckedOperations;
    friend class FlowConditions;

    using StoreTypes = std::unordered_map<FlowPoint, Type const *>;
    FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, StoreTypes const *stores,
              ir::AstNode const &scope, std::vector<FlowPoint> const &exits = {},
              ControlFlowGraph::EdgeFilter allowed = {}, std::vector<FlowPoint> points = {});
    static FlowTypes CheckedRegion(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                   ir::AstNode const &scope, std::vector<FlowPoint> const &exits);
    static void Project(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, ir::AstNode const &scope,
                        std::vector<FlowPoint> const &exits, FlowFacts facts, Span<FlowTransfer> results);
    Type *At(FlowPoint point, varbinder::Variable const *variable) const;
    void ReachingTypes(Span<FlowPoint const> points, varbinder::Variable const *variable, Span<Type *> types) const;
    void PublishCover(FlowFacts &facts, varbinder::Variable const *variable, Type *cover) const;
    void CollectOperations(FlowFacts const &facts);
    void RecordOperationBounds(FlowPoint point);
    void RecordBound(FlowPoint point, varbinder::Variable const *variable, Type *type);
    void KeepPathsTo(std::vector<FlowPoint> const &exits, bool commonGuards = true);

    varbinder::Variable const *TypeInputAt(FlowPoint point) const
    {
        auto found = typeInputs_.find(point);
        return found == typeInputs_.end() ? nullptr : found->second;
    }

    bool IsReachable(FlowPoint point) const
    {
        return reachable_[point];
    }

    Type *EntryType(varbinder::Variable const *variable) const;
    Type *TypeBoundAt(FlowPoint point, varbinder::Variable const *variable) const;

    Checker *const checker_;
    ControlFlowGraph const &graph_;
    FlowPoint const entry_;
    StoreTypes const *const stores_;
    ControlFlowGraph::EdgeFilter const allowed_;
    std::unordered_map<varbinder::Variable const *, Type *> entryTypes_;
    std::unordered_map<varbinder::Variable const *, varbinder::Variable const *> aliases_;
    std::vector<FlowPoint> points_;
    std::vector<bool> reachable_;
    std::vector<bool> candidateObservations_;
    std::unordered_map<FlowPoint, varbinder::Variable const *> typeInputs_;
    std::unordered_map<FlowPoint, std::vector<std::pair<varbinder::Variable const *, Type *>>> typeBounds_;
    std::unordered_set<varbinder::Variable const *> needsQuery_;
    std::unordered_set<varbinder::Variable const *> testedCaptures_;
};
}  // namespace ark::es2panda::checker

#endif
