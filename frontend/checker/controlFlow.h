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

#ifndef ES2PANDA_CHECKER_CONTROL_FLOW_H
#define ES2PANDA_CHECKER_CONTROL_FLOW_H

#include "libarkbase/utils/span.h"

#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <memory_resource>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <variant>
#include <vector>

namespace ark::es2panda::ir {
class AstNode;
class Expression;
class Identifier;
class ScriptFunction;
}
namespace ark::es2panda::varbinder {
class Variable;
}

namespace ark::es2panda::checker {
class Checker;
class ControlFlowBuilder;
class ControlFlowGraphs;
class SemanticAnalyzer;
class Type;

// Validates an ordinary check's completed storage conversion. This does not
// certify the lifetime of the metadata or the stability of a later read.
Type const *GetCompletedStoreType(Checker *checker, Type const *stored, varbinder::Variable const *variable);

// A checked value type may also serve diagnostic recovery. Normal completion
// depends on the operation evaluated to produce the value.
bool CanCompleteNormally(Checker const *checker, ir::Expression const *expression, Type const *type);

enum class FlowOperation {
    NONE,
    BRANCH,
    STATEMENT,
    STATEMENT_EXIT,
    DECLARATION,
    DEFAULT_INITIALIZATION,
    READ,
    WRITE,
    UNKNOWN_WRITE,
    SUSPEND,
    FUNCTION,
    CLASS,
    CONDITION_TRUE,
    CONDITION_FALSE,
    NULLISH,
    NON_NULLISH,
    TYPE_CAST,
    SWITCH_DISPATCH,
    CASE_MATCH,
    CASE_MISS,
    CASE_BODY,
    CASE_END,
    RETURN_EXIT,
    CATCH_DISPATCH,
    FINALLY_ENTRY,
    FINALLY_EXIT,
    LOOP_HEADER,
    LOOP_BODY,
    LOOP_TAIL,
    LOOP_EXIT
};

using FlowPoint = size_t;

// Graph edges express execution. The checked-syntax constructor may use
// completed expression types. Unchecked diagnostic subtrees retain the bound
// graph's conservative edges. The bound-syntax constructor deliberately ignores
// all type metadata and retains every type-dependent continuation. Separate
// domains attach facts to program points without retyping syntax.
class ControlFlowGraph final {
public:
    using Points = std::pmr::vector<FlowPoint>;

    struct Node final {
        static constexpr std::uint32_t NO_CHECK = UINT32_MAX;

        FlowOperation const operation;
        // Index in branches_ for a BRANCH, otherwise the first conditional
        // edge. The outcome still depends on the current checker state.
        std::uint32_t checkIndex;
        ir::AstNode const *const source;
        Points successors;
        // Present only for a completed, checked storage conversion. Bound
        // syntax and possible writes supply no checked value evidence.
        Type const *storedType {nullptr};

        varbinder::Variable const *WrittenVariable() const;
        bool MayWrite(varbinder::Variable const *binding) const;
    };

    ControlFlowGraph(Checker *checker, ir::AstNode const *root);
    explicit ControlFlowGraph(ir::AstNode const *boundRoot);

    std::vector<Node> const &Nodes() const noexcept
    {
        return nodes_;
    }

    FlowPoint Entry() const noexcept
    {
        return entry_;
    }

    ir::ScriptFunction const *Function() const noexcept
    {
        return function_;
    }

    FlowPoint NormalExit() const noexcept
    {
        return NORMAL_EXIT;
    }

    FlowPoint ExceptionExit() const noexcept
    {
        return EXCEPTION_EXIT;
    }

    bool IsReachable(FlowPoint point) const noexcept
    {
        return reachable_[point];
    }

    bool IsReachable(ir::AstNode const *source, FlowOperation operation) const;
    std::unordered_set<FlowPoint> ReachableWithin(ir::AstNode const *root, FlowOperation entry) const;
    std::unordered_set<FlowPoint> ReachableWithin(ir::AstNode const *root, FlowPoint entry) const;
    std::optional<FlowPoint> FindPoint(ir::AstNode const *source, FlowOperation operation) const;
    Span<FlowPoint const> PointsFor(ir::AstNode const *source) const;
    Span<Points const> Predecessors() const;
    bool Assigns(varbinder::Variable const *variable) const;
    // An absent result means the source operation has no reachable occurrence.
    std::optional<std::unordered_set<varbinder::Variable const *>> AssignmentsAfter(
        ir::AstNode const *source, FlowOperation operation) const;
    bool MayWriteAfterCapture(ir::ScriptFunction const *function, varbinder::Variable const *variable) const;

    using BranchFilter = std::function<bool(ir::Expression const *, bool)>;
    using EdgeFilter = std::function<bool(FlowPoint, FlowPoint)>;

