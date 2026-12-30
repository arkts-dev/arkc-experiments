/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "assembler/assembly-type.h"
#include "es2panda.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "importPathManager.h"
#include "ir/ets/module.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/module/importDeclaration.h"
#include "ir/statement.h"
#include "lexer/lexer.h"
#include "libarkbase/os/filesystem.h"
#include "libarkbase/utils/logger.h"
#include "libarkfile/class_data_accessor-inl.h"
#include "libarkfile/file-inl.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "schemaMetadataGenerated.h"
#include "util/arktsconfig.h"
#include "util/diagnostic.h"
#include "util/diagnosticEngine.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/outputFiles.h"
#include "util/path.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <fstream>
#include <memory>
#include <string_view>
#include <utility>

#ifndef PANDA_TARGET_MOBILE
#if __has_include(<filesystem>)
#include <filesystem>

namespace fs = std::filesystem;
#elif __has_include(<experimental/filesystem>)
#include <experimental/filesystem>

namespace fs = std::experimental::filesystem;
#endif
#endif

namespace ark::es2panda::parser {

template <util::ModuleKind KIND>
ProgramAdapter<KIND> *Program::New(const util::ImportInfo &importInfo, public_lib::Context *context)
{
    varbinder::Binder *actualVB = nullptr;
    if (context->parserProgram == nullptr) {
        ES2PANDA_ASSERT(context->parserProgram == nullptr);
        actualVB = context->Allocator()->New<varbinder::Binder>(context);
    } else {
        actualVB = context->parserProgram->Binder();
    }
    ES2PANDA_ASSERT(actualVB != nullptr);
    return context->Allocator()->New<ProgramAdapter<KIND>>(importInfo, context->Allocator(), actualVB);
}
}  // namespace ark::es2panda::parser

namespace ark::es2panda::util {

static std::string ExtractMnameFromPandafile(const panda_file::File &pf, const panda_file::File::EntityId &classId)
{
    return pandasm::Type::FromDescriptor(utf::Mutf8AsCString(pf.GetStringData(classId).data)).GetPandasmName();
}

const ArkTsConfig &ImportPathManager::ArkTSConfig() const
{
    return ctx_.options->ArkTSConfig();
}

DiagnosticEngine *ImportPathManager::DE() const
{
    return ctx_.diagnosticEngine;
}

parser::Program *ImportPathManager::GetGlobalProgram() const
{
    return ctx_.parserProgram;
}

parser::Program *ImportPathManager::LoadDependency(parser::Program *importer, std::string_view locator)
{
    srcPos_ = importer->Ast()->Start();
    auto info = ResolvePath(importer, locator);
    return info.IsValid() ? LoadProgram(&info) : nullptr;
}

parser::Program *ImportPathManager::ResolveImport(parser::Program *importer, const ir::AstNode &source)
{
    srcPos_ = source.Start();
    const auto *root = importer->ModuleRoot();
    const auto name = source.IsModuleName() ? source.AsModuleName()->Name().Utf8() : std::string_view {};
    if (!name.empty() && root->HasModuleDeclaration() && root->ModuleName() == name && !ctx_.options->IsGenStdlib()) {
        DE()->LogDiagnostic(diagnostic::SELF_IMPORT, DiagnosticMessageParams {}, srcPos_);
        return nullptr;
    }
    auto info = name.empty() ? ResolvePath(importer, *source.AsStringLiteral()) : ResolveModule(name);
    if (!info.IsValid()) {
        ES2PANDA_ASSERT(DE()->IsAnyError());
        return nullptr;
    }

    auto *target = LoadProgram(&info, name);
    if (target != nullptr && !ctx_.options->IsGenStdlib() && target == SearchResolved(root->GetImportInfo())) {
        DE()->LogDiagnostic(diagnostic::SELF_IMPORT, DiagnosticMessageParams {}, srcPos_);
        return nullptr;
    }
    return target;
}

bool ImportPathManager::CheckDeclaredName(const ImportInfo &info, std::string_view name) const
{
    // Project discovery has already checked source headers. Other providers can
    // have a provisional name derived from a path or a binary descriptor.
    if (const auto *module = ModuleForFile(info.ResolvedSource()); module != nullptr && module->first == name) {
        return true;
    }
    if (info.Kind() == ModuleKind::METADATA_DECL) {
        DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_PROVIDED, DiagnosticMessageParams {info.AbcPath(), name},
                            srcPos_);
        return false;
    }
    const auto [header, part] = lexer::Lexer::ReadModuleHeader(info.Data().DataFor<parser::CacheType::SOURCES>());
    if (part) {
        DE()->LogDiagnostic(diagnostic::MODULE_PART_AS_ROOT, DiagnosticMessageParams {header}, srcPos_);
        return false;
    }
    if (header == name) {
        return true;
    }
    if (header.empty()) {
        DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NAME_REQUIRED, DiagnosticMessageParams {info.TextSource()},
                            srcPos_);
    } else {
        DE()->LogDiagnostic(diagnostic::IMPORTED_DECLARATION_MISMATCH,
                            DiagnosticMessageParams {name, info.TextSource(), header}, srcPos_);
    }
    return false;
}

static bool IsRelativePath(std::string_view path)
{
    for (std::string_view start : {"./", "../", ".\\", "..\\"}) {
        if (Helpers::StartsWith(path, start)) {
            return true;
        }
    }
    return false;
}

static std::string FindIndexFile(const std::string &directory)
{
    const auto indexFiles = {"index.ets", "index.sts", "index.ts", "index.d.ets",
                             "Index.ets", "Index.sts", "Index.ts", "Index.d.ets"};
    // Supported index files: keep this checking order
    for (auto indexFile : indexFiles) {
        std::string indexFilePath = directory + PATH_DELIMITER + indexFile;
#if defined(PANDA_TARGET_WINDOWS)
        bool fileExists = ark::os::file::File::IsRegularFileCaseSensitive(indexFilePath);
#else
        bool fileExists = ark::os::file::File::IsRegularFile(indexFilePath);
#endif
        if (fileExists) {
            return indexFilePath;
        }
    }

    return {};
}

static std::string ProbeSourceFile(const std::string &path)
{
    using File = ark::os::file::File;
    if (File::IsRegularFile(path)) {
        return ark::os::GetAbsolutePath(path);
    }
    if (File::IsDirectory(path)) {
        auto index = FindIndexFile(path);
        if (!index.empty()) {
            return ark::os::GetAbsolutePath(index);
        }
    }
    for (auto extension : ImportPathManager::supportedExtensions) {
        auto candidate = path + std::string(extension);
        if (File::IsRegularFile(candidate)) {
            return ark::os::GetAbsolutePath(candidate);
        }
    }
    return {};
}

std::string ImportPathManager::FindSourceFile(const std::string &candidate) const
{
    auto it = resolvedFiles_.find(candidate);
    if (it != resolvedFiles_.end()) {
        return it->second;
    }
    auto file = ProbeSourceFile(candidate);
    if (!file.empty()) {
        resolvedFiles_.emplace(candidate, file);
    }
    return file;
}

