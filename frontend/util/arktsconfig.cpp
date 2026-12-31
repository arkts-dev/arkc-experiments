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
        diagnosticEngine_.InsertLog(std::make_shared<util::Diagnostic>(diagnosticPath_, diag, params));
    }
    return cond;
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
    return IsAbsolute(b) ? b : a + '/' + b;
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

bool ArkTsConfig::ParsePaths(const JsonObject::JsonObjPointer *options)
{
    constexpr auto property = "paths";
    auto paths = options->get()->GetValue<JsonObject::JsonObjPointer>(property);
    if (paths == nullptr) {
        return Check(!options->get()->HasKey(property), diagnostic::INVALID_JSON_TYPE, {property, "object"});
    }

    for (size_t keyIdx = 0; keyIdx < paths->get()->GetSize(); ++keyIdx) {
        auto &key = paths->get()->GetKeyByIndex(keyIdx);

        if (!Check(!key.empty(), diagnostic::INVALID_CONFIG_ENTRY, {property, key})) {
            return false;
        }
        auto &substitutions = paths_[key];
        auto values = paths->get()->GetValue<JsonObject::ArrayT>(key);
        if (!Check(values != nullptr, diagnostic::INVALID_CONFIG_ENTRY, {"path", key})) {
            return false;
        }

        if (!Check(!values->empty(), diagnostic::EMPTY_PATH_SUBSTITUTIONS, {key})) {
            return false;
        }

        for (auto &v : *values) {
            auto p = v.Get<JsonObject::StringT>();
            if (!Check(p != nullptr && !p->empty(), diagnostic::INVALID_CONFIG_ENTRY, {property, key})) {
                return false;
            }
            substitutions.push_back(JoinPaths(baseUrl_, *p));
        }
    }

    return true;
}

static constexpr auto LANGUAGE = "language";  // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto PATH = "path";          // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto OHM_URL = "ohmUrl";     // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto ALIAS = "alias";        // CC-OFF(G.NAM.03-CPP) project code style
static constexpr auto MAIN_FILE = "mainFile";

bool ArkTsConfig::ExternalModuleData::IsCompiled() const
{
    return util::Helpers::EndsWith(path_, ".etsd") || util::Helpers::EndsWith(path_, ".abc");
}

const std::string &ArkTsConfig::ExternalModuleData::Declarations() const
{
    return util::Helpers::EndsWith(path_, ".etsd") ? path_ : declarations_;
}

