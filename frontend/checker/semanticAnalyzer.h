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

#ifndef ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H
#define ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H

#include "checker/flowState.h"
#include "checker/types/type.h"
#include "libarkbase/macros.h"

#include <functional>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class ForOfStatement;
}
namespace ark::es2panda::varbinder {
class Variable;
}
namespace ark::es2panda::checker {
class Checker;
class VerifiedType;
class Type;
class ArgumentInferenceScope;
class DiagnosticChecks;
class CheckedOperations;
class ControlFlowGraphs;

class SemanticAnalyzer final {
public:
    // Owns semantic dispatch; AST nodes carry syntax and checked metadata only.
    VerifiedType CheckNode(ir::AstNode *node);
    // The iterator source is checked separately; this operation validates and
    // publishes the type stored by each successful iteration binding.
    Type *CheckIterationBinding(ir::ForOfStatement *loop);
    // Check syntax without publishing execution facts or inferred return exits.
    // Nested function bodies still have their own executable entry.
    void CheckUnreachable(ir::AstNode *node);
    void CheckUnreachable(Span<ir::AstNode *const> nodes);
    // A discarded contextual source attempt owns none of its pending checks.
    bool DiscardUnreachableChecks(ir::AstNode const *owner);
    bool IsCheckingUnreachable() const;

    FlowState &State() noexcept
    {
        return *flow_;
    }

    // Contextual checking may defer admission of a type containing these local
    // inference parameters. This is never evidence for a type relation.
    bool ContainsInferenceParameter(Type const *type) const;
    bool DeferArgumentCheck(Type *source, Type *target, ir::Expression *value,
                            std::function<bool(Type *, Type *, ir::Expression *)> check);

    void Reset()
    {
        ES2PANDA_ASSERT(flow_ == &rootFlow_ && bodyGraphs_ == nullptr);
        rootFlow_ = FlowState(checker_);
    }

    explicit SemanticAnalyzer(Checker *checker) : checker_(checker), rootFlow_(checker) {}
    ~SemanticAnalyzer() = default;
    NO_COPY_SEMANTIC(SemanticAnalyzer);
    NO_MOVE_SEMANTIC(SemanticAnalyzer);

private:
    friend class ArgumentInferenceScope;
    friend class DiagnosticChecks;
    friend class CheckedOperations;
    friend class ControlFlowGraphs;
    friend class FlowScope;
    void CheckDiagnosticNow(ir::AstNode *node, bool warnAtEntry);
    DiagnosticChecks *diagnosticChecks_ {nullptr};
    ArgumentInferenceScope *argumentInference_ {nullptr};
    CheckedOperations *checkedOperations_ {nullptr};
    ControlFlowGraphs *bodyGraphs_ {nullptr};
    Checker *checker_;
    FlowState rootFlow_;
    FlowState *flow_ {&rootFlow_};
};

// Owns flow for a synchronous check. The active pointer is only for
// recursive dispatch; lexical ownership comes from the bound syntax.
class FlowScope final {
public:
    explicit FlowScope(SemanticAnalyzer &analyzer) : FlowScope(analyzer, FlowState(analyzer.checker_)) {}

    FlowScope(SemanticAnalyzer &analyzer, FlowState state)
        : analyzer_(analyzer), state_(std::move(state)), previous_(std::exchange(analyzer.flow_, &state_))
    {
    }

    ~FlowScope()
    {
        ES2PANDA_ASSERT(analyzer_.flow_ == &state_);
        analyzer_.flow_ = previous_;
    }

    NO_COPY_SEMANTIC(FlowScope);
    NO_MOVE_SEMANTIC(FlowScope);

private:
    SemanticAnalyzer &analyzer_;
    FlowState state_;
    FlowState *previous_;
};

// Only argument inference owns this provisional set; nested calls restore it.
// The call checker validates inferred arguments and bounds after substitution.
class ArgumentInferenceScope final {
public:
    // Conversion obligations belong to the attempted argument context.
    // Checking a different candidate must start with the original obligations.
    class Trial final {
    public:
        explicit Trial(SemanticAnalyzer &analyzer)
            : scope_(analyzer.argumentInference_), start_(scope_ != nullptr ? scope_->checks_.size() : 0U)
        {
        }
        ~Trial()
        {
            if (scope_ != nullptr) {
                ES2PANDA_ASSERT(scope_->checks_.size() >= start_);
                scope_->checks_.resize(start_);
            }
        }
        void Commit()
        {
            scope_ = nullptr;
        }
        NO_COPY_SEMANTIC(Trial);
        NO_MOVE_SEMANTIC(Trial);

    private:
        ArgumentInferenceScope *scope_;
        size_t const start_;
    };

    ArgumentInferenceScope(SemanticAnalyzer &analyzer, ArenaVector<Type *> const &parameters)
        : analyzer_(analyzer), parent_(analyzer.argumentInference_), parameters_(parameters)
    {
        analyzer_.argumentInference_ = this;
    }
    ~ArgumentInferenceScope()
    {
        analyzer_.argumentInference_ = parent_;
    }
    bool Check(Substitution const &substitution)
    {
        // A completed substitution discharges this call's constraints.
        // An enclosing call can still own unresolved parameters in them.
        analyzer_.argumentInference_ = parent_;
        bool valid = true;
        for (auto const &check : checks_)
            valid = check(substitution) && valid;
        analyzer_.argumentInference_ = this;
        return valid;
    }
    NO_COPY_SEMANTIC(ArgumentInferenceScope);
    NO_MOVE_SEMANTIC(ArgumentInferenceScope);

private:
    friend class SemanticAnalyzer;
    SemanticAnalyzer &analyzer_;
    ArgumentInferenceScope *parent_;
    ArenaVector<Type *> const &parameters_;
    std::vector<std::function<bool(Substitution const &)>> checks_;
};

}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H
