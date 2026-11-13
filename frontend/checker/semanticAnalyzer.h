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
#include "libarkbase/macros.h"

#include <vector>
namespace ark::es2panda::varbinder {
class Variable;
}
namespace ark::es2panda::checker {
class Checker;
class VerifiedType;

// Runs semantic checks for declarations and bodies within one checker generation,
// owning the current lexical/flow state. Nested bodies retain the existing
// SavedCheckerContext schedule; per-body contexts and the remaining Checker
// services are separate migrations.
class SemanticAnalyzer final {
public:
    // Owns semantic dispatch; AST nodes carry syntax and checked metadata only.
    VerifiedType CheckNode(ir::AstNode *node);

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

    void Reset()
    {
        state_ = CheckerContext(checker_, CheckerStatus::NO_OPTS);
        catchParamStack_.clear();
    }

    explicit SemanticAnalyzer(Checker *checker) : checker_(checker), state_(checker, CheckerStatus::NO_OPTS) {}
    ~SemanticAnalyzer() = default;
    NO_COPY_SEMANTIC(SemanticAnalyzer);
    NO_MOVE_SEMANTIC(SemanticAnalyzer);

private:
    Checker *checker_;
    CheckerContext state_;
    std::vector<const varbinder::Variable *> catchParamStack_ {};
};

}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SEMANTIC_ANALYZER_H