bool ArkTsConfig::ParseDependency(size_t keyIdx, const std::unique_ptr<ark::JsonObject> *dependencies,
                                  std::map<std::string, ExternalModuleData, CompareByLength> &dependenciesMap)
{
    auto &key = dependencies->get()->GetKeyByIndex(keyIdx);
    if (!Check(!key.empty(), diagnostic::INVALID_CONFIG_ENTRY, {DEPENDENCIES, key}) ||
        !Check(!IsAbsolute(key), diagnostic::ABSOLUTE_DEPENDENCY_KEY, {key})) {
        return false;
    }

    auto data = dependencies->get()->GetValue<JsonObject::JsonObjPointer>(key);
    if (!Check(data != nullptr, diagnostic::INVALID_CONFIG_ENTRY, {"dependency", key})) {
        return false;
    }

    auto langValue = data->get()->GetValue<JsonObject::StringT>(LANGUAGE);
    if (!Check(!data->get()->HasKey(LANGUAGE) || (langValue != nullptr && *langValue == "ets"),
               diagnostic::INVALID_DEPENDENCY_LANGUAGE, {key})) {
        return false;
    }

    auto ohmUrl = data->get()->GetValue<JsonObject::StringT>(OHM_URL);
    std::string ohmUrlValue = (ohmUrl == nullptr) ? "" : *ohmUrl;

    auto pathValue = data->get()->GetValue<JsonObject::StringT>(PATH);
    if (!Check(pathValue != nullptr && !pathValue->empty(), diagnostic::INVALID_CONFIG_ENTRY, {PATH, key})) {
        return false;
    }
    const auto normalizedPath = MakeAbsolute(*pathValue, baseUrl_);
    // A configured interface may be needed only by an unused public signature.
    if (!util::Helpers::EndsWith(normalizedPath, ".etsd") &&
        !Check(ark::os::file::File::IsRegularFile(normalizedPath), diagnostic::DEPENDENCY_FILE_NOT_FOUND,
               {normalizedPath, key, baseUrl_})) {
        return false;
    }

    auto mainFile = data->get()->GetValue<JsonObject::StringT>(MAIN_FILE);
    std::string mainFileValue = (mainFile == nullptr) ? "" : *mainFile;

    std::string declarations;
    if (data->get()->HasKey("declarations")) {
        auto value = data->get()->GetValue<JsonObject::StringT>("declarations");
        if (!Check(value != nullptr && !value->empty() && util::Helpers::EndsWith(normalizedPath, ".abc"),
                   diagnostic::INVALID_CONFIG_ENTRY, {"declarations", key})) {
            return false;
        }
        declarations = MakeAbsolute(*value, baseUrl_);
        if (!Check(ark::os::file::File::IsRegularFile(declarations), diagnostic::DEPENDENCY_FILE_NOT_FOUND,
                   {declarations, key, baseUrl_})) {
            return false;
        }
    }

    auto res = dependenciesMap.try_emplace(key, normalizedPath, std::move(ohmUrlValue), std::move(mainFileValue),
                                           ParseStringArray(data, ALIAS), std::move(declarations));
    return Check(res.second, diagnostic::DUPLICATE_DEPENDENCY_KEY, {key});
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
        !Check(!list->empty(), diagnostic::EMPTY_CONFIG_LIST, {key})) {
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
    if (!Check(!inputStream.fail(), diagnostic::CONFIG_FILE_OPEN_FAILED, {path})) {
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
    if (util::Helpers::EndsWith(stdlib, ".etsd") || util::Helpers::EndsWith(stdlib, ".abc")) {
        for (auto package : util::Helpers::StdLib()) {
            dependencies_.insert_or_assign(std::string(package.name), ExternalModuleData(stdlib, "", ""));
        }
        return;
    }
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
        !Check(ark::os::file::File::IsDirectory(rootDir_), diagnostic::NOT_A_DIRECTORY, {"rootDir " + rootDir_})) {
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
    struct Input {
        std::string file;
        std::string directory;
        std::unique_ptr<JsonObject> config;
    };
    std::vector<Input> configs;
    std::unordered_set<std::string> visited;
    diagnosticPath_ = configPath_;
    auto path = ark::os::GetAbsolutePath(configPath_);
    if (!Check(!path.empty(), diagnostic::CONFIG_FILE_OPEN_FAILED, {configPath_})) {
        return false;
    }
    while (true) {
        if (!Check(visited.insert(path).second, diagnostic::CONFIG_EXTENDS_CYCLE, {})) {
            return false;
        }
        auto text = ReadConfig(path);
        if (!text) {
            return false;
        }
        configs.push_back({diagnosticPath_, ParentPath(path), std::make_unique<JsonObject>(*text)});
        const auto &config = configs.back().config;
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
        path = ark::os::GetAbsolutePath(ResolveConfigLocation(*base, configs.back().directory));
        if (!Check(!path.empty(), diagnostic::UNRESOLVED_CONFIG_PATH, {*base})) {
            return false;
        }
        diagnosticPath_ = path;
#else
        break;
#endif
    }

    for (auto it = configs.rbegin(); it != configs.rend(); ++it) {
        const auto &[file, dir, config] = *it;
        diagnosticPath_ = file;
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
    diagnosticPath_.clear();
    return true;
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
    if (!Check(!rel.empty(), diagnostic::NOT_ROOT_DIRECTORY, {sRootDir.str(), sSrc.str()})) {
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
