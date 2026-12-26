/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/checker.h"
#include "checker/semanticAnalyzer.h"
#include "compiler/core/compileQueue.h"
#include "compiler/core/compilerImpl.h"
#include "compiler/core/emitter.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/phase.h"
#include "compiler/lowering/util.h"
#include "es2panda.h"
#include "es2panda_lib.h"
#include "generated/es2panda_lib/es2panda_lib_include.inc"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/srcDump.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "parser/context/parserContext.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "util/diagnostic.h"
#include "util/eheap.h"
#include "util/generateBin.h"
#include "util/options.h"
#include "util/perfMetrics.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

#include <cstddef>
#include <cstdint>
#include <cstring>

// NOLINTBEGIN

namespace ark::es2panda::public_lib {

static const char *ETSCACHE_SUFFIX = ".etscache";
static const char *DECL_ETS_SUFFIX = ".d.ets";

struct TokenTypeToStr final {
    lexer::TokenType token;
    char const *str;
};

[[maybe_unused]] static lexer::TokenType StrToToken(TokenTypeToStr const *table, char const *str)
{
    // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
    for (auto *tp = table; tp->str != nullptr; tp++) {
        if (strcmp(str, tp->str) == 0) {
            return tp->token;
        }
    }
    ES2PANDA_UNREACHABLE();
}

[[maybe_unused]] static char const *TokenToStr(TokenTypeToStr const *table, lexer::TokenType token)
{
    // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
    for (auto *tp = table; tp->str != nullptr; tp++) {
        if (tp->token == token) {
            return tp->str;
        }
    }
    ES2PANDA_UNREACHABLE();
}

static char *StringViewToCString(ArenaAllocator *allocator, std::string_view const utf8)
{
    // NOLINTBEGIN(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
    if (!utf8.empty() && (utf8.back() == '\0')) {
        // Avoid superfluous allocation.
        return const_cast<char *>(utf8.data());
    }
    char *res = reinterpret_cast<char *>(allocator->Alloc(utf8.size() + 1));
    if (!utf8.empty()) {
        [[maybe_unused]] auto err = memmove_s(res, utf8.size() + 1, utf8.cbegin(), utf8.size());
        ES2PANDA_ASSERT(err == EOK);
    }
    res[utf8.size()] = '\0';
    return res;
    // NOLINTEND(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
}

[[maybe_unused]] static char *StringViewToCString(ArenaAllocator *allocator, util::StringView const sv)
{
    return StringViewToCString(allocator, sv.Utf8());
}

[[maybe_unused]] static char *StdStringToCString(ArenaAllocator *allocator, std::string str)
{
    // NOLINTBEGIN(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
    char *res = reinterpret_cast<char *>(allocator->Alloc(str.length() + 1));
    [[maybe_unused]] auto err = memcpy_s(res, str.length() + 1, str.c_str(), str.length() + 1);
    ES2PANDA_ASSERT(err == EOK);
    return res;
    // NOLINTEND(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
}

[[maybe_unused]] static char *UStringToCString(ArenaAllocator *allocator, util::UString const sv)
{
    return StringViewToCString(allocator, sv.View());
}

[[maybe_unused]] static es2panda_variantDoubleCharArrayBool EnumMemberResultToEs2pandaVariant(
    ArenaAllocator *allocator, varbinder::EnumMemberResult variant)
{
    // NOLINTBEGIN(cppcoreguidelines-pro-type-union-access)
    // NOLINTBEGIN(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
    es2panda_variantDoubleCharArrayBool es2panda_variant;
    es2panda_variant.index = static_cast<int>(variant.index());
    switch (es2panda_variant.index) {
        case es2panda_variantIndex::CAPI_DOUBLE:
            es2panda_variant.variant.d = std::get<double>(variant);
            break;
        case es2panda_variantIndex::CAPI_CHAR:
            es2panda_variant.variant.c = StringViewToCString(allocator, std::get<util::StringView>(variant));
            break;
        case es2panda_variantIndex::CAPI_BOOL:
            es2panda_variant.variant.b = std::get<bool>(variant);
            break;
        default:
            break;
    }
    return es2panda_variant;
    // NOLINTEND(cppcoreguidelines-pro-bounds-pointer-arithmetic, readability-simplify-subscript-expr)
    // NOLINTEND(cppcoreguidelines-pro-type-union-access)
}

[[maybe_unused]] static char const *ArenaStrdup(ArenaAllocator *allocator, char const *src)
{
    size_t len = strlen(src);
    char *res = reinterpret_cast<char *>(allocator->Alloc(len + 1));
    [[maybe_unused]] auto err = memmove_s(res, len + 1, src, len);
    ES2PANDA_ASSERT(err == EOK);

    // NOLINTNEXTLINE(cppcoreguidelines-pro-bounds-pointer-arithmetic)
    res[len] = '\0';
    return res;
}

extern "C" void MemInitialize()
{
    if (ScopedAllocatorsManager::IsInitialized()) {
        return;
    }
    ScopedAllocatorsManager::Initialize();
}

extern "C" es2panda_Config *CreateConfig(int args, char const *const *argv)
{
    MemInitialize();
    auto diagnosticEngine = new util::DiagnosticEngine();
    auto *options = new util::Options(argv[0], *diagnosticEngine);
    if (!options->Parse(Span(argv, args))) {
        return nullptr;
    }
    ark::Logger::ComponentMask mask {};
    mask.set(ark::Logger::Component::ES2PANDA);
    ark::Logger::InitializeStdLogging(options->LogLevel(), mask);

    auto *res = new ConfigImpl;
    res->options = options;
    res->diagnosticEngine = diagnosticEngine;
    return reinterpret_cast<es2panda_Config *>(res);
}

extern "C" __attribute__((unused)) void ResetCounters()
{
    // ABI compatibility: generated names now belong to each compilation.
    // A process-wide reset must not affect another live compilation.
}

extern "C" void DestroyConfigControl(es2panda_Config *config, bool logFlag)
{
    auto *cfg = reinterpret_cast<ConfigImpl *>(config);
    if (cfg == nullptr) {
        return;
    }

    if (cfg->options->IsDumpPerfMetrics()) {
        util::DumpPerfMetrics();
    }
    delete cfg->options;
    if (logFlag) {
        cfg->diagnosticEngine->FlushDiagnostic();
    } else {
        cfg->diagnosticEngine->ClearDiagnostics();
    }
    delete cfg->diagnosticEngine;
    delete cfg;
    ark::Logger::Destroy();
    ResetCounters();
}

extern "C" void DestroyConfig(es2panda_Config *config)
{
    DestroyConfigControl(config, true);
}

extern "C" const es2panda_Options *ConfigGetOptions(es2panda_Config *config)
{
    auto options = reinterpret_cast<ConfigImpl *>(config)->options;
    return reinterpret_cast<const es2panda_Options *>(options);
}

static void InitializeContext(Context *res)
{
    res->importCaches = res->config->importCaches;
    res->phaseManager = new compiler::PhaseManager(res);
    res->queue = new compiler::CompileQueue(res->config->options->GetThread());

    res->parser = new parser::Parser(res, parser::ParserStatus::NO_OPTS);

    res->SetChecker(res->CreateChecker());

    res->emitter = new compiler::Emitter(res);
    res->state = ES2PANDA_STATE_NEW;
}

static Context *InitContext(es2panda_Config *config)
{
    auto *cfg = reinterpret_cast<ConfigImpl *>(config);
    auto *res = new Context;
    if (cfg == nullptr) {
        res->errorMessage = "Config is nullptr.";
        res->state = ES2PANDA_STATE_ERROR;
        return res;
    }

    if (cfg->options->GetExtension() != ScriptExtension::ETS) {
        res->errorMessage = "Invalid extension. Plugin API supports only ETS.";
        res->state = ES2PANDA_STATE_ERROR;
        res->diagnosticEngine = cfg->diagnosticEngine;
        return res;
    }

    res->config = cfg;
    res->diagnosticEngine = cfg->diagnosticEngine;
    return res;
}

[[maybe_unused]] static es2panda_Context *CreateContext(es2panda_Config *config, std::string &&source,
                                                        const char *fileName)
{
    auto res = InitContext(config);
    if (res->state == ES2PANDA_STATE_ERROR) {
        return reinterpret_cast<es2panda_Context *>(res);
    }
    auto *cfg = reinterpret_cast<ConfigImpl *>(config);

    res->input = std::move(source);
    res->sourceFileName = fileName;
    res->sourceFile = new SourceFile(res->sourceFileName, res->input, cfg->options->IsModule());
    res->eheapScope = new EHeap::Scope();
    res->allocator = EHeap::NewAllocator().release();

    InitializeContext(res);
    return reinterpret_cast<es2panda_Context *>(res);
}

[[maybe_unused]] static std::stringstream ReadFile(char const *sourceFileName, Context *&res)
{
    std::ifstream inputStream;
    inputStream.open(sourceFileName);
    if (inputStream.fail()) {
        res = new Context;
        res->errorMessage = "Failed to open file: ";
        res->errorMessage.append(sourceFileName);
    }
    std::stringstream ss;
    ss << inputStream.rdbuf();
    if (inputStream.fail()) {
        res = new Context;
        res->errorMessage = "Failed to read file: ";
        res->errorMessage.append(sourceFileName);
    }
    return ss;
}

extern "C" __attribute__((unused)) es2panda_Context *CreateContextFromMultiFile(es2panda_Config *config,
                                                                                char const *sourceFileNames)
{
    return CreateContext(config, "", sourceFileNames);
}

extern __attribute__((unused)) es2panda_Context *CreateContextSimultaneousMode(es2panda_Config *config,
                                                                               int fileNamesCount,
                                                                               char const *const *fileNames)
{
    auto res = InitContext(config);
    if (res->state == ES2PANDA_STATE_ERROR) {
        return reinterpret_cast<es2panda_Context *>(res);
    }
    auto *cfg = reinterpret_cast<ConfigImpl *>(config);

    ES2PANDA_ASSERT(cfg->options->IsSimultaneous());

    Span<const char *const> files(fileNames, fileNamesCount);
    for (const char *file : files) {
        res->sourceFileNames.emplace_back(std::string {file});
    }

    res->input = "";
    res->sourceFileName = "";
    res->sourceFile = new SourceFile(res->sourceFileName, res->input, cfg->options->IsModule());
    res->eheapScope = new EHeap::Scope();
    res->allocator = EHeap::NewAllocator().release();

    InitializeContext(res);
    return reinterpret_cast<es2panda_Context *>(res);
}

extern __attribute__((unused)) es2panda_Context *CreateContextGenerateAbcForExternalSourceFiles(
    es2panda_Config *config, int fileNamesCount, char const *const *fileNames)
{
    reinterpret_cast<ConfigImpl *>(config)->diagnosticEngine->LogDiagnostic(
        diagnostic::DEPRECATED_PUBLIC_API, util::DiagnosticMessageParams {__FUNCTION__});
    return CreateContextSimultaneousMode(config, fileNamesCount, fileNames);
}

[[maybe_unused]] static Context *Parse(Context *ctx)
{
    if (ctx->state != ES2PANDA_STATE_NEW) {
        ctx->state = ES2PANDA_STATE_ERROR;
        ctx->errorMessage = "Bad state at entry to Parse, needed NEW";
        return ctx;
    }

    ctx->phaseManager->Reset();
    ES2PANDA_PERF_SCOPE("@Parser");

    if (ctx->config->options->IsSimultaneous()) {
        ES2PANDA_ASSERT(ctx->parserProgram == nullptr);
        ctx->parser->ParseInSimultMode();
    } else {
        ES2PANDA_ASSERT(ctx->parserProgram == nullptr);
        ctx->parser->ParseGlobal();
    }
    ES2PANDA_ASSERT(ctx->parserProgram != nullptr);

    ctx->state = ES2PANDA_STATE_PARSED;
    return ctx;
}

[[maybe_unused]] static Context *Bind(Context *ctx)
{
    if (ctx->state < ES2PANDA_STATE_PARSED) {
        ctx = Parse(ctx);
    }
    if (ctx->state == ES2PANDA_STATE_ERROR) {
        return ctx;
    }

    ES2PANDA_ASSERT(ctx->state == ES2PANDA_STATE_PARSED);
    while (auto phase = ctx->phaseManager->NextPhase()) {
        if (phase->Name() == "plugins-after-bind") {
            break;
        }
        if (!phase->Apply(ctx)) {
            ctx->state = ES2PANDA_STATE_ERROR;
            return ctx;
        }
    }
    ctx->state = ES2PANDA_STATE_BOUND;
    return ctx;
}

[[maybe_unused]] static Context *Check(Context *ctx)
{
    if (ctx->state < ES2PANDA_STATE_PARSED) {
        ctx = Parse(ctx);
    }

    if (ctx->state == ES2PANDA_STATE_ERROR) {
        return ctx;
    }

    ES2PANDA_ASSERT(ctx->state >= ES2PANDA_STATE_PARSED && ctx->state < ES2PANDA_STATE_CHECKED);
    while (auto phase = ctx->phaseManager->NextPhase()) {
        if (phase->Name() == "plugins-after-check") {
            break;
        }
        ES2PANDA_PERF_EVENT_SCOPE("@phases/" + std::string(phase->Name()));
        if (!phase->Apply(ctx)) {
            ctx->state = ES2PANDA_STATE_ERROR;
            return ctx;
        }
    }
    ctx->state = !ctx->diagnosticEngine->IsAnyError() ? ES2PANDA_STATE_CHECKED : ES2PANDA_STATE_ERROR;
    return ctx;
}

static bool CanDriveContext(Context *ctx)
{
    if (ctx == nullptr) {
        return false;
    }
    // Only the CLI installs a plug-in list. Native hooks borrow that
    // compilation context while the CLI owns its phase cursor and storage.
    if (ctx->plugins == nullptr) {
        return true;
    }
    if (ctx->state != ES2PANDA_STATE_ERROR) {
        ctx->GetChecker()->LogTypeError("A native plugin cannot drive or destroy its compiler context.", lexer::SourcePosition {});
        ctx->state = ES2PANDA_STATE_ERROR;
    }
    return false;
}

static void ReleaseCompilerMemory(Context *ctx)
{
    if (ctx->emitter == nullptr) {
        return;
    }
    if (ctx->diagnosticEngine != nullptr) {
        ctx->diagnosticEngine->FinishCompilation(*ctx);
    }
    delete ctx->emitter;
    ctx->emitter = nullptr;
    delete ctx->parser;
    ctx->parser = nullptr;
    delete ctx->queue;
    ctx->queue = nullptr;
    delete ctx->sourceFile;
    ctx->sourceFile = nullptr;
    delete ctx->phaseManager;
    ctx->phaseManager = nullptr;
    ctx->parserProgram = nullptr;
    ctx->ClearChecker();
    delete ctx->allocator;
    ctx->allocator = nullptr;
    delete ctx->eheapScope;
    ctx->eheapScope = nullptr;
}

extern "C" void FreeCompilerPartMemory(es2panda_Context *context)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    if (CanDriveContext(ctx)) {
        ReleaseCompilerMemory(ctx);
    }
}

