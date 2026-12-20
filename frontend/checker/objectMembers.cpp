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

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/objectMembers.h"
#include "checker/typeContext.h"
#include "generated/diagnostic.h"
#include "ir/astNode.h"

#include <algorithm>
#include <unordered_map>

namespace ark::es2panda::checker {
class ObjectMemberStorage::Impl final {
public:
    using Map = ObjectType::PropertyMap;
    static constexpr size_t COUNT = static_cast<size_t>(PropertyType::COUNT);
    using Maps = std::array<Map const *, COUNT>;
    struct Record final {
        ArenaVector<Signature const *> const constructors;
        Maps const maps;
        bool const complete;
        ObjectType const *const base;
        Record const *const dependency;
        Record(ArenaVector<Signature const *> &&signatures, Maps properties, bool done, ObjectType const *source,
               Record const *sourceRecord)
            : constructors(std::move(signatures)),
              maps(properties),
              complete(done),
              base(source),
              dependency(sourceRecord)
        {
        }
    };
    struct Builder;
    struct Entry final {
        Record const *record {nullptr};
        Builder *active {nullptr};
    };

    // Recursive lookups borrow the current declaration's names. Only the
    // completed record survives this scope, even when checking throws.
    struct Builder final {
        Entry &entry;
        ArenaVector<Signature const *> constructors;
        Maps maps {};
        std::array<Map *, COUNT> writable {};
        Builder(ArenaAllocator *allocator, Entry &target, Record const *record)
            : entry(target), constructors(allocator->Adapter())
        {
            ES2PANDA_ASSERT(entry.active == nullptr);
            if (record != nullptr) {
                constructors = record->constructors;
                maps = record->maps;
            }
            entry.active = this;
        }

        ~Builder()
        {
            entry.active = nullptr;
        }

        NO_COPY_SEMANTIC(Builder);
        NO_MOVE_SEMANTIC(Builder);

        Map &Write(ArenaAllocator *arena, PropertyType kind)
        {
            auto index = static_cast<size_t>(kind);
            if (writable[index] == nullptr) {
                auto *map = arena->New<Map>(arena->Adapter());
                if (maps[index] != nullptr) {
                    map->insert(maps[index]->begin(), maps[index]->end());
                }
                maps[index] = writable[index] = map;
            }
            return *writable[index];
        }
    };
    explicit Impl(ArenaAllocator *arena) : allocator(arena), empty(arena->Adapter()), noConstructors(arena->Adapter())
    {
    }
    ArenaAllocator *const allocator;
    Map const empty;
    ArenaVector<Signature const *> const noConstructors;
    std::unordered_map<ObjectType const *, Entry> entries;