    struct Evaluation {
        FlowPoint entry;
        FlowPoint exit;
        std::optional<FlowPoint> otherExit;
    };
    Span<Evaluation const> EvaluationsOf(ir::AstNode const *source) const;
    // Isolated transfers supply their own input facts and stop at this
    // evaluation's exits. Copy-specific incoming facts use EvaluationsOf.
    std::optional<Evaluation> EvaluationOf(ir::AstNode const *source) const;

    std::vector<bool> CheckedReachability(Checker *checker, ir::AstNode const *root) const;
    EdgeFilter CheckedEdges(Checker *checker, ir::AstNode const *root, FlowPoint entry,
                            std::vector<FlowPoint> const &exits, std::vector<FlowPoint> &reachable) const;
    Type const *StoredTypeAt(Checker *checker, FlowPoint point) const;
    // An empty result also covers an incoming parameter or an unmodelled read.
    std::vector<FlowPoint> ReachingStores(ir::AstNode const *read, varbinder::Variable const *variable,
                                          varbinder::Variable const *preserved, BranchFilter const &possible) const;
    bool IsReadGuardedBy(ir::AstNode const *read, varbinder::Variable const *variable, ir::AstNode const *condition,
                         bool value) const;
    bool ReadsSameValue(ir::Expression const *left, ir::Expression const *right) const;

private:
    friend class ControlFlowBuilder;
    friend class ControlFlowGraphs;
    template <class Visit>
    bool BeforeRead(ir::AstNode const *read, Visit visit) const;
    using EdgeCondition = bool (*)(Checker *, ir::AstNode const *);
    using BranchResult = std::optional<bool> (*)(Checker *, ir::AstNode const *);
    struct CallArgumentBoundary {
        size_t nextArgument;
    };
    struct ConditionalEdge {
        FlowPoint from;
        FlowPoint to;
        std::variant<EdgeCondition, CallArgumentBoundary> condition;
    };
    struct Branch {
        FlowPoint point;
        FlowPoint whenTrue;
        FlowPoint whenFalse;
        BranchResult result;
    };
    void Complete(Checker *checker, ir::AstNode const *root);
    using Edges = std::unordered_map<FlowPoint, std::vector<FlowPoint>>;
    Edges DisabledEdges(Checker *checker, ir::AstNode const *root, std::optional<FlowPoint> entry = {},
                        std::vector<FlowPoint> const &exits = {}, std::vector<FlowPoint> *reachable = nullptr,
                        std::vector<std::pair<FlowPoint, FlowPoint>> *guardEdges = nullptr) const;
    static bool IsDisabled(Edges const &edges, FlowPoint from, FlowPoint to);
    std::vector<bool> Reachability(std::vector<FlowPoint> entries, EdgeFilter const &allowed = {}) const;
    std::vector<ConditionalEdge> conditionalEdges_;
    std::vector<Branch> branches_;
    std::vector<std::pair<FlowPoint, ir::AstNode const *>> storeSources_;
    // Independent source checks may start without the incoming guards that
    // made these edges impossible in the function's execution.
    std::vector<std::pair<FlowPoint, FlowPoint>> guardEdges_;
    // The small edge lists and source index live with this body. Keep
    // construction-only data separate so Complete can release it early.
    mutable std::pmr::monotonic_buffer_resource storage_ {512U};
    std::vector<Node> nodes_;
    std::vector<bool> reachable_;
    mutable std::pmr::vector<Points> predecessors_ {&storage_};
    mutable std::optional<std::unordered_set<varbinder::Variable const *>> assignedBindings_;
    std::pmr::unordered_map<ir::AstNode const *, Points> sourcePoints_ {&storage_};
    std::unordered_map<ir::AstNode const *, std::variant<Evaluation, std::vector<Evaluation>>> evaluations_;
    ir::ScriptFunction const *const function_;
    static constexpr FlowPoint NORMAL_EXIT = 0;
    static constexpr FlowPoint EXCEPTION_EXIT = 1;
    FlowPoint const entry_;
};

// Owned by one program check, shared by the analysis consumers. Never retained
// in Checker or the AST after lowerings start replacing the source control tree.
class ControlFlowGraphs final {
public:
    explicit ControlFlowGraphs(Checker *checker);
    ~ControlFlowGraphs();
    ControlFlowGraphs(ControlFlowGraphs const &) = delete;
    ControlFlowGraphs &operator=(ControlFlowGraphs const &) = delete;
    ControlFlowGraph const &For(ir::AstNode const *root);

private:
    friend class CheckedOperations;
    friend class SemanticAnalyzer;
    ControlFlowGraph const &Bound(ir::AstNode const *body);
    struct Body {
        std::unique_ptr<ControlFlowGraph> graph;
        bool complete {false};
    };

    Checker *const checker_;
    ControlFlowGraphs *const outer_;
    std::unordered_map<ir::AstNode const *, Body> bodies_;
};
}  // namespace ark::es2panda::checker

#endif
