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

#include <memory>
#include "checker/types/ets/objectType.h"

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
    ObjectType::PropertyMap const &Properties(ObjectType const *object, PropertyType kind);
    ArenaVector<Signature const *> const &Constructors(ObjectType const *object);
    bool IsComplete(ObjectType const *object) const;
    void Insert(ObjectType const *object, PropertyType kind, varbinder::LocalVariable *variable,
                util::StringView name = util::StringView {});
    void AddConstructors(ObjectType const *object, ArenaVector<Signature const *> const &signatures);
    void Invalidate();
    static void ReplaceDeclarationSignature(Signature const *previous, Signature const *current);

private:
    friend class ObjectMemberConstruction;
    friend void ResolveMembers(Checker *checker, ObjectType const *object);
    bool Begin(ObjectType const *object);
    void Publish(ObjectType const *object, ObjectType const *base);
    void Abort(ObjectType const *object);
    bool IsActive(ObjectType const *object) const;
    Checker *const checker_;
    ObjectMemberStorage::Impl &storage_;
};
}  // namespace ark::es2panda::checker
#endif