static bool HasPathPrefix(std::string_view path, std::string_view prefix)
{
    return !prefix.empty() && Helpers::StartsWith(path, prefix) &&
           (path.size() == prefix.size() || prefix.back() == '/' || prefix.back() == '\\' ||
            path[prefix.size()] == '/' || path[prefix.size()] == '\\');
}

static std::string_view MappingRoot(std::string_view pattern)
{
    if (!pattern.empty() && pattern.back() == '*') {
        pattern.remove_suffix(1);
    }
    if (pattern.size() > 1 && (pattern.back() == '/' || pattern.back() == '\\')) {
        pattern.remove_suffix(1);
    }
    return pattern;
}

ImportInfo ImportPathManager::ResolveMappedImport(std::string_view name) const
{
    const auto indexName = std::string(name) + "/Index";
    for (const auto &[pattern, paths] : ArkTSConfig().Paths()) {
        auto alias = MappingRoot(pattern);
        const bool index = pattern == indexName;
        if (!index && !alias.empty() && !HasPathPrefix(name, alias)) {
            continue;
        }
        auto suffix = index ? std::string_view {} : name.substr(alias.size());
        for (const auto &path : paths) {
            std::string candidate {MappingRoot(path)};
            if (alias.empty() && !suffix.empty()) {
                candidate += PATH_DELIMITER;
            }
            candidate += suffix;
            candidate = ark::os::NormalizePath(candidate);
            if (auto specifier = BinarySpecifier(candidate); !specifier.empty()) {
                return ResolvePackage(specifier);
            }
            if (auto file = FindSourceFile(candidate); !file.empty()) {
                return {*this, file};
            }
        }
        break;
    }
    return {};
}

ImportInfo ImportPathManager::ResolvePackage(std::string_view name) const
{
    if (const auto *module = FindModule(name)) {
        return {*this, module->second};
    }

    const auto &config = ArkTSConfig();
    auto resolveDependency = [this](const std::string &key, const ArkTsConfig::ExternalModuleData &dependency) {
        if (!dependency.MainFile().empty() && Helpers::EndsWith(dependency.Path(), ABC_SUFFIX) &&
            !Helpers::IsStdLib(key)) {
            return ImportInfo {*this, key + "/" + std::string(dependency.MainFile()), &dependency};
        }
        return ImportInfo {*this, key, &dependency};
    };
    for (const auto &[key, dependency] : config.Dependencies()) {
        if (name == key) {
            return resolveDependency(key, dependency);
        }
        if (HasPathPrefix(name, key) && Helpers::EndsWith(dependency.Path(), ABC_SUFFIX)) {
            return {*this, name, &dependency};
        }
    }
    if (auto mapped = ResolveMappedImport(name); mapped.IsValid()) {
        return ImportInfo(mapped);
    }
    for (const auto &[key, dependency] : config.Dependencies()) {
        const auto &aliases = dependency.Alias();
        if (std::find(aliases.begin(), aliases.end(), name) != aliases.end()) {
            return resolveDependency(key, dependency);
        }
    }
    DE()->LogDiagnostic(diagnostic::MISSING_IMPORT_PREFIX,
                        DiagnosticMessageParams {StringView(name), StringView(config.ConfigPath())}, srcPos_);
    return {};
}

// Transform a/b/c.d.ets to a/b/c
static std::string_view RemoveExtensionIfKnown(std::string_view relPath)
{
    for (const auto &ext : ImportPathManager::supportedExtensionsInversed) {
        if (relPath.size() >= ext.size() && (relPath.substr(relPath.size() - ext.size(), ext.size()) == ext)) {
            return relPath.substr(0, relPath.size() - ext.size());
        }
    }
    return relPath;
}

std::string ImportPathManager::BinarySpecifier(std::string_view path, std::string_view importer) const
{
    for (const auto &[root, name] : binaryRoots_) {
        if (HasPathPrefix(path, root) && !HasPathPrefix(importer, root)) {
            std::string specifier(name);
            specifier.append(RemoveExtensionIfKnown(path.substr(root.size())));
            std::replace(specifier.begin(), specifier.end(), '\\', '/');
            return specifier;
        }
    }
    return {};
}

// A relative import can cross package boundaries, e.g. test/../lib. Rebase
// through the configured source roots before selecting the destination ABC.
ImportInfo ImportPathManager::ResolveBinaryParent(const ImportInfo &origin, std::string_view path) const
{
    const auto &config = ArkTSConfig();
    for (const auto &[root, name] : binaryRoots_) {
        if (!HasPathPrefix(origin.ResolvedSource(), name) ||
            &config.Dependencies().find(name)->second != origin.extModuleData_) {
            continue;
        }
        auto candidate = root;
        candidate.append(origin.ResolvedSource().substr(name.size()));
        candidate.resize(candidate.find_last_of("/\\") + 1);
        candidate.append(path);
        candidate = ark::os::NormalizePath(candidate);
        if (auto target = BinarySpecifier(candidate); !target.empty()) {
            return ResolvePackage(target);
        }
        // A platform package can import a mapped source-only common package.
        // Never substitute source for a missing member of a binary package.
        for (const auto &[alias, roots] : config.Paths()) {
            if (config.Dependencies().count(MappingRoot(alias)) != 0U) {
                continue;
            }
            for (const auto &other : roots) {
                if (HasPathPrefix(candidate, MappingRoot(other))) {
                    if (auto source = FindSourceFile(candidate); !source.empty()) {
                        return {*this, source};
                    }
                }
            }
        }
    }
    return {};
}

ImportInfo ImportPathManager::ResolvePath(parser::Program *importer, std::string_view importPath) const
{
    if (importPath.empty()) {
        DE()->LogDiagnostic(diagnostic::EMPTY_IMPORT_PATH, DiagnosticMessageParams {});
        return {};
    }
    std::string path;
    auto const &origin = importer->GetImportInfo();
    bool const sibling = origin.ReferencesABC() && IsRelativePath(importPath);
    if (sibling) {
        if (Helpers::StartsWith(importPath, "..")) {
            if (auto mapped = ResolveBinaryParent(origin, importPath); mapped.IsValid()) {
                return ImportInfo(mapped);
            }
        }
        // A dependency can name a module directly (pkg.dir.file) or through
        // a package path (pkg/dir/file.svg). Only the former needs decoding.
        path = origin.ResolvedSource();
        if (path == origin.ModuleName()) {
            std::replace(path.begin(), path.end(), '.', PATH_DELIMITER);
        }
        path.resize(path.find_last_of("/\\") + 1);
    } else if (IsRelativePath(importPath)) {
        auto source = importer->AbsoluteName().Utf8();
        path = source.substr(0, source.find_last_of("/\\") + 1);
    } else if (importPath.front() == PATH_DELIMITER) {
        path = ArkTSConfig().BaseUrl();
    } else {
        return ResolvePackage(importPath);
    }
    path += importPath;
    std::replace(path.begin(), path.end(), PATH_DELIMITER == '/' ? '\\' : '/', PATH_DELIMITER);
    path = ark::os::NormalizePath(path);
    if (sibling) {
        return {*this, RemoveExtensionIfKnown(path), origin.extModuleData_};
    }
    if (auto specifier = BinarySpecifier(path, origin.ResolvedSource()); !specifier.empty()) {
        return ResolvePackage(specifier);
    }
    if (auto file = FindSourceFile(path); !file.empty()) {
        return {*this, file};
    }
    DE()->LogDiagnostic(ark::os::file::File::IsDirectory(path) ? diagnostic::MISSING_MODULE_INDEX
                                                               : diagnostic::UNSUPPORTED_IMPORT_PATH,
                        DiagnosticMessageParams {path}, srcPos_);
    return {};
}