[[maybe_unused]] static Context *Lower(Context *ctx)
{
    if (ctx->state < ES2PANDA_STATE_CHECKED) {
        ctx = Check(ctx);
    }

    if (ctx->state == ES2PANDA_STATE_ERROR) {
        return ctx;
    }

    ES2PANDA_ASSERT(ctx->state == ES2PANDA_STATE_CHECKED);
    while (auto phase = ctx->phaseManager->NextPhase()) {
        ES2PANDA_PERF_EVENT_SCOPE("@phases/" + std::string(phase->Name()));
        if (!phase->Apply(ctx) || ctx->diagnosticEngine->IsAnyError()) {
            ctx->state = ES2PANDA_STATE_ERROR;
            return ctx;
        }
    }

    ctx->parserProgram->GetExternalDecls()->Visit([](auto *extProgram) {
        if (!extProgram->IsASTLowered()) {
            extProgram->MarkASTAsLowered();
        }
    });
    ctx->state = ES2PANDA_STATE_LOWERED;

    return ctx;
}

[[maybe_unused]] static Context *GenerateAsm(Context *ctx)
{
    if (ctx->state < ES2PANDA_STATE_LOWERED) {
        ctx = Lower(ctx);
    }

    if (ctx->state == ES2PANDA_STATE_ERROR) {
        return ctx;
    }

    ES2PANDA_ASSERT(ctx->state == ES2PANDA_STATE_LOWERED);

    ctx->output = compiler::EmitProgram(ctx);
    ctx->state = !ctx->diagnosticEngine->IsAnyError() ? ES2PANDA_STATE_ASM_GENERATED : ES2PANDA_STATE_ERROR;
    return ctx;
}

