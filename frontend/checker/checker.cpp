#include "checker/SemanticAnalyzer.h"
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
#include "compiler/lowering/checkerPhase.h"
#include "checker/types/globalTypesHolder.h"

namespace ark::es2panda::checker {
Checker::Checker(ArenaAllocator *allocator, util::DiagnosticEngine &diagnosticEngine)
    : ownedTypes_(std::make_unique<GlobalTypeContext>(allocator)), types_(*ownedTypes_),
      allocator_(allocator), context_(this, CheckerStatus::NO_OPTS), diagnosticEngine_(diagnosticEngine)
{
    relation_ = Allocator()->New<TypeRelation>(this);
}

Checker::Checker(GlobalTypeContext &types, util::DiagnosticEngine &diagnosticEngine)
    : types_(types), allocator_(types.Allocator()), context_(this, CheckerStatus::NO_OPTS),
      diagnosticEngine_(diagnosticEngine)
{
    relation_ = Allocator()->New<TypeRelation>(this);
}

void Checker::Initialize(varbinder::Binder *varbinder)
{
    varbinder_ = varbinder;
    scope_ = varbinder_->TopScope();
    program_ = varbinder_->Program();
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
    return relation_->IsIdenticalTo(source, target);
}

bool Checker::IsTypeIdenticalTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                                const util::DiagnosticMessageParams &diagParams, const lexer::SourcePosition &errPos)
{
    if (!IsTypeIdenticalTo(source, target)) {
        relation_->GetChecker()->LogError(diagKind, diagParams, errPos);
        return false;
    }

    return true;
}

bool Checker::IsTypeIdenticalTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                                const lexer::SourcePosition &errPos)
{
    return IsTypeIdenticalTo(source, target, diagKind, {}, errPos);
}

bool Checker::IsTypeAssignableTo(Type *source, Type *target)
{
    return relation_->IsAssignableTo(source, target);
}

bool Checker::IsTypeAssignableTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                                 const util::DiagnosticMessageParams &list, const lexer::SourcePosition &errPos)
{
    if (!IsTypeAssignableTo(source, target)) {
        relation_->RaiseError(diagKind, list, errPos);
    }

    return true;
}

bool Checker::IsTypeComparableTo(Type *source, Type *target)
{
    return relation_->IsComparableTo(source, target);
}

bool Checker::IsTypeComparableTo(Type *source, Type *target, const diagnostic::DiagnosticKind &diagKind,
                                 const util::DiagnosticMessageParams &list, const lexer::SourcePosition &errPos)
{
    if (!IsTypeComparableTo(source, target)) {
        relation_->RaiseError(diagKind, list, errPos);
    }

    return true;
}

bool Checker::AreTypesComparable(Type *source, Type *target)
{
    return IsTypeComparableTo(source, target) || IsTypeComparableTo(target, source);
}

bool Checker::IsTypeEqualityComparableTo(Type *source, Type *target)
{
    return IsTypeComparableTo(source, target);
}

parser::Program *Checker::Program() const
{
    return program_;
}

void Checker::SetProgram(parser::Program *program)
{
    program_ = program;
}

varbinder::Binder *Checker::Binder() const
{
    return varbinder_;
}

Checker *Checker::CurrentChecker()
{
    auto *compilation = varbinder_ != nullptr ? varbinder_->GetContext() : nullptr;
    return compilation != nullptr ? compilation->GetChecker() : this;
}

bool Checker::IsCheckingPhase() const
{
    auto *phaseManager = varbinder_->GetContext()->phaseManager;
    ES2PANDA_ASSERT(phaseManager != nullptr && phaseManager->IsInitialized());
    return phaseManager->CurrentPhase()->Name() == compiler::CheckerPhase::NAME;
}

void Checker::SetAnalyzer(SemanticAnalyzer *analyzer)
{
    analyzer_ = analyzer;
}

checker::SemanticAnalyzer *Checker::GetAnalyzer() const
{
    return analyzer_;
}

bool Checker::IsAnyError()
{
    return DiagnosticEngine().IsAnyError();
}

ScopeContext::ScopeContext(Checker *checker, varbinder::Scope *newScope)
    : checker_(checker), prevScope_(checker_->scope_), prevProgram_(checker_->Program())
{
    checker_->scope_ = newScope;
    if (newScope != nullptr && newScope->Node() != nullptr) {
        auto *topStatement = newScope->Node()->GetTopStatement();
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
    preOverloadDeclaration_ = checker_->Context().ContainingOverloadDeclaration() != nullptr
                                  ? checker_->Context().ContainingOverloadDeclaration()->AsLocalVariable()
                                  : nullptr;
    checker_->Context().SetContainingOverloadDeclaration(overloadDeclaration);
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
        syntheticVar_->Reset(checker_->Context().ContainingOverloadDeclaration()->Declaration(),
                             syntheticVar_->Flags());
        checker_->Context().SetContainingOverloadDeclaration(preOverloadDeclaration_);
    }
}

}  // namespace ark::es2panda::checker

namespace ark::es2panda::checker {
void Checker::CleanUp()
{
    if (!program_->IsASTLowered()) {
        types_.ResetGlobalTypes();
    }
    context_ = CheckerContext(this, CheckerStatus::NO_OPTS);
    relation_ = allocator_->New<TypeRelation>(this);
    identicalResults_.Clear();
    assignableResults_.Clear();
    comparableResults_.Clear();
    uncheckedCastableResults_.Clear();
    supertypeResults_.Clear();
    typeStack_.clear();
    for (auto &typeCache : cachedUtilityTypes_) {
        typeCache.clear();
    }
    types_.ClearArrayInterning();
    pendingConstraintCheckRecords_.clear();
    constraintCheckScopesCount_ = 0;
    Queries().globalArraySignatures_.clear();
    Queries().unionAssemblerTypes_.clear();
    Queries().cachedComputedAbstracts_.clear();
    Queries().functionalInterfaceCache_.clear();
    Queries().constantBuiltinTypesCache_.clear();
    Queries().apparentTypes_.clear();
    elementStack_.clear();
}
}  // namespace ark::es2panda::checker
