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

#ifndef ES2PANDA_CHECKER_OBJECT_MEMBERS_H
#define ES2PANDA_CHECKER_OBJECT_MEMBERS_H

#include "checker/types/ets/objectType.h"
#include "libarkbase/utils/span.h"

#include <memory>
#include <vector>

namespace ark::es2panda::checker {
class ObjectMemberStorage final {
public:
    explicit ObjectMemberStorage(ArenaAllocator *allocator);
    ~ObjectMemberStorage();
    NO_COPY_SEMANTIC(ObjectMemberStorage);
    NO_MOVE_SEMANTIC(ObjectMemberStorage);

private:
    friend class ObjectMemberQuery;
    class Impl;
    std::unique_ptr<Impl> impl_;
};

// Declaration identities live in the binder. Member collections are versioned
// query results: completed records never change, and applications depend on the
// exact source record used to specialize them. Lowerings publish a replacement
// after changing a declaration; old borrowed collections remain alive.
class ObjectMemberQuery final {
public:
    explicit ObjectMemberQuery(Checker *checker);
    void Resolve(ObjectType const *object);
    ArenaVector<Signature const *> const &Constructors(ObjectType const *object);
    std::vector<Signature const *> AbstractSignatures(ObjectType const *object);
    bool IsComplete(ObjectType const *object) const;
    void Insert(ObjectType const *object, PropertyType kind, varbinder::LocalVariable *variable,
                util::StringView name = util::StringView {});
    void Insert(ObjectType const *object, PropertyType kind, Span<varbinder::LocalVariable *const> variables);
    void RefreshConstructors(ObjectType const *object);
    static void ReplaceDeclarationSignature(Signature const *previous, Signature const *current);

private:
    friend class ObjectType;
    auto &ResolveEntry(ObjectType const *object);
    ObjectType::PropertyMap const &Bindings(ObjectType const *object, PropertyType kind);
    varbinder::LocalVariable *FindBinding(ObjectType const *object, PropertyType kind, util::StringView name);
    void ResolveBinding(ObjectType const *object, varbinder::LocalVariable *binding);
    void DeclareModuleMembers(ObjectType const *owner);
    void DeclareMembers(ObjectType const *owner);
    void Specialize(ObjectType const *object, ObjectType const *base);

    Checker *const checker_;
    ObjectMemberStorage::Impl &storage_;
};
}  // namespace ark::es2panda::checker
#endif