const ProjectSources &ImportPathManager::Sources() const
{
    return ctx_.project != nullptr ? *ctx_.project : sources_;
}

const ProjectSources::Module *ImportPathManager::ModuleForFile(std::string_view path) const
{
    if (const auto *module = Sources().ModuleForFile(path)) {
        return module;
    }
    return sourceLibrary_.ModuleForFile(path);
}

const ProjectSources::Module *ImportPathManager::FindModule(std::string_view name) const
{
    if (const auto *module = Sources().Find(name)) {
        return module;
    }
    if (Helpers::IsStdLib(name)) {
        std::string declared(name);
        std::replace(declared.begin(), declared.end(), '/', '.');
        return sourceLibrary_.Find(declared);
    }
    return sourceLibrary_.Find(name);
}

static bool UsesProjectSources(const ArkTsConfig &config, [[maybe_unused]] const std::string &source)
{
    if (!config.Files().empty()) {
        return true;
    }
#ifdef ARKTSCONFIG_USE_FILESYSTEM
    if (!config.Include().empty()) {
        return true;
    }
    // A standalone file may use an SDK config for dependency paths. The
    // implicit **/* source set only applies inside the config's own directory.
    const auto path = ark::os::GetAbsolutePath(config.ConfigPath());
    if (!path.empty() && !source.empty()) {
        const auto relative = fs::path(source).lexically_relative(fs::path(path).parent_path());
        return !relative.empty() && *relative.begin() != "..";
    }
#endif
    return false;
}

void ImportPathManager::CollectProjectSources()
{
    const auto &config = ArkTSConfig();
    const auto &options = *ctx_.options;
    // A source SDK is a separate project. Its modules are imports, never output roots of the application.
    const auto &dependencies = config.Dependencies();
    // Both "package/submodule" and "../lib/submodule" can select the same binary.
    for (const auto &[pattern, paths] : config.Paths()) {
        auto alias = MappingRoot(pattern);
        auto dep = dependencies.find(alias);
        if (dep != dependencies.end() && Helpers::EndsWith(dep->second.Path(), ABC_SUFFIX)) {
            for (const auto &path : paths) {
                binaryRoots_.try_emplace(std::string(MappingRoot(path)), dep->first);
            }
        }
    }
    if (options.WasSetStdlib() && dependencies.find(std::string_view {"std/core"}) == dependencies.end()) {
        auto path = JoinPaths(options.GetStdlib(), "stdconfig.json");
        ArkTsConfig library(path, *DE());
        if (library.Parse()) {
            sourceLibrary_.Collect(library, GetSourceList(library));
        }
    }
    if (ctx_.project != nullptr) {
        return;
    }
    const auto simultaneous = options.IsSimultaneous();
    const auto all = simultaneous && ctx_.sourceFileNames.empty();
    const auto input = ark::os::GetAbsolutePath(ctx_.sourceFileName);
    const bool configured = all || UsesProjectSources(config, input);
    auto files = configured ? GetSourceList(config) : std::vector<std::string> {};
    if (!simultaneous) {
        if (!files.empty()) {
            sources_.Collect(config, files, input, ctx_.input);
        }
        return;
    }
    files.insert(files.end(), ctx_.sourceFileNames.begin(), ctx_.sourceFileNames.end());
    if (!sources_.Collect(config, files)) {
        ctx_.sourceFileNames.clear();
        return;
    }
    if (all) {
        ctx_.sourceFileNames = sources_.Implementations();
    } else {
        auto &inputs = ctx_.sourceFileNames;
        auto isPart = [this](const auto &path) { return sources_.IsPart(path); };
        inputs.erase(std::remove_if(inputs.begin(), inputs.end(), isPart), inputs.end());
    }
    if (ctx_.sourceFileNames.empty()) {
        DE()->LogDiagnostic(diagnostic::NO_INPUT_FILES, DiagnosticMessageParams {});
    }
}

void ImportPathManager::SetupGlobalProgram(public_lib::Context *ctx)
{
    ES2PANDA_ASSERT(ctx_.options->GetCompilationMode() != CompilationMode::GEN_STD_LIB);
    // NOTE(dkofanov): this code tries to handle pseudo-files provided by unrelated 'ctx->sourceFile->filePath' and
    // 'ctx->input'.

    auto normalizedPathForGlobalProg = ark::os::GetAbsolutePath(std::string(ctx->sourceFile->filePath));
    if (normalizedPathForGlobalProg.empty()) {
        normalizedPathForGlobalProg = ark::os::NormalizePath(std::string(ctx->sourceFile->filePath));
    }

    util::ImportInfo importInfo {*this, normalizedPathForGlobalProg};
    if (Helpers::EndsWith(normalizedPathForGlobalProg, D_SUFFIX)) {
        importInfo.SetData<ModuleKind::SOURCE_DECL>(normalizedPathForGlobalProg, std::string(ctx->input));
    } else {
        importInfo.SetData<ModuleKind::MODULE>(normalizedPathForGlobalProg, std::string(ctx->input));
    }
    ctx->parserProgram = IntroduceProgram(importInfo);
}

static constexpr auto STDLIB_MAIN_PROG_NAME = "etsstdlib.ets";
static constexpr auto SIMULT_MAIN_PROG_NAME = "<simult>";

void ImportPathManager::SetupGlobalProgram()
{
    if (ctx_.options->GetCompilationMode() == CompilationMode::GEN_STD_LIB) {
        ES2PANDA_ASSERT(ctx_.options->GetExtension() == ScriptExtension::ETS);
        sourceLibrary_.Collect(ArkTSConfig(), GetSourceList(ArkTSConfig()));
        util::ImportInfo importInfo {*this, STDLIB_MAIN_PROG_NAME};
        importInfo.SetData<ModuleKind::MODULE, false>(STDLIB_MAIN_PROG_NAME, "");
        Context()->parserProgram = IntroduceProgram<ModuleKind::MODULE>(importInfo);
        return;
    }
    CollectProjectSources();
    return SetupGlobalProgram(Context());
}

