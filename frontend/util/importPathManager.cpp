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
    auto program = context->Allocator()->NewOwned<ProgramAdapter<KIND>>(importInfo, context->Allocator(), actualVB);
    auto *result = program.get();
    context->programs.emplace_back(std::move(program));
    return result;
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
    auto request = importer->Declarations() != nullptr ? Request::TRANSITIVE : Request::REQUIRED;
    auto info = name.empty() ? ResolvePath(importer, *source.AsStringLiteral()) : ResolveModule(name, request);
    if (!info.IsValid()) {
        ES2PANDA_ASSERT(request == Request::TRANSITIVE || DE()->IsAnyError());
        return nullptr;
    }
    if (request == Request::TRANSITIVE && info.IsCompiled() && Helpers::EndsWith(info.LibraryPath(), ".etsd") &&
        abcFiles_.count(info.LibraryPath()) == 0 && !ark::os::file::File::IsRegularFile(info.LibraryPath())) {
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
        DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_PROVIDED, DiagnosticMessageParams {info.LibraryPath(), name},
                            srcPos_);
        return false;
    }
    const auto [header, part] = lexer::Lexer::ReadModuleHeader(info.Source());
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
    // Published requests keep the original spelling, including an explicit
    // .ets suffix. Try its declaration before appending a second extension.
    if (Helpers::EndsWith(path, ImportPathManager::SUFFIX) && !Helpers::EndsWith(path, ImportPathManager::D_SUFFIX)) {
        auto declaration = path.substr(0, path.size() - ImportPathManager::SUFFIX.size());
        declaration.append(ImportPathManager::D_SUFFIX);
        if (File::IsRegularFile(declaration)) {
            return ark::os::GetAbsolutePath(declaration);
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

ImportInfo ImportPathManager::ResolvePackage(std::string_view name, Request request) const
{
    if (const auto *module = FindModule(name)) {
        return {*this, module->second};
    }

    const auto &config = ArkTSConfig();
    auto resolveDependency = [this](const std::string &key, const ArkTsConfig::ExternalModuleData &dependency) {
        if (!dependency.MainFile().empty() && dependency.IsCompiled() &&
            !Helpers::IsStdLib(key)) {
            return ImportInfo {*this, key + "/" + std::string(dependency.MainFile()), &dependency};
        }
        return ImportInfo {*this, key, &dependency};
    };
    for (const auto &[key, dependency] : config.Dependencies()) {
        if (name == key) {
            return resolveDependency(key, dependency);
        }
        if (HasPathPrefix(name, key) && dependency.IsCompiled()) {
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
    if (request == Request::REQUIRED) {
        DE()->LogDiagnostic(diagnostic::MISSING_IMPORT_PREFIX,
                            DiagnosticMessageParams {StringView(name), StringView(config.ConfigPath())}, srcPos_);
    }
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
    bool const sibling = origin.IsCompiled() && IsRelativePath(importPath);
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
        return ResolvePackage(importPath, importer->Declarations() == nullptr ? Request::REQUIRED : Request::TRANSITIVE);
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
        // A configured provider owns the direct name. Its declaration
        // can still be requested explicitly by file.
        return ArkTSConfig().Dependencies().count(name) == 0 ? module : nullptr;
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
        if (dep != dependencies.end() && dep->second.IsCompiled()) {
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
    const auto input = ark::os::GetAbsolutePath(std::string(ctx_.sourceFile->filePath));
    const bool configured = all || UsesProjectSources(config, input);
    auto files = configured ? GetSourceList(config) : std::vector<std::string> {};
    if (!simultaneous) {
        if (!files.empty()) {
            sources_.Collect(config, files, input, ctx_.sourceFile->source);
        }
        return;
    }
    files.insert(files.end(), ctx_.sourceFileNames.begin(), ctx_.sourceFileNames.end());
    if (!sources_.Collect(config, files)) {
        ctx_.sourceFileNames.clear();
        return;
    }
    if (all) {
        ctx_.sourceFileNames = sources_.Roots(options.IsDeclarationsOnly());
    } else {
        auto &inputs = ctx_.sourceFileNames;
        auto isPart = [this](const auto &path) { return sources_.IsPart(path); };
        inputs.erase(std::remove_if(inputs.begin(), inputs.end(), isPart), inputs.end());
    }
    if (ctx_.sourceFileNames.empty()) {
        DE()->LogDiagnostic(diagnostic::NO_INPUT_FILES, DiagnosticMessageParams {});
    }
}

static constexpr auto STDLIB_MAIN_PROG_NAME = "etsstdlib.ets";
static constexpr auto SIMULT_MAIN_PROG_NAME = "<simult>";

void ImportPathManager::SetupGlobalProgram()
{
    if (ctx_.options->GetCompilationMode() == CompilationMode::GEN_STD_LIB) {
        ES2PANDA_ASSERT(ctx_.options->GetExtension() == ScriptExtension::ETS);
        sourceLibrary_.Collect(ArkTSConfig(), GetSourceList(ArkTSConfig()));
        util::ImportInfo importInfo {*this, STDLIB_MAIN_PROG_NAME};
        importInfo.buffer_ =
            ctx_.KeepImport(std::make_shared<parser::ImportBuffer>(ModuleKind::MODULE, STDLIB_MAIN_PROG_NAME, ""));
        Context()->parserProgram = IntroduceProgram<ModuleKind::MODULE>(importInfo);
        return;
    }
    CollectProjectSources();
    auto const &input = *ctx_.sourceFile;
    auto path = ark::os::GetAbsolutePath(std::string(input.filePath));
    if (path.empty()) {
        path = ark::os::NormalizePath(std::string(input.filePath));
    }
    ImportInfo info {*this, path};
    auto const kind = Helpers::EndsWith(path, D_SUFFIX) ? ModuleKind::SOURCE_DECL : ModuleKind::MODULE;
    info.buffer_ =
        ctx_.KeepImport(ctx_.importCache->Store(info.Key(), kind, std::move(path), std::string(input.source)));
    ctx_.parserProgram = IntroduceProgram(info);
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
    importInfo.buffer_ =
        ctx_.KeepImport(std::make_shared<parser::ImportBuffer>(ModuleKind::SIMULT_MAIN, SIMULT_MAIN_PROG_NAME, ""));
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
    switch (importInfo.Kind()) {
        case ModuleKind::MODULE:
            return IntroduceProgram<ModuleKind::MODULE>(importInfo);
        case ModuleKind::SOURCE_DECL:
            return IntroduceProgram<ModuleKind::SOURCE_DECL>(importInfo);
        case ModuleKind::CACHE_DECL:
            return IntroduceProgram<ModuleKind::CACHE_DECL>(importInfo);
        case ModuleKind::METADATA_DECL:
            if (!ctx_.options->IsReadMetadata()) {
                DE()->LogDiagnostic(diagnostic::UNSUPPORTED_METADATA_IMPORT,
                                    DiagnosticMessageParams {importInfo.LibraryPath()});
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
    ES2PANDA_ASSERT(importInfo.Kind() == KIND);
    if (ctx_.outputs != nullptr && KIND != ModuleKind::SIMULT_MAIN && !importInfo.IsCompiled()) {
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

        // Bind all importers to one set of declarations. Keep the separate
        // contract in its own scope until both public interfaces can be checked.
        const auto &contract = module.contract->GetImportInfo();
        ES2PANDA_ASSERT(contract.Kind() == ModuleKind::SOURCE_DECL || contract.Kind() == ModuleKind::CACHE_DECL);
        ES2PANDA_ASSERT(IsContract(module.contract) && !IsContract(module.implementation));
        auto &target = progsByResolvedPath_.at(ArenaString {contract.Key()});
        ES2PANDA_ASSERT(target == module.contract);
        target = module.implementation;
        paired_.push_back(module);
    }

    const ArenaVector<ModuleProviders> &PairedDeclarations() const
    {
        return paired_;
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
        if (newProg != ipm_->GetGlobalProgram()) {
            extDecls->Add(newProg);
        }
    }

private:
    // An embedded or indexed declaration represents its binary provider.
    static bool IsContract(const parser::Program *program)
    {
        return program->IsDeclarationModule() && !program->GetImportInfo().IsCompiled();
    }

    ImportPathManager *ipm_ {};
    ArenaMap<ArenaString, parser::Program *, CompareByLength> progsByResolvedPath_;
    ArenaMap<ArenaString, ModuleProviders, CompareByLength> modules_;
    ArenaVector<ModuleProviders> paired_;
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
        if (Helpers::EndsWith(sourceName, D_SUFFIX) && !ctx_.options->IsDeclarationsOnly()) {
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

const ArenaVector<ImportPathManager::ModuleProviders> &ImportPathManager::PairedDeclarations() const
{
    return resolvedSources_.PairedDeclarations();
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
    if (root.GetImportInfo().IsCompiled() || name.empty() || name.front() == '/' || name.front() == '\\' ||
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
    if (info.Kind() == ModuleKind::UNKNOWN) {
        ES2PANDA_ASSERT(DE()->IsAnyError());
        return nullptr;
    }
    if (ctx_.outputs != nullptr) {
        ctx_.outputs->RegisterInput(info.TextSource());
    }
    if (info.Kind() == ModuleKind::SOURCE_DECL) {
        return parser::Program::New<ModuleKind::SOURCE_DECL>(info, Context());
    }
    return parser::Program::New<ModuleKind::MODULE>(info, Context());
}

template <bool ATTACH_TO_GLOBAL_EXTERNAL_SOURCES>
parser::Program *ImportPathManager::LoadProgram(ImportInfo *info, std::string_view requiredName)
{
    ES2PANDA_ASSERT(SearchResolved(GetGlobalProgram()->GetImportInfo()) != nullptr);
    auto *program = SearchResolved(*info);
    if (program == nullptr && info->IsCompiled()) {
        // A package alias can resolve to an existing program. Otherwise read its declaration into info.
        program = FindOrReadAbcDeclaration(info);
    } else if (program == nullptr) {
        if (ModuleForFile(info->ResolvedSource()) == nullptr) {
            if (auto buffer = ctx_.importCache->Find(info->Key())) {
                info->buffer_ = ctx_.KeepImport(std::move(buffer));
            }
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

// Namespace ranges contain exactly their descendants. Checking this once
// lets a client jump past the whole scope without lexing any of its members.
static bool ValidMembers(const Metadata::Module &module)
{
    const auto *members = module.members();
    std::vector<const Metadata::Member *> scopes;
    std::string_view defaultName;
    uint32_t end = 0;
    for (uint32_t i = 0; i < members->size(); ++i) {
        while (!scopes.empty() && scopes.back()->subtree_end() == i) {
            end = scopes.back()->end();
            scopes.pop_back();
        }
        auto *entry = members->Get(i);
        auto key = entry->name()->string_view();
        auto *owner = scopes.empty() ? nullptr : scopes.back();
        const auto limit = owner == nullptr ? module.text()->size() : owner->end() - 1U;
        if (entry->start() < end || entry->start() >= entry->end() || entry->end() > limit ||
            key.empty() || key.back() == '.' || key.find('\0') != std::string_view::npos) {
            return false;
        }
        const auto dot = key.rfind('.');
        if (owner == nullptr ? dot != std::string_view::npos :
            dot == std::string_view::npos || key.substr(0, dot) != owner->name()->string_view()) {
            return false;
        }
        if (entry->default_export()) {
            if (entry->exported() || (!defaultName.empty() && defaultName != key)) {
                return false;
            }
            defaultName = key;
        }
        if (auto after = entry->subtree_end()) {
            if (!entry->record() || after <= i || after > (owner == nullptr ? members->size() : owner->subtree_end())) {
                return false;
            }
            scopes.push_back(entry);
            end = entry->start() + 1U;
        } else {
            end = entry->end();
        }
    }
    return true;
}

static bool ValidBindings(const Metadata::Module &module)
{
    uint32_t count = 0;
    if (auto *clauses = module.clauses()) {
        uint32_t after = 0;
        for (auto *clause : *clauses) {
            if (clause->start() < after || clause->start() >= clause->request() ||
                clause->request() >= module.text()->size()) {
                return false;
            }
            after = clause->request() + 1U;
        }
        count = clauses->size();
    }

    auto valid = [count](auto *entries) {
        std::string_view last;
        for (auto *entry : *entries) {
            auto key = entry->name()->string_view();
            if (key <= last || key.find('\0') != std::string_view::npos || entry->clause() > count) {
                return false;
            }
            if (auto *alias = entry->imported(); alias != nullptr &&
                (entry->clause() == 0 || alias->size() == 0 || alias->string_view().find('\0') != std::string_view::npos)) {
                return false;
            }
            last = key;
        }
        return true;
    };
    if (auto *imports = module.imports()) {
        if (!valid(imports)) {
            return false;
        }
        for (auto *entry : *imports) {
            if (entry->clause() == 0) {
                return false;
            }
        }
    }
    if (auto *exports = module.forwarded()) {
        if (!valid(exports)) {
            return false;
        }
        for (auto *entry : *exports) {
            auto provider = entry->provider()->string_view();
            if (provider.empty() || provider.find('\0') != std::string_view::npos ||
                entry->local()->string_view().find('\0') != std::string_view::npos ||
                (entry->signatures() != nullptr && entry->signatures()->size() == 0)) {
                return false;
            }
        }
    }
    return count == 0 || module.imports() != nullptr || module.forwarded() != nullptr;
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
        auto bytes = std::make_shared<std::string>(size, '\0');
        input.seekg(0);
        if (!input.read(bytes->data(), size)) {
            return;
        }
        flatbuffers::Verifier verifier(reinterpret_cast<const uint8_t *>(bytes->data()), bytes->size());
        if (!verifier.VerifyBuffer<Metadata::DeclarationIndex>("ETSD")) {
            return;
        }
        auto *root = flatbuffers::GetRoot<Metadata::DeclarationIndex>(bytes->data());
        if (root->version() != Metadata::InterfaceVersion_CURRENT || root->modules()->size() == 0) {
            return;
        }
        // FlatBuffers verifies offsets, but LookupByKey also assumes sorted, unique C strings.
        std::string_view previous;
        for (auto *module : *root->modules()) {
            const auto name = module->name()->string_view();
            if (name <= previous || name.find('\0') != std::string_view::npos || module->text()->size() == 0 ||
                !ValidMembers(*module)) {
                return;
            }
            previous = name;
            if (!ValidBindings(*module)) {
                return;
            }
        }
        buffer = std::move(bytes);
        index = root->modules();
    }

    std::unique_ptr<const panda_file::File> file;
    std::unordered_map<std::string, uint32_t> modules;
    std::string declarationsPath;
    std::shared_ptr<const std::string> buffer;
    const flatbuffers::Vector<flatbuffers::Offset<Metadata::Module>> *index {};
};

ImportPathManager::~ImportPathManager() = default;

void ImportPathManager::ReleaseDeclarationIndexes()
{
    // Programs own the selected declarations. Only registered callable kinds
    // need the executable snapshot for a later ABI check.
    if (ctx_.callableKinds.empty()) {
        CloseAbcFiles();
        return;
    }
    for (auto &[path, abc] : abcFiles_) {
        abc->index = nullptr;
        abc->buffer.reset();
        decltype(abc->modules) {}.swap(abc->modules);
    }
}

void ImportPathManager::CloseAbcFiles()
{
    abcFiles_.clear();
}

const panda_file::File *ImportPathManager::GetAbcFile(const ImportInfo &info) const
{
    if (!info.ReferencesABC()) {
        return nullptr;
    }
    auto it = abcFiles_.find(info.LibraryPath());
    // A separate declaration index only needs its executable for physical ABI checks.
    if (it != abcFiles_.end() && it->second->file == nullptr) {
        it->second->file = panda_file::OpenPandaFile(info.LibraryPath());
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
            if (!declarations.empty() && declarations != path) {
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

ImportInfo ImportPathManager::ResolveModule(std::string_view name, Request request)
{
    if (const auto *module = FindModule(name)) {
        return {*this, module->second};
    }
    const auto &config = ArkTSConfig();
    const auto &dependencies = config.Dependencies();
    const std::string key(name);
    auto absent = [this](const auto &dependency) {
        return Helpers::EndsWith(dependency.Path(), ".etsd") && abcFiles_.count(dependency.Path()) == 0 &&
               !ark::os::file::File::IsRegularFile(dependency.Path());
    };
    if (auto it = dependencies.find(name); it != dependencies.end()) {
        const auto &dependency = it->second;
        if (dependency.IsCompiled()) {
            if (request == Request::TRANSITIVE && absent(dependency)) {
                return {};
            }
            const auto *abc = OpenDependency(dependency);
            if (abc == nullptr) {
                return {};
            }
            if (!abc->Contains(key)) {
                if (request == Request::REQUIRED) {
                    DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_PROVIDED,
                                        DiagnosticMessageParams {dependency.Path(), name}, srcPos_);
                }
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
        if (!dependency.IsCompiled() || absent(dependency)) {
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
        if (request == Request::REQUIRED) {
            DE()->LogDiagnostic(diagnostic::IMPORTED_MODULE_NOT_FOUND, DiagnosticMessageParams {name}, srcPos_);
        }
        return {};
    }
    return {*this, name, provider};
}

parser::Program *ImportPathManager::FindOrReadAbcDeclaration(ImportInfo *info)
{
    const auto &path = info->LibraryPath();
    const auto *abc = OpenDependency(*info->extModuleData_);
    if (abc == nullptr) {
        return nullptr;
    }
    if (abc->declarationsPath.empty() && abc->file->IsMetadataUsed()) {
        auto bytes = abc->file->GetMetadata();
        info->buffer_ = ctx_.KeepImport(
            std::make_shared<parser::ImportBuffer>(path, std::vector<uint8_t>(bytes.begin(), bytes.end())));
        return nullptr;
    }

    const Metadata::Module *declaration = nullptr;
    auto module = abc->modules.end();
    auto lookup = [&](std::string name) {
        if (abc->index != nullptr) {
            declaration = abc->index->LookupByKey(name.c_str());
            return declaration != nullptr;
        }
        // Only a legacy class descriptor loses the slash in @scope/pkg.
        std::replace(name.begin(), name.end(), '/', '.');
        module = abc->modules.find(name);
        return module != abc->modules.end();
    };
    const std::string name {info->ModuleName()};
    // A request such as "../" already ends in a separator. Its module
    // prefix ends in a dot and must name the directory's index.
    const bool directory = Helpers::EndsWith(info->ResolvedSource(), "/");
    if (directory || !lookup(name)) {
        const auto prefix = directory ? name : name + ".";
        for (auto index : {"index", "Index"}) {
            if (lookup(prefix + index)) {
                if (!directory) {
                    info->resolvedSource_ += '/';
                }
                info->resolvedSource_ += index;
                info->moduleName_ = OhmurlToMname(info->ResolvedSource());
                break;
            }
        }
        // A quoted package key may alias its sole module. A child path must
        // still exist in that package, and exact names were checked earlier.
        if (declaration == nullptr && module == abc->modules.end() &&
            ArkTSConfig().Dependencies().count(std::string(info->ResolvedSource())) != 0U) {
            if (abc->index != nullptr && abc->index->size() == 1U) {
                auto *only = abc->index->Get(0);
                info->moduleName_ = only->name()->string_view();
                declaration = only;
            } else if (abc->modules.size() == 1U) {
                module = abc->modules.begin();
                info->moduleName_ = module->first;
            }
        }
        if (name == info->ModuleName()) {
            DE()->LogDiagnostic(diagnostic::UNRESOLVED_MODULE_NAME, DiagnosticMessageParams {info->ResolvedSource()},
                                srcPos_);
            return nullptr;
        }
        info->binaryKey_ = UString(path + "/" + std::string(info->ModuleName()), ctx_.Allocator()).View().Utf8();
        if (auto *resolved = SearchResolved(*info)) {
            return resolved;
        }
    }

    auto source = FormEtscacheFilePath(std::string(info->ModuleName()), path);
    if (declaration != nullptr) {
        info->buffer_ = ctx_.KeepImport(
            std::make_shared<parser::ImportBuffer>(std::move(source), parser::CompiledModule {abc->buffer, declaration}));
        return nullptr;
    }
    auto text = ReadDeclaration(*abc->file, module->second);
    if (text.empty()) {
        DE()->LogDiagnostic(diagnostic::UNRESOLVED_MODULE_NAME, DiagnosticMessageParams {info->ResolvedSource()},
                            srcPos_);
        return nullptr;
    }
    info->buffer_ = ctx_.KeepImport(
        std::make_shared<parser::ImportBuffer>(ModuleKind::CACHE_DECL, std::move(source), std::move(text)));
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

    ReadTextFile(importInfo, ModuleKind::CACHE_DECL, std::move(cachefile));
}

void ImportPathManager::LookupSourceFile(ImportInfo *importInfo)
{
    auto path = importInfo->HasSpecifiedDeclPath() && !importInfo->IsCompiled() ? importInfo->DeclPath()
                                                                                : importInfo->ResolvedSource();
    auto kind = ModuleKind::MODULE;
    if (Helpers::EndsWith(path, CACHE_SUFFIX)) {
        kind = ModuleKind::CACHE_DECL;
    } else if (Helpers::EndsWith(path, D_SUFFIX)) {
        kind = ModuleKind::SOURCE_DECL;
    }
    ReadTextFile(importInfo, kind, std::string(path));
}

void ImportPathManager::ReadTextFile(ImportInfo *info, ModuleKind kind, std::string path)
{
    ES2PANDA_ASSERT(info->Kind() == ModuleKind::UNKNOWN);
    auto contents = ReadSourceFile(path, *DE());
    if (!contents) {
        return;
    }
    if (contents->empty()) {
        DE()->LogDiagnostic(diagnostic::EMPTY_SOURCE_FILE, DiagnosticMessageParams {path});
    }
    info->buffer_ = ctx_.KeepImport(ctx_.importCache->Store(info->Key(), kind, std::move(path), std::move(*contents)));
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
    : resolvedSource_ {resolvedSource}, extModuleData_ {dependency}
{
    moduleName_ = dependency != nullptr ? OhmurlToMname(ResolvedSource()) : FormModuleName(ipm, *this);
    if (IsCompiled()) {
        binaryKey_ = UString(LibraryPath() + "/" + std::string(ModuleName()), ipm.Context()->Allocator()).View().Utf8();
    }
    CheckModuleName(ipm, *this);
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
    if (IsCompiled()) {
        return LibraryPath();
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
