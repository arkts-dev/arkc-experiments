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
#include "checker/semanticAnalyzer.h"
#include "compiler/core/astCompiler.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/compileQueue.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/lowering/checkerPhase.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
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

#include <vector>

namespace ark::es2panda::compiler {

void CompilerImpl::HandleContextLiterals(public_lib::Context *context)
{
    auto *emitter = context->emitter;

    uint32_t index = 0;
    for (const auto &buff : context->contextLiterals) {
        emitter->AddLiteralBuffer(buff, index++);
    }

    emitter->LiteralBufferIndex() += context->contextLiterals.size();
}

void CompilerImpl::CompileFunctions(public_lib::Context *context)
{
    HandleContextLiterals(context);

    queue_.Schedule(context);

    auto *emitter = context->emitter;
    /* Main thread can also be used instead of idling */
    queue_.Consume();
    queue_.Wait([emitter](CompileJob *job) { emitter->AddProgramElement(job->GetProgramElement()); });
}

static public_lib::Context::CodeGenCb MakeCompileJob()
{
    return [](public_lib::Context *context, varbinder::FunctionScope *scope,
              compiler::ProgramElement *programElement) -> void {
        {
            if (!compiler::FunctionEmitter::IsEmissionRequired(scope->Node()->AsScriptFunction(),
                                                               context->parserProgram)) {
                return;
            }
        }
        compiler::RegSpiller regSpiller;
        auto allocator = ScopedAllocatorsManager::CreateAllocator();
        AstCompiler astcompiler;
        compiler::CodeGen cg(&allocator, &regSpiller, context, std::make_tuple(scope, programElement, &astcompiler));
        compiler::FunctionEmitter funcEmitter(&cg, programElement);
        funcEmitter.Generate();
    };
}

static bool CheckOptionsBeforePhase(const public_lib::Context &context, const std::string &name)
{
    const auto &options = *context.config->options;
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
    dumper.GetDeclgen()->Run();
    dumper.DumpExports();

    ir::AstNode const *root = program->Ast();
    std::string res = MethodBridgeDeclarationHeader({&root, 1U});
    dg.DumpImports(res);
    res += dumper.Str();

    std::string_view textToWrite;
    if (context->config->options->IsStoreDeclarationCacheDirectlyInMemory()) {
        textToWrite = context->Imports().Get<parser::CacheType::SOURCES>().PromoteExistingEntryToLowdeclaration(program->GetImportInfo(), std::move(res));
    } else {
        textToWrite = res;
    }

    WriteStringToFile(context, outputPath, textToWrite);
}

static bool CheckOptionsAfterPhase(const public_lib::Context &context, const std::string &name)
{
    const auto &options = *context.config->options;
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
    ES2PANDA_ASSERT(context->config->options->IsGenStdlib());
    context->parserProgram->GetExternalDecls()->Visit([context](parser::PackageProgram *extProgram) {
        ir::Declgen dg {context};
        ir::SrcDumper dumper {&dg};
        std::vector<ir::AstNode const *> roots;
        ES2PANDA_ASSERT(!extProgram->GetUnmergedPackagePrograms().empty());
        // NOTE(dkofanov): stdlib is not merged yet, but should be in 'PackageImplicitImport' lowering.
        for (const auto *fraction : extProgram->GetUnmergedPackagePrograms()) {
            roots.push_back(fraction->Ast());
            fraction->Ast()->Dump(&dumper);
        }
        dumper.GetDeclgen()->Run();
        dumper.DumpExports();

        // NOTE(dkofanov): #32416 'ImportPathManager::FormEtscacheFilePath' should be used instead.
        std::string path = std::string(extProgram->ModuleName()) + std::string(util::ImportPathManager::CACHE_SUFFIX);
        if (context->config->options->WasSetGenerateDeclPath()) {
            // NOTE: "/" at the end needed because of bug in GetParentDir
            auto parentDir = ark::os::GetParentDir(context->config->options->GetGenerateDeclPath() + "/");
            ark::os::CreateDirectories(parentDir);
            path = parentDir.append("/").append(path);
        }

        std::string res = MethodBridgeDeclarationHeader({roots.data(), roots.size()});
        dg.DumpImports(res);
        res += dumper.Str();

        WriteStringToFile(context, path, std::move(res));
    });
}

// NOTE(dkofanov): #32416 'ImportPathManager::FormEtscacheFilePath' should be used instead.
static std::string ResolveDeclsOutputPath(const public_lib::Context &context)
{
    if (!context.config->options->WasSetGenerateDeclPath()) {
        return ark::os::RemoveExtension(util::BaseName(context.config->options->SourceFileName()))
            .append(util::ImportPathManager::CACHE_SUFFIX);
    }
    return context.config->options->GetGenerateDeclPath();
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic
static bool RunVerifierAndPhases(public_lib::Context *context)
{
    const auto &options = *context->config->options;
    const auto verifierEachPhase = options.IsAstVerifierEachPhase();

    ast_verifier::ASTVerifier verifier(*context);
    verifier.Before();

    bool afterCheckerPhase = false;
    while (auto phase = context->phaseManager->NextPhase()) {
        const auto name = std::string {phase->Name()};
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
            context->state = ES2PANDA_STATE_ERROR;
            return false;
        }
        // ResolveIdentifiers keeps its parse-only dump actions, but binding/checking must not run.
        if (options.IsParseOnly() && phase->Name() == ResolveIdentifiers::NAME) {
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

static std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> EmitProgram(CompilerImpl *compilerImpl,
                                                                                      public_lib::Context *context)
{
    ES2PANDA_PERF_SCOPE("@EmitProgram");
    compilerImpl->CompileFunctions(context);

    if ((context->config->options->GetCompilationMode() == CompilationMode::SIMULTANEOUS_INCREMENTAL)) {
        return context->emitter->EmitRecordsSimultIncMode();
    }

    context->emitter->EmitRecords();
    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> res;
    auto &imd = context->parserProgram->GetImportInfo();
    res.emplace(context->parser->GetImportPathManager()->FormAbcFilePath(imd),
                std::unique_ptr<pandasm::Program>(context->emitter->DumpDebugInfo()));
    return res;
}

static bool ParseAndRunPhases(public_lib::Context *context)
{
    ES2PANDA_ASSERT(context->parserProgram == nullptr);
    ES2PANDA_PERF_SCOPE("@phases");

    if (context->config->options->GetCompilationMode() >= CompilationMode::SIMULTANEOUS) {
        if (!context->sourceFile->filePath.empty()) {
            context->sourceFileNames.emplace_back(os::GetAbsolutePath(context->sourceFile->filePath));
        } else if (auto compilationList = FindProjectSources(context->config->options->ArkTSConfig());
                   !compilationList.empty()) {
            for (auto &[src, _] : compilationList) {
                context->sourceFileNames.push_back(os::GetAbsolutePath(src));
            }
        }

        if (context->sourceFileNames.empty()) {
            context->diagnosticEngine->LogDiagnostic(diagnostic::NO_INPUT, util::DiagnosticMessageParams {});
            return false;
        }
        context->parser->ParseInSimultMode();
    } else {
        context->parser->ParseGlobal();
    }
    ES2PANDA_ASSERT(context->parserProgram != nullptr);

    // Phase termination and internal errors can return false without emitting diagnostics.
    ES2PANDA_ASSERT(context->parserProgram->Binder() != nullptr);
    if (!RunVerifierAndPhases(context)) {
        return false;
    }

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

    context->config = nullptr;
    context->parser = nullptr;
    context->ClearChecker();
    context->phaseManager = nullptr;
    context->parserProgram = nullptr;
    context->emitter = nullptr;
}

// NOTE(dkofanov): should be alligned with the public-lib context initialization and processing.
static std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> Compile(const CompilationUnit &unit,
                                                                                  CompilerImpl *compilerImpl,
                                                                                  public_lib::Context *context)
{
    auto config = public_lib::ConfigImpl {};
    context->config = &config;
    context->config->options = &unit.options;

    auto phaseManager = compiler::PhaseManager(context);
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
    context->codeGenCb = MakeCompileJob();

    auto emitter = compiler::Emitter(context);
    context->emitter = &emitter;

    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> res = {};
    try {
        if (ParseAndRunPhases(context)) {
            MarkAsLowered(context);
            res = EmitProgram(compilerImpl, context);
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
    auto phaseManager = compiler::PhaseManager(nullptr);
    while (auto phase = phaseManager.NextPhase()) {
        ss << " " << phase->Name() << std::endl;
    }
    return ss.str();
}

}  // namespace ark::es2panda::compiler
