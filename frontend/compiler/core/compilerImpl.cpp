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
#include "compiler/core/compileQueue.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/lowering/checkerPhase.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/resolveIdentifiers.h"
#include "es2panda.h"
#include "ir/srcDump.h"
#include "parser/parser.h"
#include "parser/program/ImportCache.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/eheap.h"
#include "util/perfMetrics.h"
#include "varbinder/binder.h"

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

static void WriteStringToFile(public_lib::Context *context, const std::string &outputPath, std::string_view contents)
{
    std::ofstream outFile(outputPath);
    if (!outFile.is_open()) {
        context->diagnosticEngine->LogFatalError(diagnostic::OPEN_FAILED, util::DiagnosticMessageParams {outputPath},
                                                 lexer::SourcePosition());
        return;
    }

    outFile << contents;
    outFile.close();
}

void HandleGenerateDecl(public_lib::Context *context, const parser::Program *program, const std::string &outputPath)
{
    ir::Declgen dg {context};
    ir::SrcDumper dumper {&dg};
    program->Ast()->Dump(&dumper);
    dumper.DumpExports(*program);
    dumper.GetDeclgen()->Run();

    auto res = dg.Header(*program) + dumper.Str();

    std::string_view textToWrite;
    if (context->options->IsStoreDeclarationCacheDirectlyInMemory()) {
        textToWrite = context->Imports().Get<parser::CacheType::SOURCES>().PromoteExistingEntryToLowdeclaration(program->GetImportInfo(), std::move(res));
    } else {
        textToWrite = res;
    }

    WriteStringToFile(context, outputPath, textToWrite);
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
        ir::Declgen dg {context};
        ir::SrcDumper dumper {&dg};
        extProgram->Ast()->Dump(&dumper);
        dumper.DumpExports(*extProgram);
        dumper.GetDeclgen()->Run();

        // NOTE(dkofanov): #32416 'ImportPathManager::FormEtscacheFilePath' should be used instead.
        std::string path = std::string(extProgram->ModuleName()) + std::string(util::ImportPathManager::CACHE_SUFFIX);
        if (context->options->WasSetGenerateDeclPath()) {
            // NOTE: "/" at the end needed because of bug in GetParentDir
            auto parentDir = ark::os::GetParentDir(context->options->GetGenerateDeclPath() + "/");
            ark::os::CreateDirectories(parentDir);
            path = parentDir.append("/").append(path);
        }

        auto res = dg.Header(*extProgram) + dumper.Str();

        WriteStringToFile(context, path, std::move(res));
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

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> EmitProgram(public_lib::Context *context)
{
    ES2PANDA_PERF_SCOPE("@EmitProgram");
    if (!context->queue->CompileFunctions(context)) {
        return {};
    }

    if (context->options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL) {
        return context->emitter->EmitRecordsSimultIncMode();
    }

    context->emitter->EmitRecords();
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> res;
    auto &imd = context->parserProgram->GetImportInfo();
    res.emplace(context->parser->GetImportPathManager()->FormAbcFilePath(imd),
                std::unique_ptr<pandasm::Program>(context->emitter->DumpDebugInfo()));
    return res;
}

static void ParseInputs(public_lib::Context *context)
{
    ES2PANDA_PERF_SCOPE("@phases/ParseInputs");
    if (context->options->GetCompilationMode() >= CompilationMode::SIMULTANEOUS) {
        if (!context->sourceFile->filePath.empty()) {
            context->sourceFileNames.emplace_back(os::GetAbsolutePath(context->sourceFile->filePath));
        }
        for (auto const &file : context->options->SimultaneousSources()) {
            context->sourceFileNames.emplace_back(os::GetAbsolutePath(file));
        }
        context->parser->ParseInSimultMode();
    } else {
        context->parser->ParseGlobal();
    }
}

static void AppendDepfilePath(std::string &line, std::string_view path)
{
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
    // The build graph owns the binary inputs. Only source dependencies discovered
    // while resolving imports need additional edges.
    std::set<std::string_view> sources;
    using Kind = util::ModuleKind;
    context->parserProgram->GetExternalDecls()->Visit<false, Kind::MODULE, Kind::SOURCE_DECL>([&](auto *program) {
        if (!context->IsCompilationInput(program)) {
            sources.insert(program->AbsoluteName().Utf8());
        }
    });
    std::string line;
    AppendDepfilePath(line, context->options->GetOutput());
    line += ':';
    for (auto source : sources) {
        line += ' ';
        AppendDepfilePath(line, source);
    }
    line += '\n';
    WriteStringToFile(context, path, line);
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

static void ResetLineIndexCaches(public_lib::Context *context)
{
    if (context->parserProgram == nullptr) {
        return;
    }

    context->parserProgram->ResetLineIndexCache();
    context->parserProgram->GetExternalDecls()->Visit([](auto *extProgram) { extProgram->ResetLineIndexCache(); });
}

static void ClearContext(public_lib::Context *context)
{
    ResetLineIndexCaches(context);

    context->options = nullptr;
    context->parser = nullptr;
    context->ClearChecker();
    context->phaseManager = nullptr;
    context->parserProgram = nullptr;
    context->emitter = nullptr;
}

static std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> Compile(const CompilationUnit &unit,
                                                                                  CompilerImpl *compilerImpl,
                                                                                  public_lib::Context *context)
{
    context->options = &unit.options;

    compiler::PhaseManager phaseManager;
    context->phaseManager = &phaseManager;

    context->queue = compilerImpl->Queue();
    context->plugins = &compilerImpl->Plugins();

    // NOTE(dkofanov): #32416 eliminate 'SourceFile' and 'CompilationUnit'
    context->input = unit.input.source;
    context->sourceFileName = unit.input.filePath;
    context->sourceFile = &unit.input;
    auto parser = parser::Parser(context, static_cast<parser::ParserStatus>(unit.rawParserStatus));
    context->parser = &parser;

    context->diagnosticEngine = &unit.diagnosticEngine;
    context->SetChecker(context->CreateChecker());

    auto emitter = compiler::Emitter(context);
    context->emitter = &emitter;

    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> res = {};
    try {
        if (ParseAndRunPhases(context)) {
            MarkAsLowered(context);
            res = EmitProgram(context);
        }
    } catch (util::ThrowableDiagnostic &e) {
        context->diagnosticEngine->FinishCompilation(*context);
        e.EnsureLocation();
        ClearContext(context);
        throw e;
    }

    context->diagnosticEngine->FinishCompilation(*context);
    ClearContext(context);
    return res;
}

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> CompilerImpl::Compile(const CompilationUnit &unit,
                                                                                         public_lib::Context *context)
{
    context->importCaches = importCaches_;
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