static ArenaString OhmurlToMname(ArenaString &&ohmurl)
{
    std::replace(ohmurl.begin(), ohmurl.end(), '\\', '/');
    ES2PANDA_ASSERT(std::find(ohmurl.begin(), ohmurl.end(), '\\') == ohmurl.end());
    if (!ohmurl.empty() && ohmurl.front() == '/') {
        ohmurl.erase(0, 1);
    }
    ArenaString mnamePrototype {std::move(ohmurl)};
    size_t start = 0;
    if (!mnamePrototype.empty() && mnamePrototype[0] == '@') {
        size_t slashPos = mnamePrototype.find('/');
        if (slashPos != ArenaString::npos) {
            start = slashPos + 1;
        }
    }
    std::replace(mnamePrototype.begin() + start, mnamePrototype.end(), '/', '.');
    return mnamePrototype;
}

static ArenaString OhmurlToMname(std::string_view ohmurl)
{
    return OhmurlToMname(ArenaString {ohmurl});
}

bool ImportPathManager::LoadStandardLibrary()
{
    const bool building = ctx_.options->IsGenStdlib();
    srcPos_ = lexer::SourcePosition {};
    prelude_.clear();
    for (auto [name, prelude] : Helpers::StdLib()) {
        if (!building && !prelude) {
            continue;
        }
        auto info = ResolvePackage(name);
        if (!info.IsValid()) {
            return false;
        }
        auto *program = LoadProgram(&info);
        if (program == nullptr) {
            return false;
        }
        if (building && program->Is<ModuleKind::CACHE_DECL>()) {
            DE()->LogDiagnostic(diagnostic::STDLIB_SOURCE_IS_DECLARATION,
                                DiagnosticMessageParams {info.ResolvedSource()}, srcPos_);
        }
        if (prelude) {
            prelude_.push_back(program);
        }
    }
    return true;
}

void ImportPathManager::IntroduceMainProgramForSimult()
{
    ES2PANDA_ASSERT(Context()->parserProgram == nullptr);

    // NOTE(dkofanov): special empty programs for simult and stdlib should be removed.
    util::ImportInfo importInfo {*this, SIMULT_MAIN_PROG_NAME};
    importInfo.SetData<ModuleKind::SIMULT_MAIN, false>(SIMULT_MAIN_PROG_NAME, "");
    auto program = IntroduceProgram<ModuleKind::SIMULT_MAIN>(importInfo);

    auto allocator = Context()->allocator;
    auto ident = allocator->New<ir::Identifier>(compiler::Signatures::GLOBAL_CLASS, allocator);
    ArenaVector<ir::Statement *> stmts(allocator->Adapter());
    auto etsModule =
        allocator->New<ir::Module>(allocator, std::move(stmts), ident, ir::ModuleFlag::SCRIPT_CLASS_NAME, program);
    program->SetAst(etsModule);
    Context()->parserProgram = program;
}

// NOTE(dkofanov): #32416 revise for packages caching, etc.
std::string ImportPathManager::FormEtscacheFilePath(std::string moduleName, const std::string &cacheDir)
{
    ES2PANDA_ASSERT(!cacheDir.empty());
    ES2PANDA_ASSERT(!moduleName.empty());
    std::replace(moduleName.begin(), moduleName.end(), '.', util::Path::GetPathDelimiter());
    return cacheDir + util::PATH_DELIMITER + moduleName + std::string {CACHE_SUFFIX};
}

std::string ImportPathManager::FormAbcFilePath([[maybe_unused]] const ImportInfo &imd) const
{
#if not defined PANDA_TARGET_MOBILE
    std::string outputDir;
    auto *opts = ctx_.options;
    ES2PANDA_ASSERT(opts != nullptr);

    if (opts != nullptr && opts->WasSetOutput()) {
        if (!opts->IsIncremental()) {
            return fs::absolute(opts->GetOutput()).string();
        }

        if (!ark::os::file::File::IsDirectory(opts->GetOutput())) {
            DE()->LogDiagnostic(diagnostic::OUTPUT_IGNORED_IN_INCREMENTAL_BUILD, util::DiagnosticMessageParams {});
            return "";
        }

        outputDir = fs::absolute(opts->GetOutput()).string();
    } else if (!opts->ArkTSConfig().CacheDir().empty()) {
        outputDir = fs::absolute(opts->ArkTSConfig().CacheDir()).string();
    } else {
        outputDir = fs::absolute("build").string();
    }

    if (auto *module = ModuleForFile(imd.ResolvedSource())) {
        return ProjectSources::OutputPath(module->first, outputDir);
    }
    std::string abcFile = outputDir;
    abcFile += util::PATH_DELIMITER;
    abcFile += imd.ModuleName();
    abcFile += ABC_SUFFIX;

    return abcFile;
#endif
    return "";
}

parser::Program *ImportPathManager::IntroduceProgram(const ImportInfo &importInfo)
{
    switch (importInfo.Data().Kind()) {
        case ModuleKind::MODULE:
            return IntroduceProgram<ModuleKind::MODULE>(importInfo);
        case ModuleKind::SOURCE_DECL:
            return IntroduceProgram<ModuleKind::SOURCE_DECL>(importInfo);
        case ModuleKind::CACHE_DECL:
            return IntroduceProgram<ModuleKind::CACHE_DECL>(importInfo);
        case ModuleKind::METADATA_DECL:
            if (!ctx_.options->IsReadMetadata()) {
                DE()->LogDiagnostic(diagnostic::UNSUPPORTED_METADATA_IMPORT,
                                    DiagnosticMessageParams {importInfo.AbcPath()});
                return nullptr;
            }
            ES2PANDA_ASSERT(importInfo.ReferencesABC());
            return IntroduceProgram<ModuleKind::METADATA_DECL>(importInfo);
        default: {
            ES2PANDA_ASSERT(DE()->IsAnyError());
            return nullptr;
        }
    }
}

template <ModuleKind KIND>
parser::ProgramAdapter<KIND> *ImportPathManager::IntroduceProgram(const ImportInfo &importInfo)
{
    ES2PANDA_ASSERT(importInfo.Data().Kind() == KIND);
    if (ctx_.outputs != nullptr && KIND != ModuleKind::SIMULT_MAIN && !importInfo.ReferencesABC()) {
        ctx_.outputs->RegisterInput(importInfo.TextSource());
    }
    auto *newProg = parser::Program::New<KIND>(importInfo, Context());
    ES2PANDA_ASSERT(!importInfo.ModuleName().empty());
    RegisterProgram(newProg);
    return newProg;
}

class ImportPathManager::ResolvedSources final {
public:
    explicit ResolvedSources(ImportPathManager *ipm) : ipm_ {ipm} {}

    void RegisterPath(parser::Program *program)
    {
        ArenaString key {program->GetImportInfo().Key()};
        ES2PANDA_ASSERT(progsByResolvedPath_.find(key) == progsByResolvedPath_.end());
        progsByResolvedPath_[key] = program;
    }

