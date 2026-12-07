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

#ifndef ES2PANDA_CHECKER_FLOW_STATE_H
#define ES2PANDA_CHECKER_FLOW_STATE_H

#include "util/eheap.h"

#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class AstNode;
class LoopStatement;
class BreakStatement;
class ContinueStatement;
class Statement;
class TryStatement;
class Expression;
class Identifier;
class ReturnStatement;
}  // namespace ark::es2panda::ir
namespace ark::es2panda::varbinder {
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::checker {

class Type;
class Checker;
struct ConditionInputs;
struct ConditionAlias;

struct ConditionObservation final {
    ir::Expression const *expression;
    bool value;

    bool operator==(ConditionObservation const &other) const noexcept
    {
        return expression == other.expression && value == other.value;
    }
};

struct FlowFacts final {
    static FlowFacts Unreachable()
    {
        return {{}, {}, nullptr, false};
    }

    std::vector<std::pair<varbinder::Variable const *, checker::Type *>> types;
    // Only predicates of stable source values may enter this path environment.
    std::vector<ConditionObservation> conditions;
    ConditionAlias const *aliases {nullptr};
    // A snapshot can carry bindings for diagnostic-only checking even when
    // there is no executable normal predecessor.
    bool reachable {true};
};

using AssignedVariables = std::unordered_set<varbinder::Variable const *>;

class FlowState final {
public:
    explicit FlowState(Checker *checker);

    ~FlowState() = default;
    DEFAULT_COPY_SEMANTIC(FlowState);
    DEFAULT_MOVE_SEMANTIC(FlowState);

    void ClearFlowFacts() noexcept
    {
        smartCasts_.clear();
        conditions_.clear();
        aliases_ = nullptr;
    }

    // Scope cleanup erases this binding's entry, never an outer alias origin.
    void RemoveSmartCast(varbinder::Variable const *const variable) noexcept
    {
        smartCasts_.erase(variable);
    }

    void SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept;
    void RefineByPredicate(varbinder::Variable const *variable, Type *type);

    [[nodiscard]] checker::Type *GetSmartCast(varbinder::Variable const *const variable) const noexcept;
    [[nodiscard]] checker::Type *GetSmartCast(ir::Identifier const *read) const;
    [[nodiscard]] FlowState ForkForTrial() const;
    [[nodiscard]] FlowFacts SaveFlowFacts() const;
    void RestoreFlowFacts(FlowFacts const &other);
    void JoinFlowFacts(FlowFacts const &other);

    bool HasNormalContinuation() const noexcept
    {
        return normalPathReachable_;
    }

    void EndPath() noexcept
    {
        normalPathReachable_ = false;
    }

    // These are result-producing exits from executable visits in this body.
    // Diagnostic-only visits own a disposable copy of the context.
    std::vector<ir::ReturnStatement *> const &ReturnStatements() const noexcept
    {
        return returnStatements_;
    }
    void RecordReturn(ir::ReturnStatement *statement);

    AssignedVariables GetReassignedVariablesInNode(const ir::AstNode *node) const;

    void RecordJump(ir::BreakStatement const *statement);
    void RecordJump(ir::ContinueStatement const *statement);
    // Consume matching jump snapshots and restore their join with the optional
    // normal predecessor. The result reports whether any predecessor exists.
    bool JoinBreaks(ir::Statement const *target, std::optional<FlowFacts> normal);
    bool JoinContinues(ir::LoopStatement const *target, std::optional<FlowFacts> normal);
    void CompleteFinally(ir::TryStatement const *statement, std::optional<FlowFacts> normal, FlowFacts const &output,
                         AssignedVariables const &written);

private:
    friend class CheckedOperations;
    friend class SemanticAnalyzer;

    Checker *parent_;
    bool normalPathReachable_ {true};
    ArenaMap<varbinder::Variable const *, checker::Type *> smartCasts_;
    std::vector<ConditionObservation> conditions_;
    ConditionAlias const *aliases_ {nullptr};
    mutable std::shared_ptr<ConditionInputs> conditionInputs_;
    friend varbinder::Variable const *GetRefinementOrigin(FlowState const &state, varbinder::Variable const *variable);
    friend void RecordInitializedAlias(Checker *checker, varbinder::Variable const *variable,
                                       ir::Expression const *initializer);
    friend void ApplyConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    friend void RecordConditionValue(Checker *checker, ir::Expression *expression);
    friend void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    std::vector<varbinder::Variable const *> catchParams_;
    bool diagnosticOnly_ {false};

    struct JumpState {
        ir::Statement const *target;
        ir::Statement const *jump;
        FlowFacts facts;
    };
    std::unordered_map<ir::AstNode const *, Type const *> stores_;
    std::vector<JumpState> jumps_;
    std::vector<ir::ReturnStatement *> returnStatements_;

    void DiscardReturnsOverriddenByFinally(ir::TryStatement const *statement);
    void RecordJump(ir::Statement const *statement, ir::AstNode const *target);
    bool JoinJumps(ir::Statement const *target, bool isContinue, std::optional<FlowFacts> normal);
    FlowFacts TransferFinalizerFacts(FlowFacts const &input, FlowFacts const &output, AssignedVariables const &written);
};

}  // namespace ark::es2panda::checker

#endif
