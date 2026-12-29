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

#ifndef ES2PANDA_UTIL_DIAGNOSTIC_ENGINE_H
#define ES2PANDA_UTIL_DIAGNOSTIC_ENGINE_H

#include "generated/diagnostic.h"
#include "lexer/token/sourceLocation.h"
#include "util/diagnostic.h"
#include "util/es2pandaMacros.h"

#include <array>
#include <cstddef>
#include <memory>
#include <utility>

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::util {
class DiagnosticEngine;
}

namespace ark::es2panda {
// Used only to flush diagnostics before unexpected process termination.
extern util::DiagnosticEngine *g_diagnosticEngine;
}  // namespace ark::es2panda

namespace ark::es2panda::util {

using DiagnosticStorage = std::vector<std::shared_ptr<Diagnostic>>;

// The final slot tracks suppressed diagnostics through the same checkpoints as visible diagnostics.
using DiagnosticCheckpoint = std::array<size_t, DiagnosticType::COUNT + 1U>;

class DiagnosticEngine final {
public:
    DiagnosticEngine()
    {
        g_diagnosticEngine = this;
    }
    NO_COPY_SEMANTIC(DiagnosticEngine);
    NO_MOVE_SEMANTIC(DiagnosticEngine);
    ~DiagnosticEngine()
    {
        g_diagnosticEngine = nullptr;
    }

    const Diagnostic &GetAnyError() const;

    DiagnosticCheckpoint Save() const;

    void Rollback(const DiagnosticCheckpoint &checkpoint);

    void UndoRange(const DiagnosticCheckpoint &from, const DiagnosticCheckpoint &to);

    // Warnings affect build success only after semantic analysis and suppression handling.
    [[nodiscard]] bool IsAnyError() const noexcept;
    [[nodiscard]] bool CompilationFailed() const noexcept;

    // Suppressed warnings participate in rollback but have no visible diagnostic.
    Diagnostic *InsertLog(std::shared_ptr<Diagnostic> diagnostic);
    Diagnostic *LogDiagnostic(const diagnostic::DiagnosticKind &kind, const DiagnosticMessageParams &params,
                              const lexer::SourcePosition &pos = lexer::SourcePosition {});

    // Make sure locations are accessible before all Programs mentioned in Positions
    // get invalidated.
    void EnsureLocations();

    void ClearDiagnostics()
    {
        completed_.clear();
        for (auto &it : diagnostics_) {
            it.clear();
        }
    }

    // Keep diagnostics for the final sorted report, but start the next input with a clean error state.
    void FinishInput();
    void FlushDiagnostic();
    void SetWError(bool wError)
    {
        wError_ = wError;
    }

    void SetBasePath(const std::string &basePath)
    {
        basePath_ = basePath;
    }

    void SetBuildSystemFormat(bool enabled)
    {
        buildSystemFormat_ = enabled;
    }

    const DiagnosticStorage &GetDiagnosticStorage(size_t slot);

    void FinalizeProgramDiagnostics(const parser::Program &program);

    void FinishCompilation(const public_lib::Context &context);

    static void InitializeSignalHandlers();

private:
    static bool IsSuppressedWarning(Diagnostic const &diagnostic);
    static bool IsError(DiagnosticType type);

private:
    static constexpr size_t SUPPRESSED_WARNINGS = DiagnosticType::COUNT;
    std::array<DiagnosticStorage, std::tuple_size_v<DiagnosticCheckpoint>> diagnostics_;
    DiagnosticStorage completed_;
    bool buildSystemFormat_ {false};
    bool wError_ {false};
    std::string basePath_;
};

}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_DIAGNOSTIC_ENGINE_H