[[maybe_unused]] static Context *GenerateBin(Context *ctx)
{
    if (ctx->state < ES2PANDA_STATE_ASM_GENERATED) {
        ctx = GenerateAsm(ctx);
    }

    if (ctx->state == ES2PANDA_STATE_ERROR) {
        return ctx;
    }

    ES2PANDA_ASSERT(ctx->state == ES2PANDA_STATE_ASM_GENERATED);

    auto reporter = [ctx](const diagnostic::DiagnosticKind &kind, const util::DiagnosticMessageParams &params) {
        ctx->diagnosticEngine->LogDiagnostic(kind, params);
    };
    util::GenerateBinaryFiles(ctx->output, *ctx->config->options, reporter);
    ctx->state = !ctx->diagnosticEngine->IsAnyError() ? ES2PANDA_STATE_BIN_GENERATED : ES2PANDA_STATE_ERROR;
    return ctx;
}

extern "C" __attribute__((unused)) es2panda_Context *ProceedToState(es2panda_Context *context,
                                                                    es2panda_ContextState state)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    // A completed stage cannot be replayed. In particular a request for
    // CHECKED must never make the lowered tree writable again.
    if (!CanDriveContext(ctx) || ctx->state == ES2PANDA_STATE_ERROR || ctx->state >= state) {
        return context;
    }
    if (ctx->allocator == nullptr && ctx->state < ES2PANDA_STATE_ASM_GENERATED) {
        ctx->state = ES2PANDA_STATE_ERROR;
        ctx->errorMessage = "The compiler context has been released.";
        return context;
    }
    switch (state) {
        case ES2PANDA_STATE_PARSED:
            ctx = Parse(ctx);
            break;
        case ES2PANDA_STATE_BOUND:
            ctx = Bind(ctx);
            break;
        case ES2PANDA_STATE_CHECKED:
            ctx = Check(ctx);
            break;
        case ES2PANDA_STATE_LOWERED:
            ctx = Lower(ctx);
            break;
        case ES2PANDA_STATE_ASM_GENERATED:
            ctx = GenerateAsm(ctx);
            break;
        case ES2PANDA_STATE_BIN_GENERATED:
            ctx = GenerateBin(ctx);
            break;
        default:
            ctx->errorMessage = "It does not make sense to request stage";
            ctx->state = ES2PANDA_STATE_ERROR;
            break;
    }

    if (ctx->config != nullptr) {
        ctx->config->diagnosticEngine->EnsureLocations();
    }

    return reinterpret_cast<es2panda_Context *>(ctx);
}

