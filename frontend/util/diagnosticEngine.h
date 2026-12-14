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

#include <cstddef>
#include <memory>
#include <type_traits>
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

using DiagnosticStorage = std::vector<std::shared_ptr<DiagnosticBase>>;

// The final slot tracks suppressed diagnostics through the same checkpoints as visible diagnostics.
using DiagnosticCheckpoint = std::array<size_t, DiagnosticType::COUNT + 1U>;

class DiagnosticPrinter {
public:
    DiagnosticPrinter() = default;
    NO_COPY_SEMANTIC(DiagnosticPrinter);
    NO_MOVE_SEMANTIC(DiagnosticPrinter);
    virtual ~DiagnosticPrinter() = default;

    virtual void Print(const DiagnosticBase &diagnostic, const std::string &basePath) const = 0;
    virtual void Print(const DiagnosticBase &diagnostic, std::ostream &out, const std::string &basePath) const = 0;
};

class CLIDiagnosticPrinter final : public DiagnosticPrinter {
public:
    CLIDiagnosticPrinter() = default;
    NO_COPY_SEMANTIC(CLIDiagnosticPrinter);
    NO_MOVE_SEMANTIC(CLIDiagnosticPrinter);
    ~CLIDiagnosticPrinter() override = default;

    void Print(const DiagnosticBase &diagnostic, const std::string &basePath) const override;
    void Print(const DiagnosticBase &diagnostic, std::ostream &out, const std::string &basePath) const override;
};

class CustomDiagnosticPrinter final : public DiagnosticPrinter {
public:
    CustomDiagnosticPrinter() = default;
    NO_COPY_SEMANTIC(CustomDiagnosticPrinter);
    NO_MOVE_SEMANTIC(CustomDiagnosticPrinter);
    ~CustomDiagnosticPrinter() override = default;

    void Print(const DiagnosticBase &diagnostic, const std::string &basePath) const override;
    void Print(const DiagnosticBase &diagnostic, std::ostream &out, const std::string &basePath) const override;

private:
    mutable int counter_ {1};
};

class DiagnosticEngine final {
public:
    explicit DiagnosticEngine() : printer_(std::make_unique<CLIDiagnosticPrinter>())
    {
        g_diagnosticEngine = this;
    }
    NO_COPY_SEMANTIC(DiagnosticEngine);
    NO_MOVE_SEMANTIC(DiagnosticEngine);
    ~DiagnosticEngine()
    {
        g_diagnosticEngine = nullptr;
    }

    // NOTE(schernykh): should be removed
    const DiagnosticBase &GetAnyError() const;

    DiagnosticCheckpoint Save() const;

    void Rollback(const DiagnosticCheckpoint &checkpoint);

    void UndoRange(const DiagnosticCheckpoint &from, const DiagnosticCheckpoint &to);

    [[nodiscard]] bool IsAnyError() const noexcept;

    void InsertLog(std::shared_ptr<DiagnosticBase> &&logInfo)
    {
        const size_t slot = IsSuppressedWarning(*logInfo) ? SUPPRESSED_WARNINGS : static_cast<size_t>(logInfo->Type());
        diagnostics_[slot].emplace_back(std::move(logInfo));
    }

    template <typename... T>
    Suggestion *CreateSuggestion(T &&...args)
    {
        return CreateDiagnostic<Suggestion>(std::forward<T>(args)...);
    }

    template <typename... T>
    Diagnostic *LogDiagnostic(T &&...args)
    {
        return LogDiagnostic<Diagnostic>(std::forward<T>(args)...);
    }

    // Make sure locations are accessible before all Programs mentioned in Positions
    // get invalidated.
    void EnsureLocations();

    void ClearDiagnostics()
    {
        for (auto &it : diagnostics_) {
            it.clear();
        }
    }

    // NOTE(schernykh): should be removed
    void Log(ThrowableDiagnostic const &error)
    {
        auto errCopy = error;
        errCopy.EnsureLocation();
        printer_->Print(errCopy, basePath_);
    };

