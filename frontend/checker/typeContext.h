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

#include <memory>
#include <utility>
#include "util/eheap.h"
#include "checker/querySystem.h"

namespace ark::es2panda::checker {
class Type;
class ArrayType;
class GlobalTypesHolder;

// Storage for one checker input view. Rechecking creates a new owner; older
// views remain alive while unchanged declarations can still refer to them.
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
    void ResetGlobalTypes();
    void AdoptGlobalTypes(GlobalTypesHolder *types)
    {
        globalTypes_ = types;
    }

    // Structural construction only. The caller supplies the assembly element;
    // unboxing and builtin signature checking are separate semantic operations.
    std::pair<ArrayType *, bool> InternArray(Type *element, bool isValueArray, Type *assemblyElement);
    void ClearArrayInterning();

private:
    friend class Checker;
    class TypeInterners;
    ArenaAllocator *const allocator_;
    GlobalTypesHolder *globalTypes_;
    std::unique_ptr<TypeInterners> interners_;
    QuerySystem queries_;
};
}  // namespace ark::es2panda::checker

#endif
