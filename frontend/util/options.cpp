/**
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "generated/diagnostic.h"
#include "libarkbase/os/filesystem.h"
#include "libarkbase/utils/pandargs.h"
#include "util/arktsconfig.h"
#include "util/diagnostic.h"
#include "util/diagnosticEngine.h"
#include "util/helpers.h"
#include "util/options.h"
#include "util/path.h"
#include "util/ustring.h"

#ifdef PANDA_WITH_BYTECODE_OPTIMIZER
#include "bytecode_optimizer/bytecodeopt_options.h"
#include "compiler/compiler_options.h"
#endif

#ifdef ES2PANDA_COMPILE_BY_GN
#include "generated/es2panda_build_info.h"
#endif

#include <algorithm>
#include <sstream>
#include <utility>

namespace ark::es2panda::util {

static std::string Usage(const ark::PandArgParser &argparser)
{
    std::stringstream ss;

    ss << "Usage: es2panda [OPTIONS] [input file]" << std::endl;
    ss << "       es2panda [OPTIONS] --simultaneous -- file..." << std::endl;
    ss << std::endl;
    ss << "optional arguments:" << std::endl;
    ss << argparser.GetHelpString() << std::endl;
    ss << std::endl;

    return ss.str();
}

static std::string GetVersion()
{
    std::stringstream ss;

    ss << std::endl;
    ss << "  Es2panda Version " << ES2PANDA_VERSION << std::endl;

// add check for PANDA_PRODUCT_BUILD after normal version tracking will be implemented
#ifdef ES2PANDA_DATE
    ss << std::endl;
    ss << "  Configured date: ";
    ss << ES2PANDA_DATE;
#endif  // ES2PANDA_DATE
#ifdef ES2PANDA_HASH
    ss << std::endl;
    ss << "  Last commit hash: ";
    ss << ES2PANDA_HASH;
    ss << std::endl;
#endif  // ES2PANDA_HASH

    return ss.str();
}

static void ReportArgumentError(util::DiagnosticEngine &engine, const ark::PandArgParser &parser)
{
    auto message = parser.GetErrorString();
    if (!message.empty() && message.back() == '\n') {
        message.pop_back();
    }
    engine.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS, {message});
}

template <typename T>
bool Options::CallPandArgParser(const std::vector<std::string> &args, T &options,
                                util::DiagnosticEngine &diagnosticEngine)
{
    ark::PandArgParser parser;
    options.AddOptions(&parser);

    if (!parser.Parse(args)) {
        ReportArgumentError(diagnosticEngine, parser);
        std::cerr << parser.GetHelpString();
        return false;
    }

    if (auto optionsErr = options.Validate(); optionsErr) {
        diagnosticEngine.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS, {optionsErr.value().GetMessage()});
        return false;
    }

    return true;
}

bool Options::CallPandArgParser(const std::vector<std::string> &args)
{
    ark::PandArgParser parser;
    AddOptions(&parser);
    parser.PushBackTail(&inputFile_);
    parser.EnableTail();
    parser.EnableRemainder();
    if (!parser.Parse(args)) {
        ReportArgumentError(diagnosticEngine_, parser);
        return false;
    }
    if (IsHelp()) {
        std::cerr << Usage(parser);
        return false;
    }

    simultaneousSources_ = parser.GetRemainder();
    if (IsDeclarationsOnly()) {
        if (GetDeclarationOutput().empty() || WasSetOutput() || IsParseOnly() || IsIncremental() || IsGenStdlib()) {
            diagnosticEngine_.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS,
                                            {"Use '--declarations-only' with '--declaration-output' and without "
                                             "bytecode, incremental, standard library or parse-only options."});
            return false;
        }
        if (!gen::Options::GetSkipPhases().empty() || !GetExitBeforePhase().empty() || !GetExitAfterPhase().empty()) {
            diagnosticEngine_.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS,
                                            {"Cannot skip phases or exit early with '--declarations-only'."});
            return false;
        }
        // A project or a file list publishes one interface for all its roots.
        if (!inputFile_.WasSet()) {
            SetSimultaneous(true);
        }
    }
    if (!simultaneousSources_.empty() && (!IsSimultaneous() || inputFile_.WasSet() || IsGenStdlib())) {
        diagnosticEngine_.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS,
                                        {"A file list after '--' requires '--simultaneous'. "
                                         "Omit the positional input and '--gen-stdlib'."});
        return false;
    }

    if (auto optionsErr = Validate(); optionsErr) {
        diagnosticEngine_.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS, {optionsErr.value().GetMessage()});
        return false;
    }

    return true;
}

bool Options::ParseInputOutput()
{
    if (compilationMode_ == CompilationMode::SINGLE_FILE) {
        auto contents = ReadSourceFile(SourceFileName(), diagnosticEngine_);
        if (!contents) {
            return false;
        }
        parserInputContents_ = std::move(*contents);
    }

    if (WasSetOutput()) {
        if (GetOutput().empty()) {
            diagnosticEngine_.LogDiagnostic(diagnostic::MISSING_OUTPUT_FILE, DiagnosticMessageParams {});
            return false;
        }
        if (compilationMode_ == CompilationMode::PROJECT) {
            diagnosticEngine_.LogDiagnostic(diagnostic::OUTPUT_IN_PROJECT_BUILD, DiagnosticMessageParams {});
            return false;
        }
    } else if (!SourceFileName().empty() && !IsDeclarationsOnly()) {
        SetOutput(ark::os::RemoveExtension(BaseName(SourceFileName())).append(".abc"));
    }

    return true;
}

bool Options::Parse(Span<const char *const> args)
{
    std::vector<std::string> es2pandaArgs;
    auto argc = args.size();
    for (size_t i = 1; i < argc; i++) {
        es2pandaArgs.emplace_back(args[i]);
    }

    if (!CallPandArgParser(es2pandaArgs)) {
        return false;
    }

    if (IsVersion()) {
        std::cerr << GetVersion();
        return false;
    }
#ifdef PANDA_WITH_BYTECODE_OPTIMIZER
    if ((WasSetBcoCompiler() && !CallPandArgParser(GetBcoCompiler(), ark::compiler::g_options, diagnosticEngine_)) ||
        (WasSetBcoOptimizer() &&
         !CallPandArgParser(GetBcoOptimizer(), ark::bytecodeopt::g_options, diagnosticEngine_))) {
        return false;
    }
#endif

    diagnosticEngine_.SetWError(IsWarningsAsErrors() || IsEtsWarningsWerror());
    DetermineCompilationMode();
    if (!DetermineExtension()) {
        return false;
    }
    if (!ParseInputOutput()) {
        return false;
    }
    if (IsModule()) {
        diagnosticEngine_.LogDiagnostic(diagnostic::UNSUPPORTED_MODULE_OPTION, DiagnosticMessageParams {});
        return false;
    }

    if (WasSetLogLevel()) {
        logLevel_ = Logger::LevelFromString(GetLogLevel());
    }

    InitCompilerOptions();

    return ParseArktsConfig();
}

auto VecToSet(const std::vector<std::string> &v)
{
    return std::set<std::string>(v.begin(), v.end());
}

void Options::InitAstVerifierOptions()
{
    auto initSeverity = [](std::array<bool, gen::ast_verifier::COUNT> *a, const std::vector<std::string> &v) {
        for (const auto &str : v) {
            (*a)[gen::ast_verifier::FromString(str)] = true;
        }
    };
    initSeverity(&verifierWarnings_, gen::Options::GetAstVerifierWarnings());
    initSeverity(&verifierErrors_, gen::Options::GetAstVerifierErrors());

    astVerifierPhases_ = VecToSet(gen::Options::GetAstVerifierPhases());

    if (HasVerifierPhase("before")) {
        astVerifierBeforePhases_ = true;
    }
    if (HasVerifierPhase("each")) {
        astVerifierEachPhase_ = true;
    }
    if (HasVerifierPhase("after")) {
        astVerifierAfterPhases_ = true;
    }
}

void Options::InitCompilerOptions()
{
    skipPhases_ = VecToSet(gen::Options::GetSkipPhases());

    dumpBeforePhases_ = VecToSet(gen::Options::GetDumpBeforePhases());
    dumpEtsSrcBeforePhases_ = VecToSet(gen::Options::GetDumpEtsSrcBeforePhases());
    dumpAfterPhases_ = VecToSet(gen::Options::GetDumpAfterPhases());
    dumpEtsSrcAfterPhases_ = VecToSet(gen::Options::GetDumpEtsSrcAfterPhases());

    InitAstVerifierOptions();

    if (IsEtsWarnings()) {
        InitializeWarnings();
    }
}

void Options::InitializeWarnings()
{
    if (WasSetEtsWarningsBasePath()) {
        diagnosticEngine_.SetBasePath(GetEtsWarningsBasePath());
    }
    diagnosticEngine_.SetBuildSystemFormat(GetEtsWarningsDiagnosticFormat() == "build-system");
    auto processWarningList = [this](const auto &list, bool enabled) {
        for (auto const &name : list) {
            if (name == "subset_aware") {
                enabledWarnings_[Warnings::ANNOTATION_UNUSED_GENERIC_ALIAS_WARN] = enabled;
            } else if (name == "subset_unaware") {
                enabledWarnings_[Warnings::SUGGEST_FINAL] = enabled;
            } else {
                auto warning = ets_warnings::FromString(name);
                ES2PANDA_ASSERT(warning != Warnings::INVALID);
                enabledWarnings_[warning] = enabled;
            }
        }
    };
    processWarningList(GetEtsWarningsEnable(), true);
    processWarningList(GetEtsWarningsDisable(), false);
}

bool Options::IsWarningEnabled(uint32_t id) const
{
    if (!IsEtsSemanticLint() && diagnostic::IsLintWarning(id)) {
        return false;
    }
    if (id == diagnostic::LINT_UNUSED_ALIAS_PARAMETER.Id()) {
        return enabledWarnings_[Warnings::ANNOTATION_UNUSED_GENERIC_ALIAS_WARN];
    }
    if (id == diagnostic::LINT_SUGGEST_FINAL_CLASS.Id() || id == diagnostic::LINT_SUGGEST_FINAL_METHOD.Id()) {
        return enabledWarnings_[Warnings::SUGGEST_FINAL];
    }
    return true;
}

bool Options::DetermineExtension()
{
    // An explicit --extension has already passed option validation.
    extension_ = ScriptExtension::ETS;
    if (compilationMode_ == CompilationMode::PROJECT) {
        return true;
    }
    const auto suffix = SourceFileName().substr(SourceFileName().find_last_of('.') + 1);
    if (WasSetExtension()) {
        if (!SourceFileName().empty() && suffix != gen::Options::GetExtension()) {
            diagnosticEngine_.LogDiagnostic(diagnostic::SOURCE_EXTENSION_MISMATCH,
                                            {suffix, gen::Options::GetExtension()});
        }
    } else if (suffix != "ets" && !(IsDeclarationsOnly() && SourceFileName().empty())) {
        diagnosticEngine_.LogDiagnostic(diagnostic::UNKNOWN_SOURCE_EXTENSION, {SourceFileName()});
        return false;
    }

    std::ifstream inputStream(GetArktsconfig());
    if (inputStream.fail()) {
        diagnosticEngine_.LogDiagnostic(diagnostic::CONFIG_OPEN_FAILED,
                                        util::DiagnosticMessageParams {GetArktsconfig()});
        return false;
    }
    return true;
}

bool Options::ParseArktsConfig()
{
    auto config = std::make_unique<ArkTsConfig>(GetArktsconfig(), diagnosticEngine_);
    if (!config->Parse()) {
        return false;
    }
    if (WasSetStdlib()) {
        if (Helpers::EndsWith(GetStdlib(), ".abc")) {
            diagnosticEngine_.LogDiagnostic(diagnostic::INVALID_COMPILER_ARGUMENTS,
                                            {"Use the standard library's '.etsd' file with '--stdlib'."});
            return false;
        }
        config->FixupWithStdlibOption(GetStdlib());
    }
    config->FixupWithoutStdlibOption();
    arktsConfig_ = std::move(config);
    return true;
}

}  // namespace ark::es2panda::util
