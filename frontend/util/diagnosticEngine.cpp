/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "diagnosticEngine.h"
#include "parser/program/program.h"
#include <memory>
#include "util/diagnostic.h"
#include "util/helpers.h"
#include "util/options.h"

#include <csignal>
#include <unordered_set>

namespace ark::es2panda::util {

void CLIDiagnosticPrinter::Print(const DiagnosticBase &diagnostic, std::ostream &out, const std::string &basePath) const
{
    // Message collected and printed once to avoid spliting printed message in case multithreading execution
    std::ostringstream stream;
    // NOLINTNEXTLINE(readability-redundant-string-init)
    std::string fileName = "";
    if (!basePath.empty()) {
        fileName = util::Helpers::CalcRelativePath(diagnostic.File(), basePath);
    }
    // if basePath is empty, it means basepath in cmdline is not setted, then output base name of file
    // if fileName is empty, it means basePath in cmdline option is wrong, maybe basepath is not a real path in system
    if (fileName.empty() || basePath.empty()) {
        fileName = util::BaseName(diagnostic.File());
    }
    if (!diagnostic.File().empty()) {
        stream << "[" << fileName << ":" << diagnostic.Line() << ":" << diagnostic.Offset() << "] ";
    }
    stream << DiagnosticTypeToString(diagnostic.Type()) << " " << diagnostic.ToStringUniqueNumber() << ": "
           << diagnostic.Message() << std::endl;
    out << stream.str();
}

void CLIDiagnosticPrinter::Print(const DiagnosticBase &diagnostic, const std::string &basePath) const
{
    // NOTE(pronai) test harness is not prepared for cerr
    Print(diagnostic, std::cout, basePath);
}

void CustomDiagnosticPrinter::Print(const DiagnosticBase &diagnostic, const std::string &basePath) const
{
    Print(diagnostic, std::cout, basePath);
}

void CustomDiagnosticPrinter::Print(const DiagnosticBase &diagnostic, std::ostream &out,
                                    [[maybe_unused]] const std::string &basePath) const
{
    std::ostringstream stream;
    stream << counter_++ << " ERROR: " << DiagnosticTypeToString(diagnostic.Type()) << " "
           << diagnostic.ToStringUniqueNumber() << std::endl;
    stream << "Error Message: " << diagnostic.Message();
    if (!diagnostic.File().empty()) {
        stream << " At File: " << diagnostic.File() << ":" << diagnostic.Line() << ":" << diagnostic.Offset()
               << std::endl;
    }
    stream << std::endl;
    out << stream.str();
}

bool DiagnosticEngine::IsSuppressedWarning(DiagnosticBase const &diagnostic)
{
    if (diagnostic.Type() != DiagnosticType::WARNING || !diagnostic.HasPosition() ||
        diagnostic.GetId() == diagnostic::UNUSED_WARNING_SUPPRESSION.Id()) {
        return false;
    }
    auto const *position = diagnostic.Position();
    return position->Program() != nullptr &&
           position->Program()->IsWarningSuppressed(position->index, diagnostic.GetId());
}

void DiagnosticEngine::FinalizeProgramDiagnostics(const parser::Program &program)
{
    for (const auto *source : program.moduleSources_) {
        FinalizeProgramDiagnostics(*source);
    }
    if (program.warningSuppressions_.empty()) {
        return;
    }

    std::unordered_set<const parser::Program::WarningSuppression *> used;
    for (const auto &warning : diagnostics_[SUPPRESSED_WARNINGS]) {
        const auto *pos = warning->Position();
        if (pos->Program() == &program) {
            used.insert(program.FindWarningSuppression(pos->index, warning->GetId()));
        }
    }

    for (const auto &[_, line] : program.warningSuppressions_) {
        for (const auto &entry : line.warnings) {
            if (used.count(&entry) == 0) {
                const auto index = static_cast<size_t>(entry.name.data() - program.SourceCode().data());
                const auto lineNumber = program.GetLineIndex().GetLocation(index).first;
                LogDiagnostic(diagnostic::UNUSED_WARNING_SUPPRESSION, DiagnosticMessageParams {entry.name},
                              lexer::SourcePosition {index, lineNumber - 1, &program});
            }
        }
    }
}

void DiagnosticEngine::CleanDuplicateLog(DiagnosticType type)
{
    DiagnosticStorage &log = diagnostics_[type];
    std::sort(log.begin(), log.end(), [](const auto &lhs, const auto &rhs) { return *lhs < *rhs; });
    auto last =
        std::unique(log.begin(), log.end(), [&](const auto &rhs, const auto &lhs) -> bool { return *rhs == *lhs; });
    log.resize(std::distance(log.begin(), last));
}

const DiagnosticStorage &DiagnosticEngine::GetDiagnosticStorage(size_t slot)
{
    return diagnostics_[slot];
}

[[nodiscard]] DiagnosticCheckpoint DiagnosticEngine::Save() const
{
    DiagnosticCheckpoint cp;
    for (size_t i = 0; i < diagnostics_.size(); i++) {
        cp[i] = diagnostics_[i].size();
    }
    return cp;
}

void DiagnosticEngine::Rollback(const DiagnosticCheckpoint &checkpoint)
{
    for (size_t i = 0; i < diagnostics_.size(); i++) {
        diagnostics_[i].resize(checkpoint[i]);
    }
}

void DiagnosticEngine::UndoRange(const DiagnosticCheckpoint &from, const DiagnosticCheckpoint &to)
{
    for (size_t i = 0; i < diagnostics_.size(); i++) {
        diagnostics_[i].erase(diagnostics_[i].begin() + from[i], diagnostics_[i].begin() + to[i]);
    }
}

[[noreturn]] void DiagnosticEngine::Throw(ThrowableDiagnostic diag) const
{
    throw diag;
}

void DiagnosticEngine::EnsureLocations()
{
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        for (auto &diag : diagnostics_[type]) {
            diag->EnsureLocation();
        }
    }
}

