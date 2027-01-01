/*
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

#ifndef ES2PANDA_UTIL_OUTPUT_FILES_H
#define ES2PANDA_UTIL_OUTPUT_FILES_H

#include "util/es2pandaMacros.h"

#include <filesystem>
#include <functional>
#include <map>
#include <string>
#include <string_view>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::util {
class DiagnosticEngine;
class Path;

// One invocation, including every file of a project, publishes its outputs together.
class OutputFiles final {
public:
    explicit OutputFiles(DiagnosticEngine &diagnostics) : diagnostics_(diagnostics) {}
    ~OutputFiles();
    NO_COPY_SEMANTIC(OutputFiles);
    NO_MOVE_SEMANTIC(OutputFiles);

    void RegisterInput(std::string_view path);
    void RegisterSource(const Path &source);
    [[nodiscard]] std::string Stage(const std::string &path);
    [[nodiscard]] bool Write(const std::string &path, std::string_view contents);
    [[nodiscard]] bool Publish();

    void OnPublish(std::function<void()> action)
    {
        onPublish_.push_back(std::move(action));
    }

private:
    struct Entry {
        std::filesystem::path directory;
        bool backedUp {};
        bool installed {};
        bool keepBackup {};
    };
    void Rollback();

    DiagnosticEngine &diagnostics_;
    std::unordered_set<std::filesystem::path> inputs_;
    std::map<std::filesystem::path, Entry> files_;
    std::vector<std::function<void()>> onPublish_;
};
}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_OUTPUT_FILES_H
