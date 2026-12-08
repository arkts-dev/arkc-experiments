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

#include "libarkbase/macros.h"

#include <memory>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark {
template <class T>
class Span;
}

namespace ark::es2panda::ir {
class AstNode;
class Expression;
class Identifier;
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
    using Types = std::unordered_map<varbinder::Variable const *, Type *>;

    static FlowFacts Unreachable()
    {
        return {{}, {}, nullptr, false};
    }

    Types types;
    // Only predicates of stable source values may enter this path environment.
    std::vector<ConditionObservation> conditions;
    ConditionAlias const *aliases {nullptr};
    // A snapshot can carry bindings for diagnostic-only checking even when
    // there is no executable normal predecessor.
    bool reachable {true};
};

struct FlowTransfer final {
    FlowFacts facts;
    std::vector<ConditionObservation> guards;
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
        facts_.types.clear();
        facts_.conditions.clear();
        facts_.aliases = nullptr;
    }

    // Scope cleanup erases this binding's entry, never an outer alias origin.
    void RemoveSmartCast(varbinder::Variable const *const variable) noexcept
    {
        facts_.types.erase(variable);
    }

    void SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept;
    void RefineByPredicate(varbinder::Variable const *variable, Type *type);

    [[nodiscard]] checker::Type *GetSmartCast(varbinder::Variable const *const variable) const noexcept;
    [[nodiscard]] checker::Type *GetSmartCast(ir::Identifier const *read) const;
    [[nodiscard]] FlowState ForkForTrial() const;
    [[nodiscard]] FlowFacts SaveFlowFacts() const
    {
        return facts_;
    }

    void RestoreFlowFacts(FlowFacts facts)
    {
        facts_ = std::move(facts);
    }
    void JoinFlowFacts(FlowFacts const &other);
    void ApplyTransfer(FlowTransfer transfer);

    bool HasNormalContinuation() const noexcept
    {
        return facts_.reachable;
    }

    void EndPath() noexcept
    {
        facts_.reachable = false;
    }

    AssignedVariables GetReassignedVariablesInNode(const ir::AstNode *node) const;

private:
    friend class CheckedOperations;
    friend class SemanticAnalyzer;

    Checker *parent_;
    FlowFacts facts_;
    mutable std::shared_ptr<ConditionInputs> conditionInputs_;
    friend varbinder::Variable const *GetRefinementOrigin(FlowState const &state, varbinder::Variable const *variable);
    friend void RecordInitializedAlias(Checker *checker, varbinder::Variable const *variable,
                                       ir::Expression const *initializer);
    friend void ApplyConditionObservations(Checker *checker, Span<ConditionObservation const> observations);
    friend void RecordConditionValue(Checker *checker, ir::Expression *expression);
    friend void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    std::vector<varbinder::Variable const *> catchParams_;
    bool diagnosticOnly_ {false};

    std::unordered_map<ir::AstNode const *, Type const *> stores_;
};

}  // namespace ark::es2panda::checker

#endif