    void RegisterModule(parser::Program *program, DiagnosticEngine *de)
    {
        // Two paths to the same file have already been coalesced by key.
        // Disjoint declarations in distinct roots still define the same
        // module. Only one contract can accompany an implementation.
        ArenaString name {program->ModuleName()};
        auto &module = modules_[name];
        const auto &info = program->GetImportInfo();
        auto &slot = IsContract(program) ? module.contract : module.implementation;
        ES2PANDA_ASSERT(slot != program);
        if (slot != nullptr) {
            const auto &previous = slot->GetImportInfo();
            de->LogDiagnostic(diagnostic::DUPLICATE_RUNTIME_FILE_NAME,
                              DiagnosticMessageParams {info.TextSource(), previous.TextSource(), name});
            return;
        }
        slot = program;
        if (module.contract == nullptr || module.implementation == nullptr) {
            return;
        }

        // A source contract can be parsed before its implementation.
        // Both keys must resolve to one set of declarations in either order.
        progsByResolvedPath_.at(ArenaString {module.contract->GetImportInfo().Key()}) = module.implementation;
        auto *externals = ipm_->GetGlobalProgram()->GetExternalDecls();
        auto remove = [&module](auto &programs) {
            programs.erase(std::remove(programs.begin(), programs.end(), module.contract), programs.end());
        };
        if (module.contract->Is<ModuleKind::SOURCE_DECL>()) {
            remove(externals->Get<ModuleKind::SOURCE_DECL>());
        } else {
            remove(externals->Get<ModuleKind::CACHE_DECL>());
        }
    }

    parser::Program *SearchResolved(const ImportInfo &importInfo) const
    {
        if (auto it = progsByResolvedPath_.find(importInfo.Key()); it != progsByResolvedPath_.end()) {
            ES2PANDA_ASSERT(it->second != nullptr);
            return it->second;
        }
        return nullptr;
    }

    void MaybeAddToExternalSources(parser::Program *newProg, parser::Program::ExternalDecls *extDecls)
    {
        auto *globalProgram = ipm_->GetGlobalProgram();
        if (newProg == globalProgram) {
            return;
        }

        if (auto pointedProgram = SearchResolved(newProg->GetImportInfo()); pointedProgram == newProg) {
            auto alreadyInExternalSources = [newProg, extDecls]() -> bool {
                switch (newProg->GetModuleKind()) {
                    case ModuleKind::MODULE: {
                        const auto &programs = extDecls->Get<ModuleKind::MODULE>();
                        return std::find(programs.begin(), programs.end(), newProg) != programs.end();
                    }
                    case ModuleKind::SOURCE_DECL: {
                        const auto &programs = extDecls->Get<ModuleKind::SOURCE_DECL>();
                        return std::find(programs.begin(), programs.end(), newProg) != programs.end();
                    }
                    case ModuleKind::CACHE_DECL: {
                        const auto &programs = extDecls->Get<ModuleKind::CACHE_DECL>();
                        return std::find(programs.begin(), programs.end(), newProg) != programs.end();
                    }
                    case ModuleKind::METADATA_DECL: {
                        const auto &programs = extDecls->Get<ModuleKind::METADATA_DECL>();
                        return std::find(programs.begin(), programs.end(), newProg) != programs.end();
                    }
                    default:
                        return false;
                }
            };
            if (alreadyInExternalSources()) {
                return;
            }
            extDecls->Add(newProg);
        } else {
            [[maybe_unused]] const auto &imd = newProg->GetImportInfo();
            ES2PANDA_ASSERT((imd.Kind() == ModuleKind::SOURCE_DECL) || (imd.Kind() == ModuleKind::CACHE_DECL));
            ES2PANDA_ASSERT(IsContract(newProg) && !IsContract(pointedProgram));
        }
    }

private:
    // An embedded or indexed declaration represents its binary provider.
    static bool IsContract(const parser::Program *program)
    {
        return program->IsDeclarationModule() && !program->GetImportInfo().ReferencesABC();
    }

    ImportPathManager *ipm_ {};
    ArenaMap<ArenaString, parser::Program *, CompareByLength> progsByResolvedPath_;
    struct Module final {
        parser::Program *implementation {};
        parser::Program *contract {};
    };
    ArenaMap<ArenaString, Module, CompareByLength> modules_;
};

void ImportPathManager::InitParseQueueForSimult()
{
    ES2PANDA_ASSERT(GetParseQueue().empty());

    CollectProjectSources();
    IntroduceMainProgramForSimult();
    srcPos_.SetProgram(Context()->parserProgram);

    ES2PANDA_ASSERT(ctx_.options->GetCompilationMode() >= CompilationMode::SIMULTANEOUS);
    ES2PANDA_ASSERT(ctx_.options->GetExtension() == ScriptExtension::ETS);
    for (auto &sourceName : Context()->sourceFileNames) {
        if (Helpers::EndsWith(sourceName, D_SUFFIX)) {
            continue;
        }
        util::ImportInfo importInfo {*this, sourceName};
        if (SearchResolved(importInfo) != nullptr) {
            continue;
        }
        LookupSourceFile(&importInfo);
        auto *program = IntroduceProgram(importInfo);
        resolvedSources_.MaybeAddToExternalSources(program, GetGlobalProgram()->GetExternalDecls());
        program->SetIsBuiltSimultaneously();
    }
}

void ImportPathManager::RegisterProgram(parser::Program *program)
{
    if (program == nullptr) {
        ES2PANDA_ASSERT(DE()->IsAnyError());
        return;
    }

    // Resolve imports by path immediately, including cycles. The binary name is
    // known only after the parser consumes the module header.
    resolvedSources_.RegisterPath(program);

    switch (program->GetModuleKind()) {
        case ModuleKind::SIMULT_MAIN:
        case ModuleKind::METADATA_DECL:
            RegisterModule(program);
            return;
        default: {
            bool isParsed = program->Ast() != nullptr;
            if (isParsed) {
                RegisterModule(program);
            }
            parseQueue_.emplace_back(ParseInfo {isParsed, program});
        }
    }
}

void ImportPathManager::RegisterModule(parser::Program *program)
{
    resolvedSources_.RegisterModule(program, DE());
}

parser::Program *ImportPathManager::SearchResolved(const ImportInfo &importInfo) const
{
    return resolvedSources_.SearchResolved(importInfo);
}

template <bool ATTACH_TO_GLOBAL_EXTERNAL_SOURCES>
parser::Program *ImportPathManager::FindOrIntroduceProgram(std::string_view absolutePath)
{
    ImportInfo importInfo {*this, absolutePath};
    return LoadProgram<ATTACH_TO_GLOBAL_EXTERNAL_SOURCES>(&importInfo);
}

