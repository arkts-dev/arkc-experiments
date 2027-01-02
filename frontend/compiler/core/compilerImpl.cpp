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

#include "assembler/assembly-program.h"
#include "ast_verifier/ASTVerifier.h"
#include "checker/checker.h"
#include "checker/types/signature.h"
#include "compiler/core/compileQueue.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/lowering/checkerPhase.h"
#include "compiler/lowering/ets/declGenPhase.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/resolveIdentifiers.h"
#include "compiler/tir/value.h"
#include "es2panda.h"
#include "ir/base/scriptFunction.h"
#include "ir/srcDump.h"
#include "libarkbase/os/filesystem.h"
#include "parser/parser.h"
#include "parser/program/ImportCache.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/eheap.h"
#include "util/outputFiles.h"
#include "util/perfMetrics.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <set>
#include <vector>

namespace ark::es2panda::compiler {

static bool CheckOptionsBeforePhase(const public_lib::Context &context, const std::string &name)
{
    const auto &options = *context.options;
    if (options.GetDumpBeforePhases().count(name) > 0U) {
        std::cout << "Before phase " << name << ":\n";
        std::cout << context.parserProgram->Dump() << std::endl;
    }

    if (options.GetDumpEtsSrcBeforePhases().count(name) > 0U) {
        std::cout << "Before phase " << name << " ets source:\n";
        std::cout << ir::SrcDumper::DumpEtsSrc(context.parserProgram->Ast()) << std::endl;
    }

    return options.GetExitBeforePhase() == name;
}

static void HandleGenerateDecl(public_lib::Context *context, parser::Program *program, const std::string &outputPath)
{
    auto text = ir::Declgen(context).Generate(*program);
    if (!context->outputs->Write(outputPath, text) || !context->options->IsStoreDeclarationCacheDirectlyInMemory()) {
        return;
    }
    // Both the program and the import key's original backing storage expire before publication.
    auto name = std::string(program->GetImportInfo().Key());
    context->outputs->OnPublish(
        [cache = context->importCache, key = std::move(name), text = std::move(text)]() mutable {
            cache->Store(key, util::ModuleKind::CACHE_DECL, "", std::move(text));
        });
}

static bool CheckOptionsAfterPhase(const public_lib::Context &context, const std::string &name)
{
    const auto &options = *context.options;
    if (options.GetDumpAfterPhases().count(name) > 0U) {
        std::cout << "After phase " << name << ":\n";
        std::cout << context.parserProgram->Dump() << std::endl;
    }

    if (options.GetDumpEtsSrcAfterPhases().count(name) > 0U) {
        std::cout << "After phase " << name << " ets source:\n";
        std::cout << ir::SrcDumper::DumpEtsSrc(context.parserProgram->Ast()) << std::endl;
    }

    return options.GetExitAfterPhase() == name;
}

static void GenDeclsForStdlib(public_lib::Context *context)
{
    ES2PANDA_ASSERT(context->options->IsGenStdlib());
    context->parserProgram->GetExternalDecls()->Visit([context](parser::SourceProgram *extProgram) {
        // NOTE(dkofanov): #32416 'ImportPathManager::FormEtscacheFilePath' should be used instead.
        std::string path = std::string(extProgram->ModuleName()) + std::string(util::ImportPathManager::CACHE_SUFFIX);
        if (context->options->WasSetGenerateDeclPath()) {
            // NOTE: "/" at the end needed because of bug in GetParentDir
            auto parentDir = ark::os::GetParentDir(context->options->GetGenerateDeclPath() + "/");
            ark::os::CreateDirectories(parentDir);
            path = parentDir.append("/").append(path);
        }

        auto res = ir::Declgen(context).Generate(*extProgram);
        std::ignore = context->outputs->Write(path, res);
    });
}

// NOTE(dkofanov): #32416 'ImportPathManager::FormEtscacheFilePath' should be used instead.
static std::string ResolveDeclsOutputPath(const public_lib::Context &context)
{
    if (!context.options->WasSetGenerateDeclPath()) {
        return ark::os::RemoveExtension(util::BaseName(context.options->SourceFileName()))
            .append(util::ImportPathManager::CACHE_SUFFIX);
    }
    return context.options->GetGenerateDeclPath();
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic
static bool RunVerifierAndPhases(public_lib::Context *context)
{
    const auto &options = *context->options;
    const auto verifierEachPhase = options.IsAstVerifierEachPhase();

    ast_verifier::ASTVerifier verifier(*context);
    verifier.Before();

    bool afterCheckerPhase = false;
    while (auto phase = context->phaseManager->NextPhase()) {
        const auto name = std::string {phase->Name()};
        if (options.IsParseOnly() && phase->Name() == ResolveIdentifiers::NAME) {
            return false;
        }
        if (name == "plugins-after-check") {
            afterCheckerPhase = true;
        }
        ES2PANDA_PERF_EVENT_SCOPE("@phases/" + name);

        if (options.GetSkipPhases().count(name) > 0) {
            continue;
        }

        if (CheckOptionsBeforePhase(*context, name)) {
            return false;
        }
        if (!phase->Apply(context)) {
            context->state = public_lib::Stage::FAILED;
            return false;
        }
        if (CheckOptionsAfterPhase(*context, name)) {
            return false;
        }

        if (verifier.IntroduceNewInvariants(phase->Name());
            verifierEachPhase || options.HasVerifierPhase(phase->Name())) {
            verifier.Verify(phase->Name());
        }

        // Stop lowerings processing after Checker phase if any error happened.
        if (afterCheckerPhase && context->diagnosticEngine->IsAnyError()) {
            return false;
        }

        if (options.IsGenerateDeclEnabled() && name == compiler::CheckerPhase::NAME &&
            !context->diagnosticEngine->IsAnyError()) {
            if (options.IsGenStdlib()) {
                GenDeclsForStdlib(context);
            } else {
                HandleGenerateDecl(context, context->parserProgram, ResolveDeclsOutputPath(*context));
            }
        }
        if (options.IsDeclarationsOnly() && name == DeclGenPhase::NAME) {
            break;
        }
    }

    verifier.After();
    return true;
}

static void MarkAsLowered(public_lib::Context *ctx)
{
    ctx->parserProgram->GetExternalDecls()->Visit([](auto *extProg) {
        if (!extProg->IsASTLowered()) {
            extProg->MarkASTAsLowered();
        }
    });
}

struct OutputModule {
    const parser::Program *owner;
    std::vector<CompileQueue::Function> functions;
};

// The binder registers executable scopes, including generated methods without
// a syntax body. Validate the entire schedule before creating the first output.
static bool ScheduleFunctions(const public_lib::Context &context, std::vector<OutputModule> &outputs)
{
    const auto *main = context.parserProgram;
    const bool incremental = context.options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL;
    std::unordered_map<std::string_view, size_t> byModule;
    if (incremental) {
        ES2PANDA_ASSERT(main->Binder()->Program() == main && main->Is<util::ModuleKind::SIMULT_MAIN>());
        for (const auto &[path, program] : main->GetExternalDecls()->Direct()) {
            ES2PANDA_ASSERT(program->IsBuiltSimultaneously());
            byModule.emplace(program->GetImportInfo().Key(), outputs.size());
            outputs.push_back({program, {}});
        }
    } else {
        outputs.push_back({main, {}});
        outputs.front().functions.reserve(context.bodies.size());
    }

    auto reject = [&](const ir::ScriptFunction *function, std::string message) {
        message += " before emission of " + function->Scope()->InternalName().Mutf8();
        context.diagnosticEngine->LogDiagnostic(diagnostic::POSTCONDITION_FAILED, {message}, function->Start());
        return false;
    };
    // Static and instance methods can have the same mangled name.
    std::unordered_map<util::StringView, const ir::ScriptFunction *> statics;
    std::unordered_map<util::StringView, const ir::ScriptFunction *> instances;
    auto entriesFor = [&](const ir::ScriptFunction *function) -> auto &
    {
        return function->Signature()->HasSignatureFlag(checker::SignatureFlags::STATIC) ? statics : instances;
    };
    for (const auto *scope : main->Binder()->FunctionScopes()) {
        const auto *function = scope->Node()->AsScriptFunction();
        if (!context.ShouldEmit(function)) {
            continue;
        }
        auto it = context.bodies.find(function);
        if (it == context.bodies.end() || it->second == nullptr) {
            return reject(function, "missing typed function body");
        }
        auto layout = context.entryLayouts.find(function);
        const auto *entry = layout == context.entryLayouts.end() ? nullptr : layout->second;
        if (scope != function->Scope() || !it->second->MatchesEntry(function, entry)) {
            return reject(function, "incompatible typed entry");
        }
        if (!entriesFor(function).emplace(scope->InternalName(), function).second) {
            return reject(function, "duplicate typed entry");
        }
        size_t index = 0;
        if (incremental) {
            auto target = byModule.find(scope->DeclaringProgram()->ModuleRoot()->GetImportInfo().Key());
            if (target == byModule.end()) {
                return reject(function, "missing output module");
            }
            index = target->second;
        }
        outputs[index].functions.push_back({scope, it->second});
    }
    if (statics.size() + instances.size() != context.bodies.size()) {
        for (auto const &[function, body] : context.bodies) {
            auto const &entries = entriesFor(function);
            auto it = entries.find(function->Scope()->InternalName());
            if (context.ShouldEmit(function) && (it == entries.end() || it->second != function)) {
                return reject(function, "unscheduled typed entry");
            }
        }
    }
    return true;
}

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> EmitProgram(const public_lib::Context &context,
                                                                              CompileQueue &queue)
{
    ES2PANDA_PERF_SCOPE("@EmitProgram");
    EHeap::ReadOnlyScope readOnly;
    std::vector<OutputModule> outputs;
    if (!ScheduleFunctions(context, outputs)) {
        return {};
    }

    const bool incremental = context.options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL;
    std::vector<Emitter::RecordSource> sources;
    context.parserProgram->GetExternalDecls()->Visit([&](const auto *program) {
        sources.push_back({program, incremental || !context.IsCompilationInput(program)});
    });
    const auto *checker = context.GetChecker();
    const auto *paths = context.parser->GetImportPathManager();
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> programs;
    programs.reserve(outputs.size());
    for (const auto &output : outputs) {
        Emitter emitter(*context.options, *checker->GetGlobalTypesHolder(), checker->Constants());
        queue.CompileFunctions(emitter, output.functions);
        auto program = emitter.EmitRecords(output.owner, sources);
        programs.emplace(paths->FormAbcFilePath(output.owner->GetImportInfo()), std::move(program));
    }
    return programs;
}
static void ParseInputs(public_lib::Context *context)
{
    ES2PANDA_PERF_SCOPE("@phases/ParseInputs");
    if (context->options->GetCompilationMode() >= CompilationMode::SIMULTANEOUS) {
        context->parser->ParseInSimultMode();
    } else {
        context->parser->ParseGlobal();
    }
}

static void AppendDepfilePath(std::string &line, std::string_view path)
{
    // Ninja 1.11 splits paths at apostrophes and keeps a backslash before
    // an escaped one. Omit the working directory if it contains the quote.
    const auto quote = path.find('\'');
    if (quote != std::string_view::npos) {
        const auto prefix = os::GetCurrentWorkingDirectory() + "/";
        if (quote < prefix.size() && path.substr(0, prefix.size()) == prefix) {
            path.remove_prefix(prefix.size());
        }
    }
    for (char c : path) {
        if (c == ' ' || c == '#' || c == ':') {
            line += '\\';
        } else if (c == '$') {
            line += '$';
        }
        line += c;
    }
}

static void WriteSourceDependencies(public_lib::Context *context)
{
    const auto &path = context->options->GetSourceDepfile();
    if (path.empty()) {
        return;
    }
    // Explicit inputs and binaries are already known to the driver. Source
    // parts are dependencies even when the root is itself an explicit input.
    std::set<std::string_view> sources;
    auto collect = [&](const parser::Program *program) {
        if (!context->IsCompilationInput(program)) {
            sources.insert(program->AbsoluteName().Utf8());
        }
        for (auto *part : program->ModuleSources()) {
            sources.insert(part->AbsoluteName().Utf8());
        }
    };
    using Kind = util::ModuleKind;
    collect(context->parserProgram);
    context->parserProgram->GetExternalDecls()->Visit<Kind::MODULE, Kind::SOURCE_DECL>(collect);
    std::string line;
    const auto &options = *context->options;
    AppendDepfilePath(line, options.IsDeclarationsOnly() ? options.GetDeclarationOutput() : options.GetOutput());
    line += ':';
    for (auto source : sources) {
        line += ' ';
        AppendDepfilePath(line, source);
    }
    line += '\n';
    std::ignore = context->outputs->Write(path, line);
}

static bool ParseAndRunPhases(public_lib::Context *context)
{
    ES2PANDA_ASSERT(context->parserProgram == nullptr);
    ES2PANDA_PERF_SCOPE("@phases");
    ParseInputs(context);
    ES2PANDA_ASSERT(context->parserProgram != nullptr);

    // Phase termination and internal errors can return false without emitting diagnostics.
    ES2PANDA_ASSERT(context->parserProgram->Binder() != nullptr);
    if (!RunVerifierAndPhases(context)) {
        return false;
    }

    if (context->diagnosticEngine->CompilationFailed()) {
        return false;
    }
    WriteSourceDependencies(context);
    return !context->diagnosticEngine->IsAnyError();
}

static void ClearContext(public_lib::Context *context)
{
    context->options = nullptr;
    context->parser = nullptr;
    context->ClearChecker();
    context->phaseManager = nullptr;
    context->parserProgram = nullptr;
}

static std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> Compile(const CompilationUnit &unit,
                                                                                  CompilerImpl *compilerImpl,
                                                                                  public_lib::Context *context)
{
    context->options = &unit.options;

    compiler::PhaseManager phaseManager;
    context->phaseManager = &phaseManager;

    context->plugins = &compilerImpl->Plugins();

    context->sourceFile = &unit.input;
    auto parser = parser::Parser(context, static_cast<parser::ParserStatus>(unit.rawParserStatus));
    context->parser = &parser;

    context->diagnosticEngine = &unit.diagnosticEngine;
    context->SetChecker(context->CreateChecker());

    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> res = {};
    if (ParseAndRunPhases(context) && !unit.options.IsDeclarationsOnly()) {
        MarkAsLowered(context);
        res = EmitProgram(*context, *compilerImpl->Queue());
        if (unit.options.IsDumpPerfMetrics()) {
            DumpMemoryUsage(context, res);
        }
    }

    context->diagnosticEngine->FinishCompilation(*context);
    ClearContext(context);
    return res;
}

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> CompilerImpl::Compile(const CompilationUnit &unit,
                                                                                         public_lib::Context *context)
{
    context->importCache = importCache_;
    return compiler::Compile(unit, this, context);
}

void CompilerImpl::DumpAsm(const ark::pandasm::Program *prog)
{
    Emitter::DumpAsm(prog);
}

std::string CompilerImpl::GetPhasesList()
{
    std::stringstream ss;
    compiler::PhaseManager phaseManager;
    while (auto phase = phaseManager.NextPhase()) {
        ss << " " << phase->Name() << std::endl;
    }
    return ss.str();
}

}  // namespace ark::es2panda::compiler
