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

#include "checker.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"
#include "parser/program/program.h"
#include "varbinder/binder.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {

ScopeContext::~ScopeContext()
{
    checker_->root_.scope_ = prevScope_;
    checker_->SetProgram(prevProgram_);
}

Checker::Checker(ArenaAllocator *allocator, util::DiagnosticEngine &diagnosticEngine)
    : ownedTypes_(std::make_unique<GlobalTypeContext>(allocator)), types_(*ownedTypes_),
      allocator_(allocator), root_(this, allocator_), diagnosticEngine_(diagnosticEngine)
{
}

Checker::Checker(GlobalTypeContext &types, util::DiagnosticEngine &diagnosticEngine)
    : types_(types), allocator_(types.Allocator()), root_(this, allocator_),
      diagnosticEngine_(diagnosticEngine)
{
}

void Checker::Initialize(varbinder::Binder *varbinder)
{
    varbinder_ = varbinder;
    root_.scope_ = varbinder_->TopScope();
    root_.program_ = varbinder_->Program();
}

void Checker::LogError(const diagnostic::DiagnosticKind &diagnostic,
                       const util::DiagnosticMessageParams &diagnosticParams, const lexer::SourcePosition &pos)
{
    diagnosticEngine_.LogDiagnostic(diagnostic, diagnosticParams, pos);
}

void Checker::LogError(const diagnostic::DiagnosticKind &diagnostic, const lexer::SourcePosition &pos)
{
    LogError(diagnostic, {}, pos);
}

void Checker::LogTypeError(std::string_view message, const lexer::SourcePosition &pos)
{
    diagnosticEngine_.LogSemanticError(message, pos);
}

void Checker::LogDiagnostic(const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &list,
                            const lexer::SourcePosition &pos)
{
    diagnosticEngine_.LogDiagnostic(kind, list, pos);
}

bool Checker::IsTypeIdenticalTo(Type *source, Type *target)
{
    return root_.relation_->IsIdenticalTo(source, target);
}

parser::Program *Checker::Program() const
{
    return root_.program_;
}

void Checker::SetProgram(parser::Program *program)
{
    root_.program_ = program;
}

varbinder::Binder *Checker::Binder() const
{
    return varbinder_;
}

bool Checker::IsAnyError()
{
    return DiagnosticEngine().IsAnyError();
}

ScopeContext::ScopeContext(Checker *checker, varbinder::Scope *newScope)
    : checker_(checker), prevScope_(checker_->root_.scope_), prevProgram_(checker_->Program())
{
    checker_->root_.scope_ = newScope;
    if (newScope != nullptr) {
        if (auto *program = newScope->DeclaringProgram(); program != nullptr) {
            checker_->SetProgram(program);
        }
    }
}

InferMatchContext::~InferMatchContext() noexcept
{
    if (!isLogError_ && !ValidMatchStatus()) {
        Discard();
    }
}

void InferMatchContext::Discard(util::DiagnosticStorage *errors)
{
    auto const current = diagnosticEngine_.Save();
    if (current == diagnosticCheckpoint_) {
        return;
    }

    util::DiagnosticStorage retained;
    for (size_t kind = 0; kind < current.size(); ++kind) {
        auto const &log = diagnosticEngine_.GetDiagnosticStorage(kind);
        for (size_t index = diagnosticCheckpoint_[kind]; index < current[kind]; ++index) {
            if (!IsInRange(*log[index])) {
                retained.push_back(log[index]);
            } else if (errors != nullptr && kind == diagnosticKind_) {
                errors->push_back(log[index]);
            }
        }
    }
    diagnosticEngine_.Rollback(diagnosticCheckpoint_);
    for (auto &diagnostic : retained) {
        diagnosticEngine_.InsertLog(std::move(diagnostic));
    }
    diagnosticCheckpoint_ = diagnosticEngine_.Save();
}

bool InferMatchContext::ValidMatchStatus() noexcept
{
    const auto diagnosticCheckpoint = diagnosticEngine_.Save();
    const size_t currentErrorCnt = diagnosticCheckpoint[diagnosticKind_];
    const size_t savedErrorCnt = diagnosticCheckpoint_[diagnosticKind_];

    if (savedErrorCnt == currentErrorCnt) {
        return true;
    }

    const util::DiagnosticStorage &currentErrorLog = diagnosticEngine_.GetDiagnosticStorage(diagnosticKind_);
    bool allErrorsOutsideRange = true;
    for (size_t idx = savedErrorCnt; idx < currentErrorCnt; ++idx) {
        if (IsInRange(*(currentErrorLog[idx]))) {
            allErrorsOutsideRange = false;
            break;
        }
    }

    return allErrorsOutsideRange;
}

bool InferMatchContext::IsInRange(const util::DiagnosticBase &errorLog) const noexcept
{
    if (!errorLog.HasPosition()) {
        return false;
    }
    auto *pos = errorLog.Position();

    /* Workaround for plugins that don't set node ranges properly */
    if (pos->Program() == nullptr || range_.start.Program() == nullptr || pos->index == 0 ||
        (range_.start.index == 0 && range_.end.index == 0)) {
        return true;
    }

    if (range_.start.Program() != pos->Program()) {
        return false;
    }

    auto const ctxStart = range_.start.index;
    auto const ctxEnd = range_.end.index;
    auto const errorIndex = pos->index;

    return ctxStart <= errorIndex && errorIndex <= ctxEnd;
}
}  // namespace ark::es2panda::checker