extern "C" __attribute__((unused)) void DestroyContext(es2panda_Context *context)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    if (!CanDriveContext(ctx)) {
        return;
    }
    ReleaseCompilerMemory(ctx);
    delete ctx;
}

extern "C" __attribute__((unused)) es2panda_ContextState ContextState(es2panda_Context *context)
{
    auto *s = reinterpret_cast<Context *>(context);
    return s->state;
}

extern "C" __attribute__((unused)) es2panda_Program *ContextProgram(es2panda_Context *context)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    return reinterpret_cast<es2panda_Program *>(ctx->parserProgram);
}

// NOTE(dkofanov): 'Program **' should be 'Program *'.
using ExternalSourceEntry = std::pair<char *, parser::Program *>;

extern "C" __attribute__((unused)) es2panda_ExternalSource **ProgramExternalSources(es2panda_Context *context,
                                                                                    es2panda_Program *program,
                                                                                    size_t *lenP)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    auto *allocator = ctx->allocator;
    auto *vec = allocator->New<ArenaVector<ExternalSourceEntry *>>(allocator->Adapter());

    // NOTE(dkofanov): only ctx->parserProgram has non-empty externalSources.
    auto programE2p = reinterpret_cast<parser::Program *>(program);
    programE2p->GetExternalDecls()->Visit([vec, allocator](auto *extProgram) {
        auto key = StringViewToCString(allocator, extProgram->GetImportInfo().ModuleName());
        vec->emplace_back(allocator->New<ExternalSourceEntry>(key, extProgram));
    });

    *lenP = vec->size();
    return reinterpret_cast<es2panda_ExternalSource **>(vec->data());
}