void DiagnosticEngine::FinishCompilation(const public_lib::Context &context)
{
    EnsureLocations();
    auto &suppressed = diagnostics_[SUPPRESSED_WARNINGS];
    const auto first = std::remove_if(suppressed.begin(), suppressed.end(), [&context](const auto &warning) {
        return warning->Position()->Program()->compilation_ == &context;
    });
    suppressed.erase(first, suppressed.end());
}

DiagnosticStorage DiagnosticEngine::GetAllDiagnostic()
{
    size_t totalSize = 0;
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        totalSize += diagnostics_[type].size();
    }

    DiagnosticStorage merged;
    merged.reserve(totalSize);
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        const auto &log = diagnostics_[type];
        merged.insert(merged.end(), log.begin(), log.end());
    }
    return merged;
}

DiagnosticStorage DiagnosticEngine::GetErrorDiagnostic()
{
    size_t errorCount = 0;
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        const auto &vec = diagnostics_[type];
        if (!vec.empty() && IsError(vec.front()->Type())) {
            errorCount += vec.size();
        }
    }

    DiagnosticStorage merged;
    merged.reserve(errorCount);
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        const auto &vec = diagnostics_[type];
        if (!vec.empty() && IsError(vec.front()->Type())) {
            merged.insert(merged.end(), vec.begin(), vec.end());
        }
    }
    return merged;
}

std::string DiagnosticEngine::PrintAndFlushErrorDiagnostic()
{
    EnsureLocations();
    auto log = GetErrorDiagnostic();
    std::sort(log.begin(), log.end(), [](const auto &lhs, const auto &rhs) { return *lhs < *rhs; });
    auto last = std::unique(log.begin(), log.end(), [](const auto &lhs, const auto &rhs) { return *lhs == *rhs; });
    std::ostringstream oss;
    for (auto it = log.begin(); it != last; ++it) {
        printer_->Print(**it, oss, basePath_);
    }
    return oss.str();
}

void DiagnosticEngine::FlushDiagnostic()
{
    EnsureLocations();
    auto log = GetAllDiagnostic();
    std::sort(log.begin(), log.end(), [](const auto &lhs, const auto &rhs) { return *lhs < *rhs; });
    auto last =
        std::unique(log.begin(), log.end(), [&](const auto &rhs, const auto &lhs) -> bool { return *rhs == *lhs; });
    for (auto it = log.begin(); it != last; it++) {
        printer_->Print(**it, basePath_);
    }
    for (auto &vec : diagnostics_) {
        vec.clear();
    }
}
#ifndef FUZZING_EXIT_ON_FAILED_ASSERT
static void SigSegvHandler([[maybe_unused]] int sig)
{
    CompilerBugAction(lexer::SourcePosition {});
    ark::PrintStack(ark::GetStacktrace(), std::cerr);
    std::abort();  // CC-OFF(G.STD.16-CPP) fatal error
}
#endif

void DiagnosticEngine::InitializeSignalHandlers()
{
#ifndef FUZZING_EXIT_ON_FAILED_ASSERT
    std::signal(SIGSEGV, SigSegvHandler);
#endif
}

bool DiagnosticEngine::IsAnyError() const noexcept
{
    // Retired diagnostic IDs have empty storage and no category handler.
    for (size_t i = DiagnosticType::BEGIN; i < DiagnosticType::COUNT; ++i) {
        if (!diagnostics_[i].empty() && IsError(static_cast<DiagnosticType>(i))) {
            return true;
        }
    }
    return false;
}

const DiagnosticBase &DiagnosticEngine::GetAnyError() const
{
    ES2PANDA_ASSERT(IsAnyError());
    for (size_t i = DiagnosticType::BEGIN; i < DiagnosticType::COUNT; ++i) {
        if (!diagnostics_[i].empty() && IsError(static_cast<DiagnosticType>(i))) {
            return *diagnostics_[i].front();
        }
    }
    ES2PANDA_UNREACHABLE();
}

bool DiagnosticEngine::IsError(DiagnosticType type) const
{
    switch (type) {
        case DiagnosticType::FATAL:
        case DiagnosticType::SYNTAX:
        case DiagnosticType::SEMANTIC:
        case DiagnosticType::PLUGIN_ERROR:
        case DiagnosticType::ARKTS_CONFIG_ERROR:
            return true;
        case DiagnosticType::WARNING:
        case DiagnosticType::PLUGIN_WARNING:
            return wError_;
        case DiagnosticType::SUGGESTION:
            return false;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

}  // namespace ark::es2panda::util
