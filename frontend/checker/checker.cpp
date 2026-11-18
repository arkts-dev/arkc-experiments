#include "checker/semanticAnalyzer.h"
#include "checker/typeErasure.h"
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

#include "ir/ets/module.h"
#include "varbinder/variable.h"
#include "checker.h"

#include "public/public.h"
#include "checker/types/globalTypesHolder.h"

namespace ark::es2panda::checker {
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
    if (newScope != nullptr && newScope->Node() != nullptr) {
        auto *topStatement = ir::TopStatement(newScope->Node());
        if (topStatement->IsModule()) {
            checker_->SetProgram(topStatement->AsModule()->Program());
        }
    }
}

InferMatchContext::~InferMatchContext() noexcept
{
    if (isLogError_) {
        return;
    }

    if (!ValidMatchStatus()) {
        CheckErrorInRange();
        diagnosticEngine_.Rollback(diagnosticCheckpoint_);
        for (auto validLog : validUpdatedDiagnostics_) {
            diagnosticEngine_.InsertLog(std::move(validLog));
        }
    }
}

void InferMatchContext::CheckErrorInRange() noexcept
{
    std::array<size_t, util::DiagnosticType::COUNT> diagnosticCheckpoint = diagnosticEngine_.Save();
    const size_t currentErrorCnt = diagnosticCheckpoint[diagnosticKind_];
    const size_t savedErrorCnt = diagnosticCheckpoint_[diagnosticKind_];
    if (savedErrorCnt == currentErrorCnt) {
        return;
    }

    ES2PANDA_ASSERT(savedErrorCnt < currentErrorCnt);
    const util::DiagnosticStorage &currentErrorLog = diagnosticEngine_.GetDiagnosticStorage(diagnosticKind_);
    for (size_t idx = savedErrorCnt; idx < currentErrorCnt; ++idx) {
        if (!IsErrorInRange(*(currentErrorLog[idx]))) {
            validUpdatedDiagnostics_.emplace_back(currentErrorLog[idx]);
        }
    }
}

bool InferMatchContext::ValidMatchStatus() noexcept
{
    std::array<size_t, util::DiagnosticType::COUNT> diagnosticCheckpoint = diagnosticEngine_.Save();
    const size_t currentErrorCnt = diagnosticCheckpoint[diagnosticKind_];
    const size_t savedErrorCnt = diagnosticCheckpoint_[diagnosticKind_];

    if (savedErrorCnt == currentErrorCnt) {
        return true;
    }

    const util::DiagnosticStorage &currentErrorLog = diagnosticEngine_.GetDiagnosticStorage(diagnosticKind_);
    bool allErrorsOutsideRange = true;
    for (size_t idx = savedErrorCnt; idx < currentErrorCnt; ++idx) {
        if (IsErrorInRange(*(currentErrorLog[idx]))) {
            allErrorsOutsideRange = false;
            break;
        }
    }

    return allErrorsOutsideRange;
}

bool InferMatchContext::IsErrorInRange(const util::DiagnosticBase &errorLog) const noexcept
{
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
SignatureCollectContext::SignatureCollectContext(Checker *checker, varbinder::LocalVariable *overloadDeclaration,
                                                 bool isCreateSyntheticVar)
    : checker_(checker), isCreateSyntheticVar_(isCreateSyntheticVar)
{
    preOverloadDeclaration_ = checker_->Analyzer().State().ContainingOverloadDeclaration() != nullptr
                                  ? checker_->Analyzer().State().ContainingOverloadDeclaration()->AsLocalVariable()
                                  : nullptr;
    checker_->Analyzer().State().SetContainingOverloadDeclaration(overloadDeclaration);
}

varbinder::LocalVariable *SignatureCollectContext::CreateSyntheticVar(ArenaAllocator *const allocator)
{
    varbinder::VariableFlags variableFlags =
        IsOverloadDeclarationCall() ? varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::METHOD |
                                          varbinder::VariableFlags::OVERLOAD
                                    : varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::METHOD;
    varbinder::LocalVariable *syntheticVar = allocator->New<varbinder::LocalVariable>(variableFlags);
    return syntheticVar;
}

SignatureCollectContext::~SignatureCollectContext()
{
    if (isCreateSyntheticVar_ && syntheticVar_ != nullptr) {
        syntheticVar_->Reset(checker_->Analyzer().State().ContainingOverloadDeclaration()->Declaration(),
                             syntheticVar_->Flags());
        checker_->Analyzer().State().SetContainingOverloadDeclaration(preOverloadDeclaration_);
    }
}

}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
void Checker::ResetForRecheck()
{
    ES2PANDA_ASSERT(root_.constraintCheckScopesCount_ == 0);
    root_.ResetExecution(this);
    types_.ClearArrayInterning();
    RuntimeTypeQuery(types_).Invalidate();
    stringLiteralTypes_.clear();
    // Backend registrations still describe unchanged lowered declarations.
    // Semantic answers are recomputed against the edited bindings.
    Queries().objectInstantiationMap_.clear();
    Queries().tupleInstantiationCacheMap_.clear();
    Queries().unionInstantiationCacheMap_.clear();
    Queries().invokeToArrowSignatures_.clear();
    Queries().arrowToFuncInterfaces_.clear();
    Queries().cachedComputedAbstracts_.clear();
    Queries().constantBuiltinTypesCache_.clear();
    Queries().apparentTypes_.clear();
    // Recheck preserves untouched dependency ASTs and their checked overrides.
    // Discard only declarations belonging to programs that will be checked again.
    auto invalidated = [](ir::ScriptFunction const *function) {
        auto *program = function->Program();
        return program != nullptr && program->IsProgramModified() && !program->IsASTLowered();
    };
    auto &overrides = Queries().overrides_;
    for (auto it = overrides.begin(); it != overrides.end();) {
        if (invalidated(it->first)) {
            it = overrides.erase(it);
            continue;
        }
        auto &bases = it->second;
        bases.erase(std::remove_if(bases.begin(), bases.end(), invalidated), bases.end());
        ++it;
    }
}
}  // namespace ark::es2panda::checker