extern "C" __attribute__((unused)) char const *ExternalSourceName(es2panda_ExternalSource *eSource)
{
    auto *entry = reinterpret_cast<ExternalSourceEntry *>(eSource);
    return entry->first;
}

extern "C" __attribute__((unused)) es2panda_Program **ExternalSourcePrograms(es2panda_ExternalSource *eSource,
                                                                             size_t *lenP)
{
    auto *entry = reinterpret_cast<ExternalSourceEntry *>(eSource);
    *lenP = 1;
    return reinterpret_cast<es2panda_Program **>(&entry->second);
}

extern "C" void AstNodeForEach(es2panda_AstNode *ast, void (*func)(es2panda_AstNode *, void *), void *arg)
{
    auto *node = reinterpret_cast<ir::AstNode *>(ast);
    func(ast, arg);
    node->IterateRecursively([=](ir::AstNode *child) { func(reinterpret_cast<es2panda_AstNode *>(child), arg); });
}

// After lowering, source nodes are available for inspection, but emission
// can already depend on a verified typed body. Rechecking an edit here
// cannot replay the consumed lowering phases.
static bool CanModifyAst(es2panda_Context *context, es2panda_AstNode *modified = nullptr)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    if (ctx == nullptr || ctx->state == ES2PANDA_STATE_ERROR) {
        return false;
    }
    if (ctx->allocator == nullptr) {
        ctx->state = ES2PANDA_STATE_ERROR;
        ctx->errorMessage = "The compiler context has been released.";
        return false;
    }
    if (ctx->state >= ES2PANDA_STATE_LOWERED || ctx->bodyTransforms != nullptr || !ctx->entryLayouts.empty()) {
        auto const *message = ctx->state >= ES2PANDA_STATE_LOWERED
                                  ? "The syntax tree is read-only after lowering."
                                  : "The syntax tree is read-only after a typed transformation.";
        ctx->state = ES2PANDA_STATE_ERROR;
        auto pos = modified != nullptr ? reinterpret_cast<ir::AstNode *>(modified)->Start() : lexer::SourcePosition {};
        ctx->GetChecker()->LogTypeError(message, pos);
        return false;
    }
    return true;
}

template <typename T>
static es2panda_AstNode *CreateNumberLiteral(es2panda_Context *ctx, T value)
{
    if (!CanModifyAst(ctx)) {
        return nullptr;
    }
    auto number = ark::es2panda::lexer::Number(value);
    auto allocator = reinterpret_cast<Context *>(ctx)->allocator;
    auto node = allocator->New<ir::NumberLiteral>(number);
    return reinterpret_cast<es2panda_AstNode *>(node);
}

static const es2panda_DiagnosticStorage *GetDiagnostics(es2panda_Context *context, size_t etype)
{
    auto ctx = reinterpret_cast<Context *>(context);
    auto type = static_cast<util::DiagnosticType>(etype);
    return reinterpret_cast<const es2panda_DiagnosticStorage *>(&ctx->diagnosticEngine->GetDiagnosticStorage(type));
}

extern "C" const es2panda_DiagnosticStorage *GetPluginWarnings(es2panda_Context *context)
{
    return GetDiagnostics(context, util::DiagnosticType::PLUGIN_WARNING);
}

