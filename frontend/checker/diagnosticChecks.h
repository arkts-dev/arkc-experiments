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

#ifndef ES2PANDA_CHECKER_DIAGNOSTIC_CHECKS_H
#define ES2PANDA_CHECKER_DIAGNOSTIC_CHECKS_H

#include <functional>
#include <memory>

namespace ark::es2panda::ir {
class AstNode;
}

namespace ark::es2panda::checker {
class Checker;
class SemanticAnalyzer;

// A program check owns diagnostic-only source work until executable declaration
// results are complete. No unfinished expression type escapes this schedule.
class DiagnosticChecks final {
public:
    explicit DiagnosticChecks(Checker *checker);
    ~DiagnosticChecks();
    DiagnosticChecks(DiagnosticChecks const &) = delete;
    DiagnosticChecks &operator=(DiagnosticChecks const &) = delete;

    void Drain();

private:
    friend class SemanticAnalyzer;
    struct State;
    void Schedule(ir::AstNode *node, std::function<void()> check);
    bool Discard(ir::AstNode const *owner);

    SemanticAnalyzer &analyzer_;
    DiagnosticChecks *const previous_;
    std::unique_ptr<State> state_;
};
}  // namespace ark::es2panda::checker

#endif