std::string ImportPathManager::ResolveModulePart(const parser::Program &root, StringView locator,
                                                 const lexer::SourcePosition &pos) const
{
    auto name = locator.Utf8();
    if (root.GetImportInfo().ReferencesABC() || name.empty() || name.front() == '/' || name.front() == '\\' ||
        name.find(':') != std::string_view::npos || name.find('\0') != std::string_view::npos) {
        DE()->LogDiagnostic(diagnostic::INVALID_MODULE_PART_PATH, DiagnosticMessageParams {locator}, pos);
        return {};
    }
    auto source = root.AbsoluteName().Utf8();
    std::string path(source.substr(0, source.find_last_of("/\\") + 1));
    path += name;
    std::replace(path.begin(), path.end(), PATH_DELIMITER == '/' ? '\\' : '/', PATH_DELIMITER);
    path = ark::os::GetAbsolutePath(path);
    if (path.empty() || !ark::os::file::File::IsRegularFile(path)) {
        DE()->LogDiagnostic(diagnostic::MISSING_MODULE_PART, DiagnosticMessageParams {locator}, pos);
        return {};
    }
    if (!Helpers::EndsWith(path, SUFFIX) || Helpers::EndsWith(path, D_SUFFIX) != root.IsDeclarationModule()) {
        DE()->LogDiagnostic(diagnostic::MODULE_PART_KIND, DiagnosticMessageParams {locator}, pos);
        return {};
    }
    return path;
}

parser::Program *ImportPathManager::LoadModulePart(std::string_view path)
{
    ImportInfo info {*this, path};
    LookupSourceFile(&info);
    if (info.Data().Kind() == ModuleKind::UNKNOWN) {
        ES2PANDA_ASSERT(DE()->IsAnyError());
        return nullptr;
    }
    if (ctx_.outputs != nullptr) {
        ctx_.outputs->RegisterInput(info.TextSource());
    }
    if (info.Data().Kind() == ModuleKind::SOURCE_DECL) {
        return parser::Program::New<ModuleKind::SOURCE_DECL>(info, Context());
    }
    return parser::Program::New<ModuleKind::MODULE>(info, Context());
}

template <bool ATTACH_TO_GLOBAL_EXTERNAL_SOURCES>
parser::Program *ImportPathManager::LoadProgram(ImportInfo *info, std::string_view requiredName)
{
    ES2PANDA_ASSERT(SearchResolved(GetGlobalProgram()->GetImportInfo()) != nullptr);
    auto *program = SearchResolved(*info);
    if (program == nullptr && info->ReferencesABC()) {
        // A package alias can resolve to an existing program. Otherwise read its declaration into info.
        program = FindOrReadAbcDeclaration(info);
    } else if (program == nullptr) {
        if (ModuleForFile(info->ResolvedSource()) == nullptr) {
            ctx_.Imports().Get<parser::CacheType::SOURCES>().GetFromCache(info);
        }
        if (info->Kind() == ModuleKind::UNKNOWN && info->ResolvedPathIsVirtual() && !info->HasSpecifiedDeclPath()) {
            LookupEtscacheFile(info);
        }
        if (info->Kind() == ModuleKind::UNKNOWN) {
            LookupSourceFile(info);
        }
    }

    // Reject a wrong provider before registering it or following its imports.
    if (!requiredName.empty()) {
        const auto &selected = program != nullptr ? program->GetImportInfo() : *info;
        if (selected.Kind() == ModuleKind::UNKNOWN || !CheckDeclaredName(selected, requiredName)) {
            return nullptr;
        }
    }
    if (program == nullptr) {
        program = IntroduceProgram(*info);
    }
    if constexpr (ATTACH_TO_GLOBAL_EXTERNAL_SOURCES) {
        if (program != nullptr) {
            resolvedSources_.MaybeAddToExternalSources(program, GetGlobalProgram()->GetExternalDecls());
        }
    }
    return program;
}

struct ImportPathManager::AbcFile {
    explicit AbcFile(const ArkTsConfig::ExternalModuleData &dependency) : declarationsPath(dependency.Declarations())
    {
        if (!declarationsPath.empty()) {
            ReadIndex();
            return;
        }
        file = panda_file::OpenPandaFile(dependency.Path());
        if (file == nullptr || file->IsMetadataUsed()) {
            return;
        }
        for (auto id : file->GetExported()) {
            modules.emplace(ExtractMnameFromPandafile(*file, panda_file::File::EntityId(id)), id);
        }
    }

    bool Contains(const std::string &name) const
    {
        return index != nullptr ? index->LookupByKey(name.c_str()) != nullptr : modules.count(name) != 0;
    }

    void ReadIndex()
    {
        std::ifstream input(declarationsPath, std::ios::binary | std::ios::ate);
        const std::streamoff size = input.tellg();
        if (size <= 0 || size >= FLATBUFFERS_MAX_BUFFER_SIZE) {
            return;
        }
        buffer.resize(size);
        input.seekg(0);
        if (!input.read(reinterpret_cast<char *>(buffer.data()), size)) {
            return;
        }
        flatbuffers::Verifier verifier(buffer.data(), buffer.size());
        if (verifier.VerifyBuffer<Metadata::DeclarationIndex>("ETSD")) {
            index = flatbuffers::GetRoot<Metadata::DeclarationIndex>(buffer.data())->modules();
        }
    }

    std::unique_ptr<const panda_file::File> file;
    std::unordered_map<std::string, uint32_t> modules;
    std::string declarationsPath;
    std::vector<uint8_t> buffer;
    const flatbuffers::Vector<flatbuffers::Offset<Metadata::Module>> *index {};
};

ImportPathManager::~ImportPathManager() = default;

const panda_file::File *ImportPathManager::GetAbcFile(const ImportInfo &info) const
{
    if (!info.ReferencesABC()) {
        return nullptr;
    }
    auto it = abcFiles_.find(info.AbcPath());
    // A separate declaration index only needs its executable for physical ABI checks.
    if (it != abcFiles_.end() && it->second->file == nullptr) {
        it->second->file = panda_file::OpenPandaFile(info.AbcPath());
    }
    return it == abcFiles_.end() ? nullptr : it->second->file.get();
}

static std::string ReadDeclaration(const panda_file::File &file, uint32_t id)
{
    std::string text;
    panda_file::ClassDataAccessor {file, panda_file::File::EntityId(id)}.EnumerateAnnotation(
        ImportPathManager::ANNOTATION_MODULE_DECLARATION.data(),
        [&file, &text](panda_file::AnnotationDataAccessor &annotation) {
            auto value = annotation.GetElement(0).GetScalarValue();
            // The annotation contains source text, including its original escapes.
            auto data = file.GetStringData(value.Get<panda_file::File::EntityId>());
            text = utf::Mutf8AsCString(data.data);
            return true;
        });
    return text;
}

ImportPathManager::AbcFile *ImportPathManager::OpenDependency(const ArkTsConfig::ExternalModuleData &dependency)
{
    // One snapshot per binary and compilation, shared by quoted and exact requests.
    const auto &path = dependency.Path();
    const auto &declarations = dependency.Declarations();
    auto &abc = abcFiles_[path];
    if (abc == nullptr) {
        abc = std::make_unique<AbcFile>(dependency);
        if (ctx_.outputs != nullptr) {
            ctx_.outputs->RegisterInput(path);
            if (!declarations.empty()) {
                ctx_.outputs->RegisterInput(declarations);
            }
        }
    }
    if (declarations.empty() && abc->file == nullptr) {
        DE()->LogDiagnostic(diagnostic::FILE_OPEN_FAILED, DiagnosticMessageParams {path});
        return nullptr;
    }
    if (declarations != abc->declarationsPath || (!declarations.empty() && abc->index == nullptr)) {
        DE()->LogDiagnostic(diagnostic::INVALID_BINARY_METADATA,
                            DiagnosticMessageParams {declarations.empty() ? path : declarations}, srcPos_);
        return nullptr;
    }
    return abc.get();
}