extern "C" void AstNodeRecheck(es2panda_Context *ctx, es2panda_AstNode *node)
{
    if (!CanModifyAst(ctx, node)) {
        return;
    }
    ES2PANDA_PERF_SCOPE("@Recheck");
    auto E2pNode = reinterpret_cast<ir::AstNode *>(node);
    auto context = reinterpret_cast<Context *>(ctx);
    auto varbinder = context->parserProgram->Binder();
    auto checker = context->GetChecker();
    auto phaseManager = context->phaseManager;
    if (E2pNode->IsScriptFunction() ||
        E2pNode->FindChild([](ir::AstNode *n) { return n->IsScriptFunction(); }) != nullptr) {
        while (!E2pNode->IsProgram()) {
            E2pNode = E2pNode->Parent();
        }
    }
    const bool completed = compiler::Recheck(phaseManager, varbinder, checker, E2pNode);
    context->state =
        completed && !context->diagnosticEngine->IsAnyError() ? ES2PANDA_STATE_CHECKED : ES2PANDA_STATE_ERROR;
    return;
}

#include "generated/es2panda_lib/es2panda_lib_impl.inc"

// Keep the pinned plugin's for-of ABI. The syntax tree has only synchronous loops.
extern "C" es2panda_AstNode *CreateForOfStatement(es2panda_Context *context, es2panda_AstNode *left,
                                                  es2panda_AstNode *right, es2panda_AstNode *body, bool isAwait)
{
    if (!CanModifyAst(context)) {
        return nullptr;
    }
    auto *ctx = reinterpret_cast<Context *>(context);
    if (isAwait) {
        auto position = left != nullptr ? reinterpret_cast<ir::AstNode *>(left)->Start() : lexer::SourcePosition {};
        ctx->diagnosticEngine->LogDiagnostic(diagnostic::FOR_AWAIT_UNSUPPORTED, util::DiagnosticMessageParams {},
                                             position);
        ctx->state = ES2PANDA_STATE_ERROR;
        return nullptr;
    }
    auto *node = ctx->Allocator()->New<ir::ForOfStatement>(reinterpret_cast<ir::AstNode *>(left),
                                                           reinterpret_cast<ir::Expression *>(right),
                                                           reinterpret_cast<ir::Statement *>(body));
    return reinterpret_cast<es2panda_AstNode *>(node);
}

extern "C" bool ForOfStatementIsAwaitConst([[maybe_unused]] es2panda_Context *context,
                                           [[maybe_unused]] es2panda_AstNode *classInstance)
{
    return false;
}

// Opaque annotations retain semantic terms. The legacy clone slot shares the
// term; compiler-owned type construction is not a plugin copy operation.
extern "C" es2panda_Type *TypeClone(es2panda_Context *context, es2panda_Type *classInstance)
{
    auto *checker = reinterpret_cast<Context *>(context)->GetChecker();
    checker->Types().CheckType(reinterpret_cast<checker::Type *>(classInstance));
    return classInstance;
}

// The legacy C handle carries no const qualifier. It remains an observation of
// an immutable semantic record; no mutable C++ signature escapes this boundary.
extern "C" es2panda_Signature *ScriptFunctionSignature([[maybe_unused]] es2panda_Context *context,
                                                       es2panda_AstNode *classInstance)
{
    auto const *function = reinterpret_cast<ir::AstNode const *>(classInstance)->AsScriptFunction();
    return const_cast<es2panda_Signature *>(reinterpret_cast<es2panda_Signature const *>(function->Signature()));
}

// The plugin still supplies a block. Source calls carry a regular lambda
// from parsing onward, including when a plugin supplies the syntax.
extern "C" void CallExpressionSetTrailingBlock(es2panda_Context *context, es2panda_AstNode *classInstance,
                                                es2panda_AstNode *block)
{
    if (!CanModifyAst(context, classInstance)) {
        return;
    }
    auto *call = reinterpret_cast<ir::CallExpression *>(classInstance);
    if (auto *program = const_cast<parser::Program *>(call->Program()); program != nullptr) {
        program->SetProgramModified(true);
    }
    if (block == nullptr) {
        call->SetTrailingLambda(nullptr);
        return;
    }
    auto *ctx = reinterpret_cast<Context *>(context);
    auto *allocator = ctx->Allocator();
    auto *body = reinterpret_cast<ir::BlockStatement *>(block);
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                          ir::ScriptFunctionFlags::ARROW});
    auto *lambda = ctx->AllocNode<ir::ArrowFunctionExpression>(function, allocator);
    function->SetRange(body->Range());
    lambda->SetRange(body->Range());
    call->SetTrailingLambda(lambda);
}

extern "C" es2panda_AstNode *CallExpressionTrailingBlockConst([[maybe_unused]] es2panda_Context *context,
                                                              es2panda_AstNode *classInstance)
{
    auto *lambda = reinterpret_cast<ir::CallExpression const *>(classInstance)->TrailingLambda();
    return lambda == nullptr ? nullptr : reinterpret_cast<es2panda_AstNode *>(lambda->Function()->Body());
}

