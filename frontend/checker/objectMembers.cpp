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
#include "checker/types/ets/methodType.h"
#include "generated/diagnostic.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <unordered_map>

namespace ark::es2panda::checker {
class ObjectMemberStorage::Impl final {
public:
    using Map = ObjectType::PropertyMap;
    static constexpr size_t COUNT = static_cast<size_t>(PropertyType::COUNT);
    using Maps = std::array<Map const *, COUNT>;
    struct Record final {
        Maps const maps;
        bool const complete;
        ObjectType const *const base;
        Record const *const dependency;
        Record(Maps properties, bool done, ObjectType const *source, Record const *sourceRecord)
            : maps(properties), complete(done), base(source), dependency(sourceRecord)
        {
        }
    };
    struct Builder;
    struct Entry final {
        Record const *record {nullptr};
        Builder *active {nullptr};
        ArenaVector<Signature const *> const *constructors {nullptr};
    };

    // Recursive lookups borrow the current declaration's names. Only the
    // completed record survives this scope, even when checking throws.
    struct Builder final {
        Entry &entry;
        Maps maps {};
        std::array<Map *, COUNT> writable {};
        Builder(Entry &target, Record const *record) : entry(target)
        {
            ES2PANDA_ASSERT(entry.active == nullptr);
            if (record != nullptr) {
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
        Builder builder(entry, entry.record);
        change(builder);
        auto *previous = entry.record;
        entry.record = allocator->New<Record>(
            builder.maps, previous != nullptr && previous->complete,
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

static ArenaVector<Signature const *> *DeclaredConstructors(Checker *checker, ir::ClassDefinition const *definition)
{
    auto methods = ir::ConstructorsInOrder(definition);
    auto *result = checker->Allocator()->New<ArenaVector<Signature const *>>(checker->Allocator()->Adapter());
    result->reserve(methods.size());
    for (auto *method : methods) {
        auto *binding = method->Id()->Variable();
        if (binding->TsType() == nullptr) {
            checker->GetTypeOfVariable(binding);
        }
        // Each overload retains its own source signature. The primary method
        // also names the group, whose first signature belongs to that method.
        auto *type = method->TsType();
        if (type != nullptr && type->IsMethodType()) {
            result->push_back(type->AsMethodType()->CallSignatures().front());
        }
    }
    return result;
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
    ObjectMemberStorage::Impl::Builder builder(entry, initial);
    auto *dependency = base == nullptr ? nullptr : storage_.entries.at(base).record;
    if (dependency == nullptr) {
        DeclareMembers(object);
    } else {
        Specialize(object, base);
    }
    entry.constructors = nullptr;
    if (base == nullptr && decl->IsClassDefinition() &&
        !checker_->Binder()->CanDeferMembers(decl->AsClassDefinition()->Scope())) {
        entry.constructors = DeclaredConstructors(checker_, decl->AsClassDefinition());
    }
    entry.record = storage_.allocator->New<ObjectMemberStorage::Impl::Record>(builder.maps, true, base, dependency);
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
    if (entry.constructors != nullptr) {
        return *entry.constructors;
    }
    auto *node = object->GetDeclNode();
    if (node == nullptr || !node->IsClassDefinition()) {
        return storage_.noConstructors;
    }
    auto *base = object->GetBaseType();
    ArenaVector<Signature const *> *result;
    if (base == nullptr || base == object) {
        result = DeclaredConstructors(checker_, node->AsClassDefinition());
    } else {
        // A recheck can reuse the class AST for a different declaration. Substitute
        // the original generic contract even on the first query of this application.
        auto const &original = Constructors(base);
        result = storage_.allocator->New<ArenaVector<Signature const *>>(storage_.allocator->Adapter());
        auto substitution = BuildApplicationSubstitution(object);
        result->reserve(original.size());
        for (auto *signature : original) {
            result->push_back(signature->Substitute(checker_->Relation(), &substitution));
        }
    }
    if (entry.active == nullptr) {
        entry.constructors = result;
    }
    return *result;
}

void ObjectMemberQuery::Insert(ObjectType const *object, PropertyType kind, varbinder::LocalVariable *variable,
                               util::StringView name)
{
    object->Domain().CheckType(variable->TsType());
    storage_.Edit(object, [&](auto &builder) {
        builder.Write(storage_.allocator, kind).insert_or_assign(name.Empty() ? variable->Name() : name, variable);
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
    if (entry.constructors != nullptr && previous->HasSignatureFlag(SignatureFlags::CONSTRUCTOR)) {
        auto *updated = storage.allocator->New<ArenaVector<Signature const *>>(*entry.constructors);
        std::replace(updated->begin(), updated->end(), previous, current);
        entry.constructors = updated;
    }
    if (entry.record != nullptr) {
        auto *record = entry.record;
        // Binder variables identify declarations, not frozen semantic shape.
        // Their immutable MethodType record was replaced by the declaration
        // publisher. Publish a new dependency token even when no name changed,
        // so already-specialized members cannot retain the earlier signature.
        entry.record = storage.allocator->New<ObjectMemberStorage::Impl::Record>(
            record->maps, record->complete, record->base, record->dependency);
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