    template <class F>
    void Edit(ObjectType const *object, F const &change)
    {
        auto &entry = entries[object];
        if (entry.active != nullptr) {
            change(*entry.active);
            return;
        }
        Builder builder(allocator, entry, entry.record);
        change(builder);
        auto *previous = entry.record;
        entry.record = allocator->New<Record>(
            std::move(builder.constructors), builder.maps, previous != nullptr && previous->complete,
            previous == nullptr ? nullptr : previous->base, previous == nullptr ? nullptr : previous->dependency);
    }
};

ObjectMemberStorage::ObjectMemberStorage(ArenaAllocator *allocator) : impl_(std::make_unique<Impl>(allocator)) {}
ObjectMemberStorage::~ObjectMemberStorage() = default;

ObjectMemberQuery::ObjectMemberQuery(Checker *checker)
    : checker_(checker), storage_(*checker->Types().objectMembers_->impl_)
{
}

bool ObjectMemberQuery::IsComplete(ObjectType const *object) const
{
    auto found = storage_.entries.find(object);
    if (found == storage_.entries.end() || found->second.active != nullptr || found->second.record == nullptr ||
        !found->second.record->complete) {
        return false;
    }
    auto *record = found->second.record;
    if (record->base == nullptr) {
        return true;
    }
    auto base = storage_.entries.find(record->base);
    return base != storage_.entries.end() && base->second.active == nullptr &&
           base->second.record == record->dependency;
}

void ObjectMemberQuery::Resolve(ObjectType const *object)
{
    auto &entry = storage_.entries[object];
    if (entry.active != nullptr) {
        return;
    }
    auto *base = object->GetBaseType();
    if (base == object) {
        base = nullptr;
    }
    if (base != nullptr) {
        Resolve(base);
        if (!IsComplete(base)) {
            return;
        }
    }

    if (IsComplete(object)) {
        return;
    }

    auto *decl = object->GetDeclNode();
    if (decl == nullptr && object->HasObjectFlag(ObjectFlags::BUILTIN_TYPE)) {
        decl = object->SuperType()->GetDeclNode();
    }
    if (decl == nullptr) {
        ES2PANDA_ASSERT(checker_->IsAnyError());
        return;
    }
    TypeStackElement recursion(checker_, object, {{diagnostic::CIRCULAR_DEPENDENCY, {object->Name()}}}, decl->Start());
    if (recursion.HasTypeError()) {
        return;
    }

    // Rebuild an application from its base, never from a stale specialization.
    auto *initial = entry.record != nullptr && entry.record->base == nullptr ? entry.record : nullptr;
    ObjectMemberStorage::Impl::Builder builder(storage_.allocator, entry, initial);
    if (base == nullptr) {
        DeclareMembers(object);
    } else {
        Specialize(object, base);
    }
    auto *dependency = base == nullptr ? nullptr : storage_.entries.at(base).record;
    entry.record = storage_.allocator->New<ObjectMemberStorage::Impl::Record>(std::move(builder.constructors),
                                                                              builder.maps, true, base, dependency);
}

ObjectType::PropertyMap const &ObjectMemberQuery::Bindings(ObjectType const *object, PropertyType kind)
{
    Resolve(object);
    auto found = storage_.entries.find(object);
    if (found == storage_.entries.end()) {
        return storage_.empty;
    }
    auto &entry = found->second;
    auto *map = entry.active != nullptr   ? entry.active->maps[static_cast<size_t>(kind)]
                : entry.record != nullptr ? entry.record->maps[static_cast<size_t>(kind)]
                                          : nullptr;
    return map == nullptr ? storage_.empty : *map;
}

ArenaVector<Signature const *> const &ObjectMemberQuery::Constructors(ObjectType const *object)
{
    Resolve(object);
    auto found = storage_.entries.find(object);
    if (found == storage_.entries.end()) {
        return storage_.noConstructors;
    }
    auto &entry = found->second;
    return entry.active != nullptr   ? entry.active->constructors
           : entry.record != nullptr ? entry.record->constructors
                                     : storage_.noConstructors;
}

void ObjectMemberQuery::Insert(ObjectType const *object, PropertyType kind, varbinder::LocalVariable *variable,
                               util::StringView name)
{
    object->Domain().CheckType(variable->TsType());
    storage_.Edit(object, [&](auto &builder) {
        builder.Write(storage_.allocator, kind).insert_or_assign(name.Empty() ? variable->Name() : name, variable);
    });
}

void ObjectMemberQuery::AddConstructors(ObjectType const *object, ArenaVector<Signature const *> const &signatures)
{
    storage_.Edit(object, [&](auto &builder) {
        builder.constructors.insert(builder.constructors.end(), signatures.begin(), signatures.end());
    });
}

void ObjectMemberQuery::ReplaceDeclarationSignature(Signature const *previous, Signature const *current)
{
    if (previous == current || previous == nullptr || current == nullptr || previous->Owner() == nullptr) {
        return;
    }
    auto &storage = *previous->Domain().objectMembers_->impl_;
    auto found = storage.entries.find(previous->Owner());
    if (found == storage.entries.end()) {
        return;
    }
    auto &entry = found->second;
    auto replace = [&](auto &signatures) { std::replace(signatures.begin(), signatures.end(), previous, current); };
    if (entry.active != nullptr) {
        replace(entry.active->constructors);
    }
    if (entry.record != nullptr) {
        auto *record = entry.record;
        ArenaVector<Signature const *> constructors(record->constructors);
        replace(constructors);
        // Binder variables identify declarations, not frozen semantic shape.
        // Their immutable MethodType record was replaced by the declaration
        // publisher. Publish a new dependency token even when no name changed,
        // so already-specialized members cannot retain the earlier signature.
        entry.record = storage.allocator->New<ObjectMemberStorage::Impl::Record>(
            std::move(constructors), record->maps, record->complete, record->base, record->dependency);
    }
}

void ObjectMemberQuery::Invalidate()
{
    // Completed records belong to immutable type identities, including types
    // retained as opaque inputs across recheck. Changed declarations acquire new
    // type identities; resolving an old identity against the edited AST would
    // silently replace its member facts. Keep completed results and discard only
    // unfinished construction. Applications still validate their exact dependency.
    for (auto entry = storage_.entries.begin(); entry != storage_.entries.end();) {
        ES2PANDA_ASSERT(entry->second.active == nullptr);
        if (entry->second.record == nullptr || !entry->second.record->complete) {
            entry = storage_.entries.erase(entry);
        } else {
            ++entry;
        }
    }
}
}  // namespace ark::es2panda::checker