extern "C" bool AstNodeIsStaticConst([[maybe_unused]] es2panda_Context *context, es2panda_AstNode *classInstance)
{
    auto *node = reinterpret_cast<const ir::AstNode *>(classInstance);
    return node->HasAnyModifier(ir::ModifierFlags::STATIC);
}

extern "C" char *AstNodeDumpEtsSrcConst(es2panda_Context *context, es2panda_AstNode *classInstance)
{
    auto *allocator = reinterpret_cast<Context *>(context)->allocator;
    auto *node = reinterpret_cast<const ir::AstNode *>(classInstance);
    return StdStringToCString(allocator, ir::SrcDumper::DumpEtsSrc(node));
}

extern "C" es2panda_AstNode *DeclarationFromIdentifier([[maybe_unused]] es2panda_Context *ctx, es2panda_AstNode *node)
{
    auto E2pNode = reinterpret_cast<ir::Identifier *>(node);
    return reinterpret_cast<es2panda_AstNode *>(compiler::DeclarationFromIdentifier(E2pNode));
}

static bool HandleMultiFileModeTemplate(
    Context *ctxImpl, const std::string &outputPath,
    const std::function<std::pair<bool, const std::string>(const std::string &)> &findPath,
    const std::function<bool(const std::string &, const std::string &)> &compare)
{
    std::pair<bool, const std::string> pair = findPath(outputPath);
    if (!pair.first) {
        return false;
    }

    for (auto [_, prog] : ctxImpl->parserProgram->GetExternalDecls()->Direct()) {
        if (prog == nullptr || !prog->IsBuiltSimultaneously()) {
            continue;
        }

        // 'ImportPathManager::FormEtscacheFilePath' should be used instead:
        std::string inputRelativeDir = ark::os::RemoveExtension(prog->AbsoluteName().Mutf8());
        if (compare(inputRelativeDir, pair.second)) {
            compiler::HandleGenerateDecl(ctxImpl, prog, outputPath);
            return !ctxImpl->diagnosticEngine->IsAnyError();
        }
    }
    return false;
}

// #28937 Will be removed after binary import support is fully implemented.
[[maybe_unused]] static bool HandleMultiFileMode(Context *ctxImpl, const std::string &outputPath)
{
    if (util::StringView(outputPath).EndsWith(ETSCACHE_SUFFIX)) {
        auto findPathFunc = [](const std::string &path) -> std::pair<bool, const std::string> {
            return std::pair<bool, const std::string>(true, ark::os::RemoveExtension(path));
        };

        auto compareFunc = [](const std::string &path1, const std::string &path2) -> bool {
            return util::StringView(path1).EndsWith(path2);
        };

        return HandleMultiFileModeTemplate(ctxImpl, outputPath, findPathFunc, compareFunc);
    }

    if (util::StringView(outputPath).EndsWith(DECL_ETS_SUFFIX)) {
        auto findPathFunc = [ctxImpl](const std::string &path) -> std::pair<bool, const std::string> {
            /**
             * path = declgenV2OutPath + /direct1/direct2/file.d.ets
             * relativePath = /direct1/direct2/file.d.ets
             * relativePath = package/direct1/direct2/file.d.ets
             * relativePath = package/direct1/direct2/file
             */
            const util::Options &options = *ctxImpl->config->options;
            const auto &arktsConfig = options.ArkTSConfig();
            const std::string &declgenV2OutPath = arktsConfig.DeclgenV2OutPath();
            if (!util::StringView(path).StartsWith(declgenV2OutPath)) {
                return std::pair<bool, const std::string>(false, path);
            }

            std::string relativePath = path.substr(declgenV2OutPath.length());
            relativePath = arktsConfig.Package() + relativePath;
            relativePath = ark::os::RemoveExtension(relativePath);
            relativePath = ark::os::RemoveExtension(relativePath);

            return std::pair<bool, const std::string>(true, relativePath);
        };

        auto compareFunc = [](const std::string &path1, const std::string &path2) -> bool {
            return util::StringView(path1).EndsWith(path2);
        };
        return HandleMultiFileModeTemplate(ctxImpl, outputPath, findPathFunc, compareFunc);
    }

    return false;
}

extern "C" void InsertETSImportDeclarationAndParse(es2panda_Context *context, es2panda_Program *program,
                                                   es2panda_AstNode *importDeclaration)
{
    auto *ctx = reinterpret_cast<Context *>(context);
    if (!CanModifyAst(context, importDeclaration)) {
        return;
    }
    auto *parserProgram = reinterpret_cast<parser::Program *>(program);
    auto *importDeclE2p = reinterpret_cast<ir::ResolvedImportDeclaration *>(importDeclaration);

    auto &stmt = parserProgram->Ast()->StatementsForUpdates();
    bool hasUseStatic = !stmt.empty() && stmt.front()->IsExpressionStatement();
    if (hasUseStatic) {
        auto *expansion = stmt.front()->AsExpressionStatement()->GetExpression();
        hasUseStatic = hasUseStatic && expansion->IsStringLiteral() &&
                       expansion->AsStringLiteral()->Str() == compiler::Signatures::STATIC_PROGRAM_FLAG;
    }
    size_t insertIndex = hasUseStatic ? 1 : 0;

    stmt.insert(stmt.begin() + insertIndex, importDeclE2p);
    importDeclE2p->SetParent(parserProgram->Ast());

    ctx->parser->ParseSources();

    for ([[maybe_unused]] auto *specific : importDeclE2p->Specifiers()) {
        ES2PANDA_ASSERT(specific->Parent() != nullptr);
    }
}

