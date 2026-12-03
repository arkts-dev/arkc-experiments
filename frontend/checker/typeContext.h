/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_TYPE_CONTEXT_H
#define ES2PANDA_CHECKER_TYPE_CONTEXT_H

#include "checker/querySystem.h"
#include "checker/types/type.h"
#include "util/eheap.h"

#include <memory>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class AstNode;
}
namespace ark::es2panda::checker {
class Type;
class ObjectType;
class Checker;
}  // namespace ark::es2panda::checker
namespace ark::es2panda::compiler {
checker::Type *BuildPartialTypeDeclaration(checker::Checker *, checker::ObjectType *, ir::AstNode *);
}

namespace ark::es2panda::checker {
class Type;
class ArrayType;
class ObjectType;
class GlobalTypesHolder;
class RuntimeTypeStorage;
class ObjectMemberStorage;

struct PendingObjectHeader {
    ObjectType *source;
    ObjectType *result;
    Substitution substitution;
};

// Compilation-owned semantic storage, shared by checking and lowering.
// Rechecking resets execution and invalidates semantic caches without replacing storage.
// This owner contains no active checker, relation, scope, or diagnostic state.
class GlobalTypeContext final {
public:
    explicit GlobalTypeContext(ArenaAllocator *allocator);
    ~GlobalTypeContext();
    NO_COPY_SEMANTIC(GlobalTypeContext);
    NO_MOVE_SEMANTIC(GlobalTypeContext);

    ArenaAllocator *Allocator() const
    {
        return allocator_;
    }
    GlobalTypesHolder *GlobalTypes() const
    {
        return globalTypes_;
    }

    void CheckDomain(const GlobalTypeContext &types) const;
    void CheckType(const Type *type) const;

    // Structural construction only; representation is a runtime query.
    std::pair<ArrayType *, bool> InternArray(Type *element, bool isValueArray, bool readonly = false);
    void ClearArrayInterning();

    ObjectType *FindObjectInstantiation(ObjectType *source, const std::string &key) const;
    void CacheObjectInstantiation(ObjectType *source, const std::string &key, ObjectType *value);

private:
    friend class Checker;
    friend class RuntimeTypeQuery;
    friend class EffectiveTypeQuery;
    friend class ObjectMemberQuery;
    friend void ConstructObjectHeader(Checker *, ObjectType *, ObjectType *, Substitution const &);
    friend void CompleteObjectHeaderApplications(Checker *, ObjectType *);
    friend void ResolveApplicationHeader(Checker *, ObjectType const *);
    friend Type *compiler::BuildPartialTypeDeclaration(Checker *, ObjectType *, ir::AstNode *);
    friend class RuntimeTypeStorage;
    class TypeInterners;
    ArenaAllocator *const allocator_;
    GlobalTypesHolder *globalTypes_;
    std::unique_ptr<TypeInterners> interners_;
    QuerySystem queries_;
    std::vector<PendingObjectHeader> pendingObjectHeaders_;
    // Generated declarations survive precisely when their source declarations
    // survive recheck. Their construction lifetime differs from memoized type
    // applications, which recheck discards even for unchanged dependencies.
    std::unordered_map<ObjectType *, ObjectType *> partialDeclarations_;
    std::unique_ptr<RuntimeTypeStorage> runtimeTypes_;
    std::unique_ptr<ObjectMemberStorage> objectMembers_;
};
}  // namespace ark::es2panda::checker

#endif
