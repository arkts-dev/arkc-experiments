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

#ifndef ES2PANDA_CHECKER_TYPE_EXPANSION_CONTEXT_H
#define ES2PANDA_CHECKER_TYPE_EXPANSION_CONTEXT_H

#include <mutex>
#include "util/es2pandaMacros.h"
#include "util/eheap.h"

namespace ark::es2panda::checker {
class Type;

// Shared by substitution and recursive alias expansion within one checking root.
// The depth limit and expansion schedule deliberately retain legacy behavior.
// Relation callers must suppress caching when expansion is incomplete.
class TypeExpansionContext final {
public:
    explicit TypeExpansionContext(ArenaAllocator *allocator) : depths_(allocator->Adapter()) {}
    NO_COPY_SEMANTIC(TypeExpansionContext);
    NO_MOVE_SEMANTIC(TypeExpansionContext);

    class Scope final {
    public:
        Scope(TypeExpansionContext &context, Type const *type) : context_(context), type_(type)
        {
            context_.Enter(type_);
        }
        ~Scope()
        {
            context_.Leave(type_);
        }
        NO_COPY_SEMANTIC(Scope);
        NO_MOVE_SEMANTIC(Scope);

    private:
        TypeExpansionContext &context_;
        Type const *const type_;
    };

    void Reset()
    {
        std::lock_guard<std::mutex> lock(mtx_);
        depths_.clear();
    }

    bool CanExpand(Type const *const type)
    {
        // This limitation makes sure that no type can be instantiated in infinite recursion. When declaring generic
        // classes with recursive types, so the generic class itself, we need to allow 2 depth of recursion, to make it
        // possible to reference the correct types of it's members and methods. 2 is possibly enough, because if we
        // chain expressions, every one of them will be rechecked separately, thus allowing another 2 recursion.
        constexpr auto MAX_RECURSIVE_TYPE_INST = 2;
        std::lock_guard<std::mutex> lock(mtx_);
        const auto foundType = depths_.find(type);
        bool const canExpand = foundType == depths_.end() || foundType->second < MAX_RECURSIVE_TYPE_INST;
        return canExpand;
    }

private:
    void Enter(Type const *const type)
    {
        std::lock_guard<std::mutex> lock(mtx_);
        if (const auto foundType = depths_.find(type); foundType != depths_.end()) {
            foundType->second += 1;
            return;
        }

        depths_.insert({type, 1});
    }

    void Leave(Type const *const type)
    {
        std::lock_guard<std::mutex> lock(mtx_);
        const auto foundType = depths_.find(type);
        if (foundType == depths_.end()) {
            return;
        }

        if (foundType->second > 1) {
            foundType->second -= 1;
            return;
        }

        depths_.erase(type);
    }

    std::mutex mtx_;
    ArenaMap<Type const *, int8_t> depths_;
};
}  // namespace ark::es2panda::checker

#endif