es2panda_Impl g_impl = {
    ES2PANDA_LIB_VERSION,

    MemInitialize,
    nullptr,  // ReservedManualSlot1
    CreateConfig,
    DestroyConfig,
    nullptr,  // ReservedManualSlot4
    nullptr,  // ReservedManualSlot5
    ConfigGetOptions,
    nullptr,  // ReservedManualSlot7
    nullptr,  // ReservedManualSlot8
    nullptr,  // ReservedManualSlot9
    nullptr,  // ReservedManualSlot10
    nullptr,  // ReservedManualSlot11
    CreateContextGenerateAbcForExternalSourceFiles,
    CreateContextSimultaneousMode,
    nullptr,  // ReservedManualSlot14
    ProceedToState,
    DestroyContext,
    nullptr,  // ReservedManualSlot17
    nullptr,  // ReservedManualSlot18
    ContextState,
    nullptr,  // ReservedManualSlot20
    ContextProgram,
    ProgramExternalSources,
    nullptr,  // ReservedManualSlot23
    ExternalSourceName,
    ExternalSourcePrograms,
    AstNodeForEach,
    nullptr,  // ReservedManualSlot27
    nullptr,  // ReservedManualSlot28
    nullptr,  // ReservedManualSlot29
    nullptr,  // ReservedManualSlot30
    CreateNumberLiteral<int32_t>,
    nullptr,  // ReservedManualSlot32
    nullptr,  // ReservedManualSlot33
    nullptr,  // ReservedManualSlot34
    nullptr,  // ReservedManualSlot35
    nullptr,  // ReservedManualSlot36
    nullptr,  // ReservedManualSlot37
    nullptr,  // ReservedManualSlot38
    nullptr,  // ReservedManualSlot39
    nullptr,  // ReservedManualSlot40
    nullptr,  // ReservedManualSlot41
    nullptr,  // ReservedManualSlot42
    nullptr,  // ReservedManualSlot43
    nullptr,  // ReservedManualSlot44
    nullptr,  // ReservedManualSlot45
    nullptr,  // ReservedManualSlot46
    nullptr,  // ReservedManualSlot47
    nullptr,  // ReservedManualSlot48
    nullptr,  // ReservedManualSlot49
    nullptr,  // ReservedManualSlot50
    nullptr,  // ReservedManualSlot51
    nullptr,  // ReservedManualSlot52
    nullptr,  // ReservedManualSlot53
    nullptr,  // ReservedManualSlot54
    nullptr,  // ReservedManualSlot55
    nullptr,  // ReservedManualSlot56
    nullptr,  // ReservedManualSlot57
    nullptr,  // ReservedManualSlot58
    nullptr,  // ReservedManualSlot59
    nullptr,  // ReservedManualSlot60
    nullptr,  // ReservedManualSlot61
    AstNodeRecheck,
    nullptr,  // ReservedManualSlot63
    nullptr,  // ReservedManualSlot64
    DeclarationFromIdentifier,
    nullptr,  // ReservedManualSlot66
    nullptr,  // ReservedManualSlot67
    nullptr,  // ReservedManualSlot68
    nullptr,  // ReservedManualSlot69
    nullptr,  // ReservedManualSlot70
    nullptr,  // ReservedManualSlot71
    nullptr,  // ReservedManualSlot72
    nullptr,  // ReservedManualSlot73
    nullptr,  // ReservedManualSlot74
    nullptr,  // ReservedManualSlot75
    nullptr,  // ReservedManualSlot76
    nullptr,  // ReservedManualSlot77
    nullptr,  // ReservedManualSlot78
    InsertETSImportDeclarationAndParse,
    nullptr,  // ReservedManualSlot80
    nullptr,  // ReservedManualSlot81
    nullptr,  // ReservedManualSlot82
    nullptr,  // ReservedManualSlot83
    nullptr,  // ReservedManualSlot84
    FreeCompilerPartMemory,
    ResetCounters,
    nullptr,  // ReservedManualSlot87

#include "generated/es2panda_lib/es2panda_lib_list.inc"

};

}  // namespace ark::es2panda::public_lib

extern "C" es2panda_Impl const *es2panda_GetImpl(int version)
{
    if (version != ES2PANDA_LIB_VERSION) {
        return nullptr;
    }
    return &ark::es2panda::public_lib::g_impl;
}

// NOLINTEND
