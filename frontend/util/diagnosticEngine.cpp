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
#include "public/public.h"
#include "util/diagnostic.h"
#include "util/helpers.h"
#include "util/options.h"

#include <csignal>
#include <iostream>
#include <iterator>
#include <memory>
#include <unordered_map>
#include <unordered_set>

namespace ark::es2panda::util {

static void PrintLocation(std::ostream &stream, const Diagnostic &diagnostic, std::string_view file)
{
    stream << file;
    if (diagnostic.Line() != 0) {
        stream << ":" << diagnostic.Line() << ":" << diagnostic.Offset();
    }
}

static void PrintBuildDiagnostic(const Diagnostic &diagnostic, size_t number)
{
    std::ostringstream stream;
    const bool warning =
        diagnostic.Type() == DiagnosticType::WARNING || diagnostic.Type() == DiagnosticType::PLUGIN_WARNING;
    stream << number << (warning ? " WARNING: " : " ERROR: ") << DiagnosticTypeToString(diagnostic.Type()) << " "
           << diagnostic.ToStringUniqueNumber() << '\n';
    stream << (warning ? "Warning Message: " : "Error Message: ") << diagnostic.Message();
    if (!diagnostic.File().empty()) {
        stream << " At File: ";
        PrintLocation(stream, diagnostic, diagnostic.File());
        stream << '\n';
    }
    stream << '\n';
    std::cout << stream.str();
}

static void PrintDiagnostic(const Diagnostic &diagnostic, std::string_view file)
{
    std::ostringstream stream;
    if (!file.empty()) {
        stream << "[";
        PrintLocation(stream, diagnostic, file);
        stream << "] ";
    }
    stream << DiagnosticTypeToString(diagnostic.Type()) << " " << diagnostic.ToStringUniqueNumber() << ": "
           << diagnostic.Message() << '\n';
    std::cout << stream.str();
}

static void PrintDiagnostics(const DiagnosticStorage &diagnostics, const std::string &basePath)
{
    if (!basePath.empty()) {
        // Sorting by file lets us resolve each relative path once.
        std::string_view previous;
        std::string relative;
        for (auto const &entry : diagnostics) {
            auto const &file = entry->File();
            if (previous != file) {
                relative = Helpers::CalcRelativePath(file, basePath);
                previous = file;
            }
            PrintDiagnostic(*entry, relative.empty() ? file : relative);
        }
        return;
    }

    // An empty owner marks a short name shared by multiple sources.
    std::unordered_map<std::string_view, std::string_view> owners;
    for (auto const &entry : diagnostics) {
        std::string_view file = entry->File();
        auto [it, inserted] = owners.try_emplace(BaseName(file), file);
        if (!inserted && it->second != file) {
            it->second = {};
        }
    }
    for (auto const &entry : diagnostics) {
        std::string_view file = entry->File();
        auto name = BaseName(file);
        PrintDiagnostic(*entry, entry->Line() == 0 || owners.at(name).empty() ? file : name);
    }
}

Diagnostic *DiagnosticEngine::LogDiagnostic(const diagnostic::DiagnosticKind &kind,
                                            const DiagnosticMessageParams &params, const lexer::SourcePosition &pos)
{
    return InsertLog(std::make_shared<Diagnostic>(kind, params, pos));
}

Diagnostic *DiagnosticEngine::InsertLog(std::shared_ptr<Diagnostic> diagnostic)
{
    if (IsSuppressedWarning(*diagnostic)) {
        diagnostics_[SUPPRESSED_WARNINGS].push_back(std::move(diagnostic));
        return nullptr;
    }
    auto *visible = diagnostic.get();
    diagnostics_[visible->Type()].push_back(std::move(diagnostic));
    return visible;
}

bool DiagnosticEngine::IsSuppressedWarning(Diagnostic const &diagnostic)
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
            // An option can disable a warning even when the directive is still needed in other builds.
            if (entry.id.has_value() && !program.compilation_->options->IsWarningEnabled(*entry.id)) {
                continue;
            }
            if (used.count(&entry) == 0) {
                const auto index = static_cast<size_t>(entry.name.data() - program.SourceCode().data());
                const auto lineNumber = program.GetLineIndex().GetLocation(index).first;
                LogDiagnostic(diagnostic::UNUSED_WARNING_SUPPRESSION, DiagnosticMessageParams {entry.name},
                              lexer::SourcePosition {index, lineNumber - 1, &program});
            }
        }
    }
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

void DiagnosticEngine::FinishInput()
{
    EnsureLocations();
    for (size_t type = 0; type < DiagnosticType::COUNT; ++type) {
        auto &log = diagnostics_[type];
        completed_.insert(completed_.end(), std::make_move_iterator(log.begin()), std::make_move_iterator(log.end()));
        log.clear();
    }
    diagnostics_[SUPPRESSED_WARNINGS].clear();
}

void DiagnosticEngine::FlushDiagnostic()
{
    FinishInput();
    std::sort(completed_.begin(), completed_.end(), [](const auto &lhs, const auto &rhs) { return *lhs < *rhs; });
    auto last = std::unique(completed_.begin(), completed_.end(),
                            [](const auto &lhs, const auto &rhs) { return *lhs == *rhs; });
    completed_.erase(last, completed_.end());
    if (buildSystemFormat_) {
        size_t number = 1;
        for (auto const &entry : completed_) {
            PrintBuildDiagnostic(*entry, number++);
        }
    } else {
        PrintDiagnostics(completed_, basePath_);
    }
    completed_.clear();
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

const Diagnostic &DiagnosticEngine::GetAnyError() const
{
    ES2PANDA_ASSERT(IsAnyError());
    for (size_t i = DiagnosticType::BEGIN; i < DiagnosticType::COUNT; ++i) {
        if (!diagnostics_[i].empty() && IsError(static_cast<DiagnosticType>(i))) {
            return *diagnostics_[i].front();
        }
    }
    ES2PANDA_UNREACHABLE();
}

bool DiagnosticEngine::CompilationFailed() const noexcept
{
    return IsAnyError() ||
           (wError_ && (!diagnostics_[DiagnosticType::WARNING].empty() ||
                        !diagnostics_[DiagnosticType::PLUGIN_WARNING].empty()));
}

bool DiagnosticEngine::IsError(DiagnosticType type)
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
            return false;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

}  // namespace ark::es2panda::util
