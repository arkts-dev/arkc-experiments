/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "generated/diagnostic.h"
#include "lexer/lexer.h"
#include "libarkbase/os/file.h"
#include "libarkbase/os/filesystem.h"
#include "libarkbase/os/mem.h"
#include "util/arktsconfig.h"
#include "util/eheap.h"
#include "util/helpers.h"
#include "util/projectSources.h"

#include <algorithm>
#include <optional>

namespace ark::es2panda {

static bool IsDeclaration(std::string_view file)
{
    return util::Helpers::EndsWith(file, ".d.ets");
}

// The lexer normally needs just the first page. Map the source so that long
// comments before the header do not require a separate prefix grammar.
static std::optional<lexer::ModuleHeader> ReadHeader(const std::string &path)
{
    auto file = os::file::Open(path, os::file::Mode::READONLY);
    if (!file.IsValid()) {
        return std::nullopt;
    }
    os::file::FileHolder holder(file);
    auto size = file.GetFileSize();
    if (!size) {
        return std::nullopt;
    }
    if (size.Value() == 0) {
        return lexer::ModuleHeader {};
    }
    auto data = os::mem::MapFile(file, os::mem::MMAP_PROT_READ, os::mem::MMAP_FLAG_PRIVATE, size.Value());
    if (data.Get() == nullptr) {
        return std::nullopt;
    }
    return lexer::Lexer::ReadModuleHeader({reinterpret_cast<const char *>(data.Get()), size.Value()});
}

bool ProjectSources::Collect(const ArkTsConfig &config)
{
    auto files = GetSourceList(config);
    return Collect(config, files);
}

bool ProjectSources::Collect(const ArkTsConfig &config, std::vector<std::string> &files, std::string_view inputPath,
                             std::string_view input)
{
    // One file may be selected by several patterns, or passed through a symlink.
    for (auto &file : files) {
        if (Contains(file)) {
            continue;
        }
        auto path = ark::os::GetAbsolutePath(file);
        if (!config.Check(!util::Helpers::EndsWith(path, ".abc"), diagnostic::BYTECODE_AS_SOURCE, {file}) ||
            !config.Check(!path.empty() && ark::os::file::File::IsRegularFile(path), diagnostic::FILE_NOT_FOUND,
                          {file})) {
            return false;
        }
        file = std::move(path);
        files_.try_emplace(file);
    }

    EHeap::Scope scope;
    for (auto &[path, file] : files_) {
        auto header = path == inputPath ? lexer::Lexer::ReadModuleHeader(input) : ReadHeader(path);
        if (!config.Check(header.has_value(), diagnostic::CONFIG_FILE_OPEN_FAILED, {path})) {
            return false;
        }
        file.part = header->part;
        if (file.part || header->name.empty()) {
            continue;
        }
        const auto &name = header->name;
        auto dependency = config.Dependencies().find(name);
        // A declaration can accompany a provider. Their public APIs are
        // compared if the compilation actually loads both of them.
        if (dependency != config.Dependencies().end() && !IsDeclaration(path)) {
            return config.Check(false, diagnostic::DUPLICATE_RUNTIME_FILE_NAME,
                                {path, dependency->second.Path(), name});
        }
        auto &group = IsDeclaration(path) ? declarations_ : implementations_;
        auto [item, added] = group.try_emplace(name, path);
        if (!added) {
            return config.Check(false, diagnostic::DUPLICATE_RUNTIME_FILE_NAME, {path, item->second, name});
        }
        file.root = &*item;
    }
    return true;
}

const ProjectSources::Module *ProjectSources::Find(std::string_view name) const
{
    if (auto it = implementations_.find(name); it != implementations_.end()) {
        return &*it;
    }
    auto it = declarations_.find(name);
    return it == declarations_.end() ? nullptr : &*it;
}

const ProjectSources::Module *ProjectSources::ModuleForFile(std::string_view path) const
{
    auto it = files_.find(path);
    return it == files_.end() ? nullptr : it->second.root;
}

bool ProjectSources::IsPart(std::string_view path) const
{
    auto it = files_.find(path);
    return it != files_.end() && it->second.part;
}

std::vector<std::string> ProjectSources::Roots(bool includeDeclarations) const
{
    std::vector<std::string> roots;
    for (const auto &[path, file] : files_) {
        if (!file.part && (includeDeclarations || !IsDeclaration(path))) {
            roots.push_back(path);
        }
    }
    return roots;
}

std::string ProjectSources::Destination(const ArkTsConfig &config, const std::string &file) const
{
    if (const auto *module = ModuleForFile(file)) {
        return OutputPath(module->first, config.OutDir());
    }
#ifdef ARKTSCONFIG_USE_FILESYSTEM
    return config.ComputeDestination(file, config.RootDir(), config.OutDir()).string();
#else
    return {};
#endif
}

std::string ProjectSources::OutputPath(std::string_view name, std::string_view directory)
{
    std::string relative(name);
    std::replace(relative.begin(), relative.end(), '.', '/');
    return JoinPaths(std::string(directory), relative + ".abc");
}

}  // namespace ark::es2panda
