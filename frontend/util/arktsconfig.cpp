/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "arktsconfig.h"
#include "importPathManager.h"
#include "libarkbase/os/filesystem.h"
#include "util/diagnosticEngine.h"
#include "util/helpers.h"
#include "util/path.h"

#include <algorithm>
#include <fstream>
#include <memory>
#include <regex>
#include <sstream>
#include <system_error>
#include <unordered_set>

namespace ark::es2panda {

bool ArkTsConfig::Check(bool cond, const diagnostic::DiagnosticKind &diag,
                        const util::DiagnosticMessageParams &params) const
{
    if (!cond) {
        diagnosticEngine_.LogDiagnostic(diag, params);
        return false;
    }
    return true;
}

static bool IsAbsolute(const std::string &path)
{
#ifndef ARKTSCONFIG_USE_FILESYSTEM
    return !path.empty() && path[0] == '/';
#else
    return fs::path(path).is_absolute();
#endif  // ARKTSCONFIG_USE_FILESYSTEM
}

std::string JoinPaths(const std::string &a, const std::string &b)
{
#ifndef ARKTSCONFIG_USE_FILESYSTEM
    return a + '/' + b;
#else
    auto path = (fs::path(a) / b).lexically_normal();
    if (path.filename().empty() && path.has_relative_path()) {
        path = path.parent_path();
    }
    return fs::exists(path) ? fs::canonical(path).string() : path.string();
#endif  // ARKTSCONFIG_USE_FILESYSTEM
}

std::string ParentPath(const std::string &path)
{
#ifndef ARKTSCONFIG_USE_FILESYSTEM
    auto pos = path.rfind('/');
    return pos == std::string::npos ? path : path.substr(0, pos);
#else
    return fs::path(path).parent_path().string();
#endif  // ARKTSCONFIG_USE_FILESYSTEM
}

static std::string MakeAbsolute(const std::string &path, const std::string &base)
{
    return IsAbsolute(path) ? path : JoinPaths(base, path);
}

#ifdef ARKTSCONFIG_USE_FILESYSTEM

static std::string ResolveConfigLocation(const std::string &relPath, const std::string &base)
{
    auto resolvedPath = MakeAbsolute(relPath, base);
    auto newBase = base;
    while (!fs::exists(resolvedPath)) {
        resolvedPath = MakeAbsolute(relPath, JoinPaths(newBase, "node_modules"));
        if (newBase == ParentPath(newBase)) {
            return "";
        }
        newBase = ParentPath(newBase);
    }
    return resolvedPath;
}

#endif  // ARKTSCONFIG_USE_FILESYSTEM

ArkTsConfig::DependenciesLookupResult ArkTsConfig::FindInDependencies(std::string_view importString) const
{
    auto res = std::find_if(dependencies_.begin(), dependencies_.end(), [importString](auto &dep) {
        if (dep.first == importString) {
            return true;
        }
        if (importString.rfind(dep.first, 0) == 0 &&
            util::Helpers::EndsWith(dep.second.Path(), util::ImportPathManager::ABC_SUFFIX)) {
            return true;
        }
        return false;
    });
    if (res != dependencies_.end()) {
        return ArkTsConfig::DependenciesLookupResult {{res->first, res->second}};
    }
    return std::nullopt;
}

bool ArkTsConfig::ParsePaths(const JsonObject::JsonObjPointer *options)
{
    constexpr auto property = "paths";
    auto paths = options->get()->GetValue<JsonObject::JsonObjPointer>(property);
    if (paths == nullptr) {
        return Check(!options->get()->HasKey(property), diagnostic::INVALID_JSON_TYPE, {property, "object"});
    }

    for (size_t keyIdx = 0; keyIdx < paths->get()->GetSize(); ++keyIdx) {
        auto &key = paths->get()->GetKeyByIndex(keyIdx);

        auto iter = paths_.find(key);
        if (iter == paths_.end()) {
            iter = paths_.emplace(key, PathsMap::mapped_type {}).first;
        }

        auto values = paths->get()->GetValue<JsonObject::ArrayT>(key);
        if (!Check(values != nullptr, diagnostic::INVALID_VALUE, {"path", key})) {
            return false;
        }

        if (!Check(!values->empty(), diagnostic::EMPTY_ARRAY_SUBSTITOTIONS, {key})) {
            return false;
        }

        for (auto &v : *values) {
            auto p = v.Get<JsonObject::StringT>();
            if (!Check(p != nullptr && !p->empty(), diagnostic::INVALID_VALUE, {property, key})) {
                return false;
            }
            iter->second.emplace_back(MakeAbsolute(*p, baseUrl_));
        }
    }

    return true;
}

static constexpr auto LANGUAGE = "language";  // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto PATH = "path";          // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto OHM_URL = "ohmUrl";     // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto ALIAS = "alias";        // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto SOURCEFILEPATH = "sourceFilePath";
static constexpr auto MAIN_FILE = "mainFile";

static std::string MakeAbsolutePath(const std::string &path, const std::string &base)
{
    return IsAbsolute(path) ? ark::os::GetAbsolutePath(path) : MakeAbsolute(path, base);
}

bool ArkTsConfig::ParseDependency(size_t keyIdx, const std::unique_ptr<ark::JsonObject> *dependencies,
                                  std::map<std::string, ExternalModuleData, CompareByLength> &dependenciesMap)
{
    auto &key = dependencies->get()->GetKeyByIndex(keyIdx);
    if (IsAbsolute(key)) {
        diagnosticEngine_.LogDiagnostic(diagnostic::DEPENDENCIES_ABSOLUTE, util::DiagnosticMessageParams {key});
    }

    auto data = dependencies->get()->GetValue<JsonObject::JsonObjPointer>(key);
    if (!Check(data != nullptr, diagnostic::INVALID_VALUE, {"dependency", key})) {
        return false;
    }

    auto langValue = data->get()->GetValue<JsonObject::StringT>(LANGUAGE);
    const auto &diagParams = util::DiagnosticMessageParams {LANGUAGE, key, "[ets]"};
    if (!Check(langValue == nullptr || *langValue == "ets", diagnostic::INVALID_LANGUAGE, diagParams)) {
        return false;
    }

    auto ohmUrl = data->get()->GetValue<JsonObject::StringT>(OHM_URL);
    std::string ohmUrlValue = (ohmUrl == nullptr) ? "" : *ohmUrl;

    auto pathValue = data->get()->GetValue<JsonObject::StringT>(PATH);
    if (!Check(pathValue != nullptr && !pathValue->empty(), diagnostic::INVALID_VALUE, {PATH, key})) {
        return false;
    }
    const auto normalizedPath = MakeAbsolute(*pathValue, baseUrl_);
    if (!Check(ark::os::file::File::IsRegularFile(normalizedPath), diagnostic::INVALID_PATH,
               {normalizedPath, key, baseUrl_})) {
        return false;
    }

    auto mainFile = data->get()->GetValue<JsonObject::StringT>(MAIN_FILE);
    std::string mainFilevalue = (mainFile == nullptr) ? "" : *mainFile;

    auto sourcePathValue = data->get()->GetValue<JsonObject::StringT>(SOURCEFILEPATH);
    std::string sourcePath {};
    if (sourcePathValue != nullptr) {
        sourcePath = MakeAbsolutePath(*sourcePathValue, baseUrl_);
    }
    std::vector<std::string> aliases = ParseStringArray(data, ALIAS);
    auto res = dependenciesMap.insert({key, ArkTsConfig::ExternalModuleData(normalizedPath, sourcePath, ohmUrlValue,
                                                                            mainFilevalue, std::move(aliases))});
    return Check(res.second, diagnostic::DUPLICATED_DEPENDENCIES, {normalizedPath, key});
}

bool ArkTsConfig::ParseDependencies(const JsonObject::JsonObjPointer *options,
                                    std::map<std::string, ExternalModuleData, CompareByLength> &dependenciesMap)
{
    auto dependencies = options->get()->GetValue<JsonObject::JsonObjPointer>(DEPENDENCIES);
    if (dependencies == nullptr) {
        return Check(!options->get()->HasKey(DEPENDENCIES), diagnostic::INVALID_JSON_TYPE, {DEPENDENCIES, "object"});
    }
    for (size_t keyIdx = 0; keyIdx < dependencies->get()->GetSize(); ++keyIdx) {
        if (!ParseDependency(keyIdx, dependencies, dependenciesMap)) {
            return false;
        }
    }
    return true;
}

bool ArkTsConfig::ParseFileList(const JsonObject &config, const std::string &dir, const std::string &key,
                                std::vector<std::string> &files)
{
    if (!config.HasKey(key)) {
        return true;
    }
    const auto *list = config.GetValue<JsonObject::ArrayT>(key);
    if (!Check(list != nullptr, diagnostic::INVALID_JSON_TYPE, {key, "array"}) ||
        !Check(!list->empty(), diagnostic::EMPTY_LIST, {key})) {
        return false;
    }

    files.clear();
    for (const auto &item : *list) {
        const auto *path = item.Get<JsonObject::StringT>();
        if (!Check(path != nullptr && !path->empty(), diagnostic::INVALID_JSON_TYPE,
                   {key, "array of non-empty strings"})) {
            return false;
        }
        files.push_back(MakeAbsolute(*path, dir));
    }
    return true;
}

std::optional<std::string> ArkTsConfig::ReadConfig(const std::string &path)
{
    std::ifstream inputStream(path);
    if (!Check(!inputStream.fail(), diagnostic::FAILED_TO_OPEN_FILE, {path})) {
        return {};
    }

    std::stringstream ss;
    ss << inputStream.rdbuf();
    return ss.str();
}

static std::string ValueOrEmptyString(const JsonObject::JsonObjPointer *json, const std::string &key)
{
    ES2PANDA_ASSERT(json != nullptr);
    auto res = json->get()->GetValue<JsonObject::StringT>(key);
    return (res != nullptr) ? *res : "";
}

void ArkTsConfig::FixupWithStdlibOption(const std::string &stdlib)
{
    for (std::string prefix : {"std", "arkruntime"}) {
        std::string path = stdlib + util::PATH_DELIMITER;
        path += prefix;
        auto stdlibRealpath = ark::os::GetAbsolutePath(path);
        ES2PANDA_ASSERT(!stdlibRealpath.empty());
        paths_[prefix] = {stdlibRealpath};
    }
}

void ArkTsConfig::FixupWithoutStdlibOption()
{
    auto it = paths_.find({"std"});
    if (it != paths_.end() && it->second.size() == 1) {
        auto path = it->second.at(0);
        path = path.substr(0, path.rfind(util::PATH_DELIMITER) + 1) + "arkruntime";
        paths_.insert({{"arkruntime"}, {path}});
    }
}

void ArkTsConfig::ResolveAllDependenciesInArkTsConfig()
{
    // NOTE(dkofanov): 'paths' are misused in almost any arktsconfigs because of the following:
    // 1. They may point outside of 'baseUrl';
    // 2. They may point to a middle of a file path (to nonexisting file).
    for (auto &dependencyPath : paths_) {
        for (auto &path : dependencyPath.second) {
            auto normalized = ark::os::NormalizePath(path);
            if (auto real = ark::os::GetAbsolutePath(normalized); !real.empty()) {
                path = real;
            } else {
                path = normalized;
            }
        }
    }
}

static void CreateDirectoriesWithParents(const std::string &path)
{
    auto parent = ark::os::GetParentDir(path);
    if (!parent.empty() && !ark::os::IsDirExists(parent)) {
        CreateDirectoriesWithParents(parent);
    }
    if (!path.empty()) {
        ark::os::CreateDirectories(path);
    }
}

bool ArkTsConfig::ParseCompilerOptions(const std::string &arktsConfigDir, const JsonObject *arktsConfig)
{
    auto compilerOptions = arktsConfig->GetValue<JsonObject::JsonObjPointer>(COMPILER_OPTIONS);
    if (!Check(compilerOptions != nullptr, diagnostic::INVALID_JSON_TYPE, {COMPILER_OPTIONS, "object"})) {
        return false;
    }
    for (const auto *key : {PACKAGE, BASE_URL, OUT_DIR, ROOT_DIR, CACHE_DIR, DECLGEN_V2_OUT_PATH}) {
        if (compilerOptions->get()->HasKey(key) &&
            !Check(compilerOptions->get()->GetValue<JsonObject::StringT>(key) != nullptr,
                   diagnostic::INVALID_JSON_TYPE, {key, "string"})) {
            return false;
        }
    }
    package_ = ValueOrEmptyString(compilerOptions, PACKAGE);

    // Parse "baseUrl", "outDir", "rootDir", "cacheDir", "declgenV2OutPath"
    baseUrl_ = MakeAbsolute(ValueOrEmptyString(compilerOptions, BASE_URL), arktsConfigDir);
    outDir_ = MakeAbsolute(ValueOrEmptyString(compilerOptions, OUT_DIR), arktsConfigDir);
    rootDir_ = MakeAbsolute(ValueOrEmptyString(compilerOptions, ROOT_DIR), arktsConfigDir);
    if (!rootDir_.empty() &&
        !Check(ark::os::file::File::IsDirectory(rootDir_), diagnostic::NOT_A_DIR, {"rootDir " + rootDir_})) {
        return false;
    }
    if (compilerOptions->get()->HasKey(CACHE_DIR)) {
        cacheDir_ = ValueOrEmptyString(compilerOptions, CACHE_DIR);
    }
    CreateDirectoriesWithParents(cacheDir_);
    declgenV2OutPath_ = MakeAbsolute(ValueOrEmptyString(compilerOptions, DECLGEN_V2_OUT_PATH), arktsConfigDir);

    // Parse "useUrl"
    if (compilerOptions->get()->HasKey(USE_EMPTY_PACKAGE)) {
        auto *useUrl = compilerOptions->get()->GetValue<JsonObject::BoolT>(USE_EMPTY_PACKAGE);
        if (!Check(useUrl != nullptr, diagnostic::INVALID_JSON_TYPE, {USE_EMPTY_PACKAGE, "boolean"})) {
            return false;
        }
        useUrl_ = *useUrl;
    }

    // Parse "paths"
    if (!ParsePaths(compilerOptions)) {
        return false;
    }
    // Parse "dependencies"
    if (!ParseDependencies(compilerOptions, dependencies_)) {
        return false;
    }
    return true;
}

bool ArkTsConfig::Parse()
{
    ES2PANDA_ASSERT(!isParsed_);
    isParsed_ = true;
    // Each config has at most one base. Resolve that chain before applying
    // options so a cycle cannot recurse or leave a partially inherited config.
    std::vector<std::pair<std::string, std::unique_ptr<JsonObject>>> configs;
    std::unordered_set<std::string> visited;
    auto path = ark::os::GetAbsolutePath(configPath_);
    if (!Check(!path.empty(), diagnostic::FAILED_TO_OPEN_FILE, {configPath_})) {
        return false;
    }
    while (true) {
        if (!Check(visited.insert(path).second, diagnostic::CYCLIC_IMPORT, {})) {
            return false;
        }
        auto text = ReadConfig(path);
        if (!text) {
            return false;
        }
        const auto &[dir, config] = configs.emplace_back(ParentPath(path), std::make_unique<JsonObject>(*text));
        if (!Check(config->IsValid(), diagnostic::INVALID_JSON, {})) {
            return false;
        }
#ifdef ARKTSCONFIG_USE_FILESYSTEM
        if (!config->HasKey(EXTENDS)) {
            break;
        }
        const auto *base = config->GetValue<JsonObject::StringT>(EXTENDS);
        if (!Check(base != nullptr && !base->empty(), diagnostic::INVALID_JSON_TYPE, {EXTENDS, "non-empty string"})) {
            return false;
        }
        path = ark::os::GetAbsolutePath(ResolveConfigLocation(*base, dir));
        if (!Check(!path.empty(), diagnostic::UNRESOLVABLE_CONFIG_PATH, {*base})) {
            return false;
        }
#else
        break;
#endif
    }

    for (auto it = configs.rbegin(); it != configs.rend(); ++it) {
        const auto &[dir, config] = *it;
        if ((config->HasKey(COMPILER_OPTIONS) && !ParseCompilerOptions(dir, config.get())) ||
            !ParseFileList(*config, dir, FILES, files_)) {
            return false;
        }
#ifdef ARKTSCONFIG_USE_FILESYSTEM
        if (!ParseFileList(*config, dir, INCLUDE, include_) || !ParseFileList(*config, dir, EXCLUDE, exclude_)) {
            return false;
        }
#endif
    }
    return true;
}

// Remove '/' and '*' from the end of path
static std::string TrimPath(const std::string &path)
{
    std::string trimmedPath = path;
    while (!trimmedPath.empty() && (trimmedPath.back() == '*' || trimmedPath.back() == '/')) {
        trimmedPath.pop_back();
    }
    return trimmedPath;
}

static bool CheckFilePath(const std::string &path)
{
    for (const auto &extension : util::ImportPathManager::supportedExtensions) {
        if (ark::os::file::File::IsRegularFile(path + std::string(extension))) {
            return true;
        }
    }
    return false;
}

std::optional<std::string> ArkTsConfig::ResolveImportPath(std::string_view path, const std::string &alias,
                                                          const std::vector<std::string> &filePaths) const
{
    for (const auto &filePath : filePaths) {
        auto resolved = std::string(path);
        std::string newPrefix = TrimPath(filePath);
        resolved.replace(0, alias.length(), newPrefix);

        if (ark::os::file::File::IsDirectory(resolved) || ark::os::file::File::IsRegularFile(resolved)) {
            return resolved;
        }

        if (CheckFilePath(resolved)) {
            return resolved;
        }
    }
    return std::nullopt;
}

std::optional<std::string> ArkTsConfig::TryResolveWithPaths(std::string_view path) const
{
    // remove this?
    if (auto indexIt = paths_.find(std::string(path) + "/Index"); indexIt != paths_.end()) {
        auto result = ResolveImportPath(path, TrimPath(indexIt->first), indexIt->second);
        if (result.has_value()) {
            return result;
        }
    }
    for (const auto &[alias, paths] : paths_) {
        auto trimmedAlias = TrimPath(alias);
        if (path.rfind(trimmedAlias, 0) == 0) {
            return ResolveImportPath(path, trimmedAlias, paths);
        }
    }
    return std::nullopt;
}

std::optional<std::string> ArkTsConfig::TryResolveWithDependencies(std::string_view path) const
{
    for (const auto &[dynPath, dependence] : dependencies_) {
        // Interop import
        if (path == dynPath && !util::Helpers::EndsWith(dependence.Path(), util::ImportPathManager::ABC_SUFFIX)) {
            return dynPath;
        }
        // Handling binary import for etsstdlib
        if (path == dynPath && util::Helpers::IsStdLib(path)) {
            ES2PANDA_ASSERT(util::Helpers::EndsWith(dependence.Path(), util::ImportPathManager::ABC_SUFFIX));
            return dynPath;
        }
        // Binary import { XXX } from "<package name>" -> <package name>/<mainfile>
        if (path == dynPath && util::Helpers::EndsWith(dependence.Path(), util::ImportPathManager::ABC_SUFFIX)) {
            return dynPath + "." + std::string {dependence.MainFile()};
        }
        // Binary import { XXX } from "<package name>/<relative path>" -> <package name>/<relative path>
        if (path != dynPath && path.rfind(dynPath, 0) == 0 &&
            util::Helpers::EndsWith(dependence.Path(), util::ImportPathManager::ABC_SUFFIX)) {
            return std::string {path};
        }
    }
    return std::nullopt;
}

std::optional<std::string> ArkTsConfig::TryResolveWithDependencyAliases(std::string_view path) const
{
    for (const auto &[dynPath, dependence] : dependencies_) {
        const auto &aliases = dependence.Alias();
        if (std::find(aliases.begin(), aliases.end(), path) != aliases.end()) {
            return dynPath;
        }
    }
    return std::nullopt;
}

std::optional<std::string> ArkTsConfig::ResolvePath(std::string_view path) const
{
    std::optional<std::string> result = TryResolveWithDependencies(path);
    if (result) {
        return result;
    }

    result = TryResolveWithPaths(path);
    if (result) {
        return result;
    }
    result = TryResolveWithDependencyAliases(path);
    return result;
}

std::vector<std::string> ArkTsConfig::ParseStringArray(const std::unique_ptr<ark::JsonObject> *alias,
                                                       std::string_view key)
{
    std::vector<std::string> result;
    const auto *array = alias->get()->GetValue<JsonObject::ArrayT>(std::string(key));
    if (array != nullptr) {
        for (const auto &val : *array) {
            const auto *str = val.template Get<JsonObject::StringT>();
            if (str != nullptr && !str->empty()) {
                result.emplace_back(*str);
            }
        }
    }
    return result;
}

#ifdef ARKTSCONFIG_USE_FILESYSTEM
// Compile each glob once. Everything except *, ** and ? names literal path characters.
static std::regex SourcePattern(const fs::path &path)
{
    auto pattern = path.generic_string();
    if (fs::is_directory(path)) {
        pattern = (path / "**/*").generic_string();
    }
    std::string expression;
    for (size_t i = 0; i < pattern.size(); ++i) {
        if (pattern.compare(i, 3, "**/") == 0) {
            expression += "(?:[^/]+/)*";
            i += 2;
        } else if (pattern.compare(i, 2, "**") == 0) {
            expression += ".*";
            ++i;
        } else if (pattern[i] == '*') {
            expression += "[^/]*";
        } else if (pattern[i] == '?') {
            expression += "[^/]";
        } else {
            if (std::string_view {R"(\.^$|()[]{}+)"}.find(pattern[i]) != std::string_view::npos) {
                expression += '\\';
            }
            expression += pattern[i];
        }
    }
    if (!fs::path(pattern).has_extension()) {
        expression += R"(\.(ts|ets|sts))";
    }
    return std::regex(expression);
}

std::vector<std::string> GetSourceList(const ArkTsConfig &config)
{
    auto files = config.Files();
    const auto dir = fs::absolute(config.ConfigPath()).parent_path();
    auto includes = config.Include();
    if (files.empty() && includes.empty()) {
        includes.emplace_back((dir / "**/*").string());
    }
    std::vector<std::regex> excludes;
    for (const auto &exclude : config.Exclude()) {
        excludes.push_back(SourcePattern(exclude));
    }
    if (fs::exists(config.OutDir()) && !fs::equivalent(config.OutDir(), dir)) {
        excludes.push_back(SourcePattern(config.OutDir()));
    }
    for (const auto &include : includes) {
        const auto wildcard = include.find_first_of("*?");
        const auto root = wildcard == std::string::npos ? fs::path(include)
                                                        : fs::path(include.substr(0, wildcard)).parent_path();
        if (!fs::exists(root)) {
            continue;
        }
        const auto pattern = SourcePattern(include);
        auto collect = [&](const fs::path &file) {
            auto path = file.generic_string();
            if (std::regex_match(path, pattern) &&
                std::none_of(excludes.begin(), excludes.end(), [&](const auto &e) { return std::regex_match(path, e); })) {
                files.push_back(file.string());
            }
        };
        if (fs::is_regular_file(root)) {
            collect(root);
            continue;
        }
        for (const auto &entry : fs::recursive_directory_iterator(root)) {
            if (entry.is_regular_file()) {
                collect(entry.path());
            }
        }
    }
    return files;
}

// Analogue of 'std::filesystem::relative()'
// Example: Relative("/a/b/c", "/a/b") returns "c"
static fs::path Relative(const fs::path &src, const fs::path &base)
{
    fs::path tmpPath = src;
    fs::path relPath;
    while (!fs::equivalent(tmpPath, base)) {
        relPath = relPath.empty() ? tmpPath.filename() : tmpPath.filename() / relPath;
        if (tmpPath == tmpPath.parent_path()) {
            return fs::path();
        }
        tmpPath = tmpPath.parent_path();
    }
    return relPath;
}

// Compute the output path of a file without a module declaration.
fs::path ArkTsConfig::ComputeDestination(const fs::path &src, const fs::path &rootDir, const fs::path &outDir) const
{
    auto rel = Relative(src, rootDir);
    std::stringstream sRootDir;
    sRootDir << rootDir;
    std::stringstream sSrc;
    sSrc << src;
    if (!Check(!rel.empty(), diagnostic::NOT_ROOT_DIR, {sRootDir.str(), sSrc.str()})) {
        return {};
    }

    // CC-OFFNXT(G.EXP.22-CPP) false positive, overloaded operator
    auto dst = outDir / rel;
    return dst.replace_extension("abc");
}

#else
std::vector<std::string> GetSourceList(const ArkTsConfig &config)
{
    return config.Files();
}
#endif  // ARKTSCONFIG_USE_FILESYSTEM

}  // namespace ark::es2panda