    template <typename... T>
    void LogSyntaxError(T &&...args)
    {
        LogThrowableDiagnostic(DiagnosticType::SYNTAX, std::forward<T>(args)...);
    }
    template <typename... T>
    void LogSemanticError(T &&...args)
    {
        LogThrowableDiagnostic(DiagnosticType::SEMANTIC, std::forward<T>(args)...);
    }
    template <typename... T>
    void LogFatalError(T &&...args)
    {
        LogThrowableDiagnostic(DiagnosticType::FATAL, std::forward<T>(args)...);
    }

    // NOTE(schernykh): should not be able from
    template <typename... T>
    [[noreturn]] void ThrowSyntaxError(T &&...args)
    {
        ThrowDiagnostic(DiagnosticType::SYNTAX, std::forward<T>(args)...);
    }
    template <typename... T>
    [[noreturn]] void ThrowSemanticError(T &&...args)
    {
        ThrowDiagnostic(DiagnosticType::SEMANTIC, std::forward<T>(args)...);
    }
    template <typename... T>
    [[noreturn]] void ThrowFatalError(T &&...args)
    {
        ThrowDiagnostic(DiagnosticType::FATAL, std::forward<T>(args)...);
    }

    void FlushDiagnostic();
    std::string PrintAndFlushErrorDiagnostic();
    void SetWError(bool wError)
    {
        wError_ = wError;
    }

    void SetBasePath(const std::string &basePath)
    {
        basePath_ = basePath;
    }

    void SetPrinter(std::unique_ptr<DiagnosticPrinter> printer)
    {
        printer_ = std::move(printer);
    }

    void CleanDuplicateLog(DiagnosticType type);

    const DiagnosticStorage &GetDiagnosticStorage(size_t slot);

    void FinalizeProgramDiagnostics(const parser::Program &program);

    void FinishCompilation(const public_lib::Context &context);

    static void InitializeSignalHandlers();

private:
    template <typename DIAGNOSTIC, typename... T>
    DIAGNOSTIC *CreateDiagnostic(T &&...args)
    {
        auto diag = std::make_unique<DIAGNOSTIC>(std::forward<T>(args)...);
        if (IsSuppressedWarning(*diag)) {
            diagnostics_[SUPPRESSED_WARNINGS].push_back(std::move(diag));
            return nullptr;
        }
        auto type = diag->Type();
        if constexpr (std::is_same_v<Diagnostic, DIAGNOSTIC>) {
            if (type == DiagnosticType::WARNING) {
                if (diag->Kind() != nullptr &&
                    (diag->Kind()->IsInHardList(diag->File()) || !diag->Kind()->IsInSoftList(diag->File()))) {
                    diag->SetType(DiagnosticType::SEMANTIC);
                    type = DiagnosticType::SEMANTIC;
                }
            }
        }
        diagnostics_[type].push_back(std::move(diag));
        return reinterpret_cast<DIAGNOSTIC *>(diagnostics_[type].back().get());
    }

    template <typename DIAGNOSTIC, typename... T>
    DIAGNOSTIC *LogDiagnostic(T &&...args)
    {
        return CreateDiagnostic<DIAGNOSTIC>(std::forward<T>(args)...);
    }

    template <typename... T>
    ThrowableDiagnostic *LogThrowableDiagnostic(T &&...args)
    {
        return LogDiagnostic<ThrowableDiagnostic>(std::forward<T>(args)...);
    }

    template <typename... T>
    [[noreturn]] void ThrowDiagnostic(T &&...args) const
    {
        Throw(ThrowableDiagnostic {std::forward<T>(args)...});
    }
    [[noreturn]] void Throw(ThrowableDiagnostic diag) const;

    static bool IsSuppressedWarning(DiagnosticBase const &diagnostic);
    bool IsError(DiagnosticType type) const;
    DiagnosticStorage GetAllDiagnostic();
    DiagnosticStorage GetErrorDiagnostic();
    void WriteLog(const DiagnosticBase &error);

private:
    static constexpr size_t SUPPRESSED_WARNINGS = DiagnosticType::COUNT;
    std::array<DiagnosticStorage, std::tuple_size_v<DiagnosticCheckpoint>> diagnostics_;
    std::unique_ptr<DiagnosticPrinter> printer_;
    bool wError_ {false};
    // NOLINTNEXTLINE(readability-redundant-string-init)
    std::string basePath_ {""};
};

}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_DIAGNOSTIC_ENGINE_H