ImportInfo ImportPathManager::ResolveModule(std::string_view name)
{
    if (const auto *module = FindModule(name)) {
        return {*this, module->second};
    }
    const auto &config = ArkTSConfig();
    const auto &dependencies = config.Dependencies();
    const std::string key(name);
    if (auto it = dependencies.find(name); it != dependencies.end()) {
        const auto &dependency = it->second;
        if (Helpers::EndsWith(dependency.Path(), ABC_SUFFIX)) {
            const auto *abc = OpenDependency(dependency);
            if (abc == nullptr) {
                return {};
            }
            if (!abc->Contains(key)) {
                DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_PROVIDED,
                                    DiagnosticMessageParams {dependency.Path(), name}, srcPos_);
                return {};
            }
        }
        return {*this, name, &dependency};
    }
    if (auto it = config.Paths().find(name); it != config.Paths().end()) {
        for (const auto &path : it->second) {
            if (BinarySpecifier(path).empty()) {
                if (auto file = FindSourceFile(path); !file.empty()) {
                    return {*this, file};
                }
            }
        }
    }

    // Package keys need not spell the modules in a multi-module binary. Consult
    // the configured producers, never the set of programs already parsed.
    const ArkTsConfig::ExternalModuleData *provider = nullptr;
    for (const auto &[alias, dependency] : dependencies) {
        if (!Helpers::EndsWith(dependency.Path(), ABC_SUFFIX)) {
            continue;
        }
        const auto *abc = OpenDependency(dependency);
        if (abc == nullptr) {
            return {};
        }
        if (!abc->Contains(key)) {
            continue;
        }
        if (provider != nullptr && provider->Path() != dependency.Path()) {
            DE()->LogDiagnostic(diagnostic::AMBIGUOUS_MODULE_PROVIDER,
                                DiagnosticMessageParams {provider->Path(), dependency.Path(), name}, srcPos_);
            return {};
        }
        provider = &dependency;
    }
    if (provider == nullptr) {
        DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_FOUND, DiagnosticMessageParams {name}, srcPos_);
        return {};
    }
    return {*this, name, provider};
}

parser::Program *ImportPathManager::FindOrReadAbcDeclaration(ImportInfo *info)
{
    const auto &path = info->AbcPath();
    const auto *abc = OpenDependency(*info->extModuleData_);
    if (abc == nullptr) {
        return nullptr;
    }
    if (abc->declarationsPath.empty() && abc->file->IsMetadataUsed()) {
        auto bytes = abc->file->GetMetadata();
        info->SetData<ModuleKind::METADATA_DECL, false>(path, {bytes.begin(), bytes.end()});
        return nullptr;
    }

    const flatbuffers::Vector<uint8_t> *declaration = nullptr;
    auto module = abc->modules.end();
    auto lookup = [&](std::string name) {
        if (abc->index != nullptr) {
            auto *entry = abc->index->LookupByKey(name.c_str());
            if (entry == nullptr) {
                return false;
            }
            declaration = entry->data();
            return true;
        }
        // Only a legacy class descriptor loses the slash in @scope/pkg.
        std::replace(name.begin(), name.end(), '/', '.');
        module = abc->modules.find(name);
        return module != abc->modules.end();
    };
    const std::string name {info->ModuleName()};
    if (!lookup(name)) {
        for (auto index : {"index", "Index"}) {
            if (lookup(name + "." + index)) {
                info->resolvedSource_ += '/';
                info->resolvedSource_ += index;
                info->moduleName_ = OhmurlToMname(info->ResolvedSource());
                break;
            }
        }
        // An explicitly mapped dependency can alias a single-module ABC.
        // An arbitrary child of the mapping must still exist in the file.
        if (module == abc->modules.end() && abc->modules.size() == 1U &&
            ArkTSConfig().Dependencies().count(std::string(info->ResolvedSource())) != 0U) {
            module = abc->modules.begin();
            info->moduleName_ = module->first;
        }
        if (name == info->ModuleName()) {
            DE()->LogDiagnostic(diagnostic::UNRESOLVED_MODULE_NAME, DiagnosticMessageParams {info->ResolvedSource()},
                                srcPos_);
            return nullptr;
        }
        info->SetKey(UString(path + "/" + std::string(info->ModuleName()), ctx_.Allocator()).View().Utf8());
        if (auto *resolved = SearchResolved(*info)) {
            return resolved;
        }
    }

    auto text = declaration != nullptr ? std::string(declaration->begin(), declaration->end())
                                       : ReadDeclaration(*abc->file, module->second);
    if (text.empty()) {
        DE()->LogDiagnostic(diagnostic::UNRESOLVED_MODULE_NAME, DiagnosticMessageParams {info->ResolvedSource()},
                            srcPos_);
        return nullptr;
    }
    auto source = FormEtscacheFilePath(std::string(info->ModuleName()), path);
    info->SetData<ModuleKind::CACHE_DECL, false>(std::move(source), std::move(text));
    return nullptr;
}

void ImportPathManager::LookupEtscacheFile(ImportInfo *importInfo)
{
    if (ArkTSConfig().CacheDir().empty()) {
        return;
    }
    auto cachefile = FormEtscacheFilePath(std::string {importInfo->ModuleName()}, ArkTSConfig().CacheDir());
    ES2PANDA_ASSERT(cachefile.find(ArkTSConfig().CacheDir()) == 0);
    if (!ark::os::file::File::IsRegularFile(cachefile)) {
        return;
    }

    importInfo->SetTextFile<ModuleKind::CACHE_DECL>(cachefile, DE());
}

void ImportPathManager::LookupSourceFile(ImportInfo *importInfo)
{
    auto path = importInfo->HasSpecifiedDeclPath() && !importInfo->ReferencesABC() ? importInfo->DeclPath()
                                                                                  : importInfo->ResolvedSource();
    if (Helpers::EndsWith(path, CACHE_SUFFIX)) {
        importInfo->SetTextFile<ModuleKind::CACHE_DECL>(std::string(path), DE());
    } else if (Helpers::EndsWith(path, D_SUFFIX)) {
        importInfo->SetTextFile<ModuleKind::SOURCE_DECL>(std::string(path), DE());
    } else {
        importInfo->SetTextFile<ModuleKind::MODULE>(std::string(path), DE());
    }
}

