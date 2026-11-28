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

#include "checker/checkerContext.h"
#include "checker/types/type.h"
#include "libarkbase/macros.h"

#include <functional>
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

// Runs semantic checks for declarations and bodies within one checker generation,
// owning the current lexical/flow state. Nested bodies retain the existing
// SavedCheckerContext schedule; per-body contexts and the remaining Checker
// services are separate migrations.
class SemanticAnalyzer final {
public:
    // Owns semantic dispatch; AST nodes carry syntax and checked metadata only.
    VerifiedType CheckNode(ir::AstNode *node);
    // The iterator source is checked separately; this operation validates and
    // publishes the type stored by each successful iteration binding.
    Type *CheckIterationBinding(ir::ForOfStatement *loop);
    // Check syntax without publishing execution facts or inferred return exits.
    // Nested function bodies still have their own executable entry.
    void CheckUnreachable(ir::AstNode *node, std::function<void()> check = {});
    // A discarded contextual source attempt owns none of its pending checks.
    bool DiscardUnreachableChecks(ir::AstNode const *owner);
    bool IsCheckingUnreachable() const;

    CheckerContext &State() noexcept
    {
        return state_;
    }

    bool HasStatus(CheckerStatus status) const noexcept
    {
        return (state_.Status() & status) != 0;
    }

    void AddStatus(CheckerStatus status) noexcept
    {
        state_.Status() |= status;
    }

    void RemoveStatus(CheckerStatus status) noexcept
    {
        state_.Status() &= ~status;
    }

    // Contextual checking may defer admission of a type containing these local
    // inference parameters. This is never evidence for a type relation.
    bool ContainsInferenceParameter(Type const *type) const;
    bool DeferArgumentCheck(Type const *source, Type const *target, std::function<bool(Substitution const &)> check);

    void Reset()
    {
        state_ = CheckerContext(checker_, CheckerStatus::NO_OPTS);
        catchParamStack_.clear();
        diagnosticBodies_.clear();
    }

    explicit SemanticAnalyzer(Checker *checker) : checker_(checker), state_(checker, CheckerStatus::NO_OPTS) {}
    ~SemanticAnalyzer() = default;
    NO_COPY_SEMANTIC(SemanticAnalyzer);
    NO_MOVE_SEMANTIC(SemanticAnalyzer);

private:
    friend class ArgumentInferenceScope;
    friend class DiagnosticChecks;
    friend class CheckedOperations;
    void CheckDiagnosticNow(ir::AstNode *node, std::function<void()> const &check);
    DiagnosticChecks *diagnosticChecks_ {nullptr};
    ArgumentInferenceScope *argumentInference_ {nullptr};
    CheckedOperations *checkedOperations_ {nullptr};
    Checker *checker_;
    CheckerContext state_;
    std::vector<const varbinder::Variable *> catchParamStack_ {};
    std::vector<ir::ScriptFunction const *> diagnosticBodies_;
};

// Only argument inference owns this provisional set; nested calls restore it.
// The call checker validates inferred arguments and bounds after substitution.
class ArgumentInferenceScope final {
public:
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
        // Replayed checks use completed substitutions; nested inference may still
        // defer checks to an enclosing call that owns other unresolved parameters.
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
