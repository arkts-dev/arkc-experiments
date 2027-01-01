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

#ifndef ES2PANDA_UTIL_PROJECT_SOURCES_H
#define ES2PANDA_UTIL_PROJECT_SOURCES_H

#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace ark::es2panda {
class ArkTsConfig;

// A snapshot of one build's inputs. Paths and module names are separate namespaces.
class ProjectSources final {
    using Modules = std::map<std::string, std::string, std::less<>>;

public:
    using Module = Modules::value_type;
    ProjectSources() = default;
    ProjectSources(const ProjectSources &) = delete;
    ProjectSources &operator=(const ProjectSources &) = delete;

    bool Collect(const ArkTsConfig &config);
    // Replace each spelling with its project key, preserving the caller's order.
    bool Collect(const ArkTsConfig &config, std::vector<std::string> &files, std::string_view inputPath = {},
                 std::string_view input = {});
    bool Contains(std::string_view path) const
    {
        return files_.find(path) != files_.end();
    }

    const Module *Find(std::string_view name) const;
    bool HasImplementation(std::string_view name) const
    {
        return implementations_.find(name) != implementations_.end();
    }

    bool HasImplementationWithPrefix(std::string_view prefix) const
    {
        auto it = implementations_.lower_bound(prefix);
        return it != implementations_.end() && std::string_view(it->first).substr(0, prefix.size()) == prefix;
    }

    const Module *ModuleForFile(std::string_view path) const;
    bool IsPart(std::string_view path) const;
    std::vector<std::string> Roots(bool includeDeclarations) const;
    std::string Destination(const ArkTsConfig &config, const std::string &file) const;
    static std::string OutputPath(std::string_view name, std::string_view directory);

private:
    Modules implementations_;
    Modules declarations_;
    struct File {
        const Module *root {};
        bool part {};
    };
    std::map<std::string, File, std::less<>> files_;
};
}  // namespace ark::es2panda

#endif  // ES2PANDA_UTIL_PROJECT_SOURCES_H
