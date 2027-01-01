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
class ScriptFunction;
}  // namespace ark::es2panda::ir
namespace ark::es2panda::varbinder {
class Variable;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::checker {

class Type;
class Checker;
struct ConditionInputs;
struct StringExclusions;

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

    struct Condition {
        ConditionObservation guard;
        std::shared_ptr<StringExclusions const> exclusions {};
    };

    static FlowFacts Unreachable()
    {
        return {{}, {}, false};
    }

    Type *GetType(Checker *checker, varbinder::Variable const *variable) const noexcept;
    void Refine(Checker *checker, varbinder::Variable const *variable, Type *type);

    Types types;
    // Only predicates of stable source values may enter this path environment.
    std::vector<Condition> conditions;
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


    // Scope cleanup erases this binding's entry, never an outer alias origin.
    void RemoveSmartCast(varbinder::Variable const *const variable) noexcept
    {
        facts_.types.erase(variable);
    }

    void SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept;
    void RefineByPredicate(varbinder::Variable const *variable, ir::AstNode const *source, Type *type);

    [[nodiscard]] checker::Type *GetSmartCast(varbinder::Variable const *const variable) const noexcept;
    [[nodiscard]] checker::Type *GetSmartCast(ir::Expression const *read) const;
    [[nodiscard]] FlowState ForkForTrial() const;
    [[nodiscard]] FlowFacts const &Facts() const
    {
        return facts_;
    }

    void RestoreFlowFacts(FlowFacts facts)
    {
        facts_ = std::move(facts);
    }
    void JoinFacts(FlowFacts facts);

    bool HasNormalContinuation() const noexcept
    {
        return facts_.reachable;
    }

    void EndPath() noexcept
    {
        facts_.reachable = false;
    }

private:
    friend class CheckedOperations;
    friend class SemanticAnalyzer;

    Checker *parent_;
    FlowFacts facts_;
    mutable std::shared_ptr<ConditionInputs> conditionInputs_;
    friend varbinder::Variable const *GetRefinementOrigin(Checker *checker, varbinder::Variable const *variable);
    friend void RefineConditions(Checker *checker, ir::ScriptFunction const *function, FlowFacts &facts,
                                 Span<ConditionObservation const> observations);
    friend void RecordConditionValue(Checker *checker, ir::Expression *expression);
    friend void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
    bool diagnosticOnly_ {false};
};

}  // namespace ark::es2panda::checker

#endif
