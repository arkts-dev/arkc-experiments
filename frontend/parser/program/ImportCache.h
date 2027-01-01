/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_IMPORT_CACHE_H
#define ES2PANDA_IMPORT_CACHE_H

#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <variant>
#include <vector>

namespace Metadata {
struct Module;
struct NamedImport;
struct ReExport;
}

namespace ark::es2panda::util {
struct MemoryUsage;

enum class ModuleKind : uint8_t {
    UNKNOWN,

    MODULE = 2,
    SOURCE_DECL,
    CACHE_DECL,
    // Value 5 is retired.
    SIMULT_MAIN = 6,

    METADATA_DECL
};

}  // namespace ark::es2panda::util

namespace ark::es2panda::parser {

// All modules selected from the same ETSD borrow slices of one immutable file.
struct CompiledModule {
    std::shared_ptr<const std::string> storage;
    const Metadata::Module *entry;
    const Metadata::NamedImport *FindImport(std::string_view name) const;
    const Metadata::ReExport *FindReExport(std::string_view name) const;
    std::string_view ForwardedName(std::string_view provider, std::string_view local) const;
};

// Programs in the arena borrow these buffers. The compilation owns every buffer
// it reads, even if a later publication replaces the entry in the source cache.
struct ImportBuffer final {
    ImportBuffer(util::ModuleKind sourceKind, std::string sourcePath, std::string text);
    ImportBuffer(std::string sourcePath, CompiledModule module);
    ImportBuffer(std::string abcPath, std::vector<uint8_t> metadata);
    std::string_view Source() const;

    util::ModuleKind const kind;
    std::string const path;
    std::variant<std::string, CompiledModule, std::vector<uint8_t>> const contents;
};

using ImportBufferPtr = std::shared_ptr<ImportBuffer const>;

// Only source files and published declarations are reusable across inputs.
// Declarations extracted from an ABC belong to that input's provider.
class ImportCache final {
public:
    ImportBufferPtr Find(std::string_view key) const;
    ImportBufferPtr Store(std::string_view key, util::ModuleKind kind, std::string path, std::string text);
    void Clear();
    util::MemoryUsage SourceUsage() const;

private:
    mutable std::mutex mutex_;
    std::unordered_map<std::string, ImportBufferPtr> files_;
};

}  // namespace ark::es2panda::parser

#endif  // ES2PANDA_IMPORT_CACHE_H