static ArenaString ConcatOhmurl(std::string_view p1, std::string_view p2)
{
    if (!p1.empty() && ((p1.back() == util::PATH_DELIMITER) || (p1.back() == '.'))) {
        p1 = p1.substr(0, p1.size() - 1);
    }
    if (!p2.empty() && ((p2.front() == util::PATH_DELIMITER) || (p2.front() == '.'))) {
        p2 = p2.substr(1, p2.size() - 1);
    }

    if (p1.empty() || p2.empty()) {
        return ArenaString {p1} + ArenaString {p2};
    }
    return ArenaString {p1} + '/' + ArenaString {p2};
}

static ArenaString RebasePathOhmurl(std::string_view pathToRebase, std::string_view oldBase,
                                    std::string_view ohmurlStart)
{
    ES2PANDA_ASSERT(Helpers::StartsWith(pathToRebase, oldBase));
    auto relativePath = pathToRebase.substr(oldBase.size());
    relativePath = RemoveExtensionIfKnown(relativePath);
    auto res = ConcatOhmurl(ohmurlStart, relativePath);
    return res;
}

// NOTE(dkofanov): special empty programs for simult and stdlib should be removed.
// These names shouldn't be emitted to a binary.
static std::optional<ArenaString> CheckSpecialModuleName(const ImportInfo &imd)
{
    if (imd.ResolvedSource() == STDLIB_MAIN_PROG_NAME) {
        return compiler::Signatures::STDLIB_MODULE_NAME.data();
    }
    if (imd.ResolvedSource() == SIMULT_MAIN_PROG_NAME) {
        return compiler::Signatures::SIMULT_MODULE_NAME.data();
    }

    return std::nullopt;
}

static ArenaString FormModuleName(const ImportPathManager &ipm, const ImportInfo &imd)
{
    if (auto res = CheckSpecialModuleName(imd); res) {
        return *res;
    }
    const auto source = imd.ResolvedSource();
    if (auto *module = ipm.ModuleForFile(source)) {
        return ArenaString {module->first};
    }
    const auto &options = *ipm.Context()->options;
    const auto &config = ipm.ArkTSConfig();
    if (options.WasSetEtsPath()) {
        auto root = ark::os::GetAbsolutePath(options.GetEtsPath());
        if (HasPathPrefix(source, root)) {
            return OhmurlToMname(RebasePathOhmurl(source, root, ""));
        }
        ipm.Context()->diagnosticEngine->LogDiagnostic(diagnostic::SOURCE_OUTSIDE_ETS_PATH,
                                                       DiagnosticMessageParams {source}, ipm.SrcPos());
    }
    if (HasPathPrefix(source, config.CacheDir())) {
        return OhmurlToMname(RebasePathOhmurl(source, config.CacheDir(), ""));
    }
    const bool inProject = HasPathPrefix(source, config.BaseUrl());
    if (inProject && !config.Package().empty()) {
        return OhmurlToMname(RebasePathOhmurl(source, config.BaseUrl(), config.Package()));
    }

    // A mapped file may omit the extension supplied by FindSourceFile.
    // Prefer that exact mapping over a containing directory.
    const auto stem = RemoveExtensionIfKnown(source);
    std::string_view root;
    std::string_view alias;
    for (const auto &[pattern, paths] : config.Paths()) {
        for (const auto &path : paths) {
            auto base = MappingRoot(path);
            if (base.size() > root.size() && (HasPathPrefix(source, base) || stem == path)) {
                root = base;
                alias = MappingRoot(pattern);
            }
        }
    }
    if (!root.empty()) {
        return OhmurlToMname(RebasePathOhmurl(source, root, alias));
    }
    if (inProject && config.UseUrl()) {
        return OhmurlToMname(RebasePathOhmurl(source, config.BaseUrl(), ""));
    }
    return ArenaString(Path(source, ipm.Context()->allocator).GetFileName().Utf8());
}

static void CheckNoColonInName(std::string_view name, util::DiagnosticEngine *diagnosticEngine)
{
    if (name.find(':') != std::string_view::npos) {
        util::DiagnosticMessageParams diagParams = {name};
        diagnosticEngine->LogDiagnostic(diagnostic::COLON_IN_MODULE_NAME, diagParams);
    }
}

static void CheckModuleName(const ImportPathManager &ipm, const ImportInfo &imd)
{
    CheckNoColonInName(imd.ModuleName(), ipm.Context()->diagnosticEngine);
    if (imd.ModuleName().empty()) {
        ipm.Context()->diagnosticEngine->LogDiagnostic(diagnostic::UNRESOLVED_MODULE_NAME,
                                                       DiagnosticMessageParams {imd.TextSource()});
    }
}

ImportInfo::ImportInfo(const ImportPathManager &ipm, std::string_view resolvedSource,
                       const ArkTsConfig::ExternalModuleData *dependency)
    : importCaches_ {&ipm.Context()->Imports()}, resolvedSource_ {resolvedSource}, extModuleData_ {dependency}
{
    moduleName_ = dependency != nullptr ? OhmurlToMname(ResolvedSource()) : FormModuleName(ipm, *this);
    if (ReferencesABC()) {
        SetKey(UString(AbcPath() + "/" + std::string(ModuleName()), ipm.Context()->Allocator()).View().Utf8());
    } else {
        SetKey(HasSpecifiedDeclPath() ? DeclPath() : ResolvedSource());
    }
    CheckModuleName(ipm, *this);
}

// NOLINTNEXTLINE(bugprone-copy-constructor-init)
ImportInfo::ImportInfo(const ImportInfo &other)
{
    *this = other;
}

// NOLINTNEXTLINE(misc-unconventional-assign-operator,bugprone-unhandled-self-assignment)
const ImportInfo &ImportInfo::operator=(const ImportInfo &other)
{
    parser::CacheReference<>::operator=(other);
    importCaches_ = other.importCaches_;
    resolvedSource_ = other.resolvedSource_;
    moduleName_ = other.moduleName_;
    extModuleData_ = other.extModuleData_;

    if (!ReferencesABC()) {
        SetKey(HasSpecifiedDeclPath() ? DeclPath() : ResolvedSource());
    }
    return *this;
}

std::string_view ImportInfo::DeclPath() const
{
    return (extModuleData_ != nullptr) ? extModuleData_->Path() : std::string_view {};
}

std::string_view ImportInfo::OhmUrl() const
{
    if ((extModuleData_ != nullptr) && !extModuleData_->OhmUrl().empty()) {
        return extModuleData_->OhmUrl();
    }
    if (ReferencesABC()) {
        return AbcPath();
    }

    return "";
}

bool ImportInfo::HasSpecifiedDeclPath() const
{
    return !DeclPath().empty() && (DeclPath() != DUMMY_PATH);
}

bool ImportInfo::IsValid() const
{
    return !resolvedSource_.empty() && (resolvedSource_ != ERROR_LITERAL);
}

ImportPathManager::ImportPathManager(public_lib::Context *context)
    : ctx_(*context),
      parseQueue_(context->Allocator()->Adapter()),
      prelude_(context->Allocator()->Adapter()),
      resolvedSources_(*ArenaAllocator::New<ResolvedSources>(this))
{
}

}  // namespace ark::es2panda::util
