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

#ifndef ES2PANDA_UTIL_OPTIONS_H
#define ES2PANDA_UTIL_OPTIONS_H

#include "libarkbase/os/file.h"
#include "libarkbase/utils/logger.h"
#include "util/helpers.h"
#include "libarkbase/utils/pandargs.h"
#include "arktsconfig.h"
#include "es2panda.h"

#include <exception>
#include <fstream>
#include <iostream>
#include <variant>

namespace ark::es2panda::util {

namespace extension = gen::extension;
namespace ets_warnings = gen::warnings;

template <class T>
T BaseName(T const &path)
{
    return path.substr(path.find_last_of(ark::os::file::File::GetPathDelim()) + 1);
}

class Options final : public gen::Options {
public:
    explicit Options(std::string_view execPath, util::DiagnosticEngine &diagnosticEngine)
        : gen::Options(std::string(execPath)), diagnosticEngine_(diagnosticEngine)
    {
    }
    NO_COPY_SEMANTIC(Options);
    NO_MOVE_SEMANTIC(Options);
    ~Options() = default;

    bool Parse(Span<const char *const> args);

    ScriptExtension GetExtension() const
    {
        return extension_;
    }

    // NOTE(dkofanov): Replace this getter with something that does 'std::move(parserInputContents_)' as currently it
    // encourages copying of 'parserInputContents_' data.
    std::pair<const char *, size_t> CStrParserInputContents() const
    {
        return std::pair<const char *, size_t> {parserInputContents_.c_str(), parserInputContents_.size()};
    }

    const ArkTsConfig &ArkTSConfig() const
    {
        return *arktsConfig_;
    }

    Logger::Level LogLevel() const
    {
        return logLevel_;
    }

    void DetermineCompilationMode()
    {
        compilationMode_ = IsGenStdlib()         ? CompilationMode::GEN_STD_LIB
                           : IsSimultaneous()    ? (IsIncremental() ? CompilationMode::SIMULTANEOUS_INCREMENTAL
                                                                    : CompilationMode::SIMULTANEOUS)
                           : inputFile_.WasSet() ? CompilationMode::SINGLE_FILE
                                                 : CompilationMode::PROJECT;
    }

    CompilationMode GetCompilationMode() const
    {
        return compilationMode_;
    }

    std::string SourceFileName() const
    {
        return inputFile_.GetValue();
    }

    const std::vector<std::string> &SimultaneousSources() const
    {
        return simultaneousSources_;
    }

    const std::array<bool, gen::ast_verifier::COUNT> &GetAstVerifierWarnings() const
    {
        return verifierWarnings_;
    }
    const std::array<bool, gen::ast_verifier::COUNT> &GetAstVerifierErrors() const
    {
        return verifierErrors_;
    }
    const std::set<std::string> &GetSkipPhases() const
    {
        return skipPhases_;
    }
    const std::set<std::string> &GetDumpBeforePhases() const
    {
        return dumpBeforePhases_;
    }
    const std::set<std::string> &GetDumpEtsSrcBeforePhases() const
    {
        return dumpEtsSrcBeforePhases_;
    }
    const std::set<std::string> &GetDumpAfterPhases() const
    {
        return dumpAfterPhases_;
    }
    const std::set<std::string> &GetDumpEtsSrcAfterPhases() const
    {
        return dumpEtsSrcAfterPhases_;
    }

    bool IsWarningEnabled(uint32_t id) const;

    const std::vector<Warnings> &GetEtsWarningCollection() const
    {
        return etsWarningCollection_;
    }

    bool IsAstVerifierBeforePhases() const
    {
        return astVerifierBeforePhases_ || astVerifierEachPhase_;
    }

    bool IsAstVerifierEachPhase() const
    {
        return astVerifierEachPhase_;
    }

    bool IsAstVerifierAfterPhases() const
    {
        return astVerifierAfterPhases_ || astVerifierEachPhase_;
    }

    bool HasVerifierPhase(std::string_view phase) const
    {
        return astVerifierEachPhase_ || astVerifierPhases_.find(std::string(phase)) != astVerifierPhases_.end();
    }

private:
    template <typename T>
    static bool CallPandArgParser(const std::vector<std::string> &args, T &options,
                                  util::DiagnosticEngine &diagnosticEngine);
    bool CallPandArgParser(const std::vector<std::string> &args);
    bool ParseInputOutput();
    bool DetermineExtension();
    bool ProcessEtsSpecificOptions();
    std::optional<std::unique_ptr<ArkTsConfig>> ParseArktsConfig();
    void InitCompilerOptions();
    void InitAstVerifierOptions();
    void InitializeWarnings();

private:
    ark::PandArg<std::string> inputFile_ {"input", "", "input file"};
    std::vector<std::string> simultaneousSources_;
    std::unique_ptr<ArkTsConfig> arktsConfig_ {};
    ScriptExtension extension_ {ScriptExtension::INVALID};
    CompilationMode compilationMode_ {};
    std::set<std::string> skipPhases_ {};
    std::array<bool, gen::ast_verifier::COUNT> verifierWarnings_ {};
    std::array<bool, gen::ast_verifier::COUNT> verifierErrors_ {};
    bool astVerifierBeforePhases_ {};
    bool astVerifierEachPhase_ {};
    bool astVerifierAfterPhases_ {};
    std::set<std::string> astVerifierPhases_ {};
    std::set<std::string> dumpBeforePhases_ {};
    std::set<std::string> dumpEtsSrcBeforePhases_ {};
    std::set<std::string> dumpAfterPhases_ {};
    std::set<std::string> dumpEtsSrcAfterPhases_ {};
    std::vector<Warnings> etsWarningCollection_ = {};
    std::string parserInputContents_;
    Logger::Level logLevel_ {Logger::Level::ERROR};
    util::DiagnosticEngine &diagnosticEngine_;
};
}  // namespace ark::es2panda::util

#endif  // UTIL_OPTIONS_H
