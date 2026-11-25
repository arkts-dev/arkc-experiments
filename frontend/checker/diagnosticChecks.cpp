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

#include "checker/checker.h"
#include "checker/diagnosticChecks.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "parser/program/program.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <cstddef>
#include <deque>
#include <optional>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

struct DiagnosticChecks::State final {
    explicit State(Checker *sourceChecker) : checker(sourceChecker) {}

    struct Pending final {
        ir::AstNode *node;
        CheckerContext context;
        varbinder::Scope *scope;
        varbinder::Scope *bindingScope;
        parser::Program *bindingProgram;
        std::vector<varbinder::Variable const *> catches;
        std::function<void()> check;
    };

    Checker *const checker;
    size_t nextTask {0};
    std::deque<size_t> order;
    std::unordered_map<size_t, Pending> pending;
    std::unordered_map<ir::AstNode const *, std::vector<size_t>> owners;
};

DiagnosticChecks::DiagnosticChecks(Checker *checker)
    : analyzer_(checker->Analyzer()), previous_(analyzer_.diagnosticChecks_),
      state_(std::make_unique<State>(checker))
{
    analyzer_.diagnosticChecks_ = this;
}

DiagnosticChecks::~DiagnosticChecks()
{
    ES2PANDA_ASSERT(state_->pending.empty());
    ES2PANDA_ASSERT(analyzer_.diagnosticChecks_ == this);
    analyzer_.diagnosticChecks_ = previous_;
}

void DiagnosticChecks::Schedule(ir::AstNode *node, std::function<void()> check)
{
    auto *checker = state_->checker;
    auto id = state_->nextTask++;
    state_->pending.emplace(
        id, State::Pending {node, analyzer_.state_, checker->Scope(), checker->Binder()->GetScope(),
                            checker->Binder()->Program(), analyzer_.catchParamStack_, std::move(check)});
    state_->order.push_back(id);
    // Cancellation follows actual syntax ownership, not a diagnostic range.
    // Index ancestors once so a contextual retry does not scan unrelated dead
    // statements from every previously checked function in the program.
    for (auto *owner = node; owner != nullptr; owner = owner->Parent()) {
        state_->owners[owner].push_back(id);
    }
}

static bool IsOwnedBy(ir::AstNode const *owner, ir::AstNode const *node)
{
    for (auto *ancestor = node; ancestor != nullptr; ancestor = ancestor->Parent()) {
        if (ancestor == owner) {
            return true;
        }
    }
    return false;
}

bool DiagnosticChecks::Discard(ir::AstNode const *owner)
{
    auto found = state_->owners.find(owner);
    if (found == state_->owners.end()) {
        return false;
    }
    auto ids = std::move(found->second);
    state_->owners.erase(found);
    bool discarded = false;
    for (auto id : ids) {
        auto task = state_->pending.find(id);
        if (task != state_->pending.end() && IsOwnedBy(owner, task->second.node)) {
            // LEGACY contextual checking can cache an enclosing expression
            // before its unselected source operand is checked. Cancelling that
            // pending work must invalidate the path that scheduled it too:
            // CleanCheckInformation deliberately keeps valid cached types.
            // Otherwise a stable result such as (true ? new A() : new B()).f()
            // can survive generic argument inference, never schedule new B()
            // again, and send unchecked syntax to lowering. Keep unrelated
            // completed subtrees; ordinary checking revisits this actual path
            // in the selected context and owns the replacement pending work.
            for (auto *node = task->second.node; node != nullptr; node = node->Parent()) {
                if (node->IsTyped()) {
                    node->AsTyped()->SetTsType(nullptr);
                }
                if (node->IsExpression()) {
                    node->AsExpression()->SetConditionValue(std::nullopt);
                }
                if (node == owner) {
                    break;
                }
            }
            state_->pending.erase(task);
            discarded = true;
        }
    }
    return discarded;
}

void DiagnosticChecks::Drain()
{
    auto *checker = state_->checker;
    auto *binder = checker->Binder();
    while (!state_->order.empty()) {
        auto id = state_->order.front();
        state_->order.pop_front();
        auto found = state_->pending.find(id);
        if (found == state_->pending.end()) {
            continue;
        }
        auto task = std::move(found->second);
        state_->pending.erase(found);
        auto savedState = std::move(analyzer_.state_);
        auto savedCatches = std::move(analyzer_.catchParamStack_);
        auto *savedProgram = binder->Program();
        auto table = varbinder::RecordTableContext(binder, task.bindingProgram);
        auto top = varbinder::TopScopeContext(binder, task.bindingProgram->GlobalScope());
        auto binding = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, task.bindingScope);
        auto scope = ScopeContext(checker, task.scope);
        binder->SetProgram(task.bindingProgram);
        analyzer_.state_ = std::move(task.context);
        analyzer_.catchParamStack_ = std::move(task.catches);
        analyzer_.CheckDiagnosticNow(task.node, task.check);
        analyzer_.catchParamStack_ = std::move(savedCatches);
        analyzer_.state_ = std::move(savedState);
        binder->SetProgram(savedProgram);
    }
}
}  // namespace ark::es2panda::checker
