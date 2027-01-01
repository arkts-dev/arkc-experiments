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

#include "ImportCache.h"
#include "generated/signatures.h"
#include "util/es2pandaMacros.h"
#include "util/memoryUsage.h"
#include "schemaMetadataGenerated.h"

#include <algorithm>
#include <utility>

namespace ark::es2panda::parser {

template <typename Entries>
static auto FindBinding(const Entries *entries, std::string_view name) -> decltype(entries->Get(0))
{
    if (entries == nullptr) {
        return nullptr;
    }
    // The lookup key can be a slice of the declaration text.
    auto it = std::lower_bound(entries->begin(), entries->end(), name, [](auto *item, auto key) {
        return item->name()->string_view() < key;
    });
    return it != entries->end() && (*it)->name()->string_view() == name ? *it : nullptr;
}

const Metadata::NamedImport *CompiledModule::FindImport(std::string_view name) const
{
    return FindBinding(entry->imports(), name);
}

const Metadata::ReExport *CompiledModule::FindReExport(std::string_view name) const
{
    return FindBinding(entry->forwarded(), name);
}

std::string_view CompiledModule::ForwardedName(std::string_view provider, std::string_view local) const
{
    if (auto *entries = entry->forwarded()) {
        for (auto *item : *entries) {
            if (item->local()->string_view() == local && item->provider()->string_view() == provider &&
                item->name()->string_view() != compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY) {
                return item->name()->string_view();
            }
        }
    }
    return {};
}

ImportBuffer::ImportBuffer(util::ModuleKind sourceKind, std::string sourcePath, std::string text)
    : kind(sourceKind), path(std::move(sourcePath)), contents(std::move(text))
{
    ES2PANDA_ASSERT(kind != util::ModuleKind::METADATA_DECL && kind != util::ModuleKind::UNKNOWN);
}

ImportBuffer::ImportBuffer(std::string sourcePath, CompiledModule module)
    : kind(util::ModuleKind::CACHE_DECL), path(std::move(sourcePath)), contents(std::move(module))
{
}

std::string_view ImportBuffer::Source() const
{
    if (const auto *module = std::get_if<CompiledModule>(&contents)) {
        return module->entry->text()->string_view();
    }
    return std::get<std::string>(contents);
}

ImportBuffer::ImportBuffer(std::string abcPath, std::vector<uint8_t> metadata)
    : kind(util::ModuleKind::METADATA_DECL), path(std::move(abcPath)), contents(std::move(metadata))
{
}

ImportBufferPtr ImportCache::Find(std::string_view key) const
{
    std::lock_guard lock(mutex_);
    auto it = files_.find(std::string(key));
    return it == files_.end() ? nullptr : it->second;
}

ImportBufferPtr ImportCache::Store(std::string_view key, util::ModuleKind kind, std::string path, std::string text)
{
    std::lock_guard lock(mutex_);
    std::string name(key);
    auto entry = files_.find(name);
    // Preserve the first provider. Only a declaration can supersede its source.
    bool const promote = entry != files_.end() && entry->second->kind != util::ModuleKind::CACHE_DECL &&
                         kind == util::ModuleKind::CACHE_DECL;
    if (promote && path.empty()) {
        path = entry->second->path;
    }
    auto buffer = std::make_shared<ImportBuffer>(kind, std::move(path), std::move(text));
    if (entry == files_.end()) {
        files_.emplace(std::move(name), buffer);
    } else if (promote) {
        entry->second = buffer;
    }
    return buffer;
}

util::MemoryUsage ImportCache::SourceUsage() const
{
    std::lock_guard lock(mutex_);
    util::MemoryUsage result;
    for (auto const &entry : files_) {
        auto const &text = std::get<std::string>(entry.second->contents);
        result.Add(1, text.size(), text.capacity());
    }
    return result;
}

void ImportCache::Clear()
{
    std::lock_guard lock(mutex_);
    files_.clear();
}

}  // namespace ark::es2panda::parser
