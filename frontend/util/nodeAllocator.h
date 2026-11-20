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

#ifndef ES2PANDA_UTIL_NODE_ALLOCATOR_H
#define ES2PANDA_UTIL_NODE_ALLOCATOR_H

#include "ir/astNode.h"
#include "util/eheap.h"

#include <utility>

namespace ark::es2panda::util {
class NodeAllocator final {
public:
    template <typename T, typename... Args>
    static T *NoSetParent(ArenaAllocator *alloc, Args &&...args)
    {
        return alloc->New<T>(std::forward<Args>(args)...);
    }

    template <typename T, typename... Args>
    static T *ForceSetParent(ArenaAllocator *alloc, Args &&...args)
    {
        auto *ret = NoSetParent<T>(alloc, std::forward<Args>(args)...);
        if (ret == nullptr) {
            return nullptr;
        }
        ret->Iterate([ret](ir::AstNode *child) { child->SetParent(ret); });
        return ret;
    }

    template <typename T, typename... Args>
    static T *Alloc(ArenaAllocator *alloc, Args &&...args)
    {
        auto *ret = NoSetParent<T>(alloc, std::forward<Args>(args)...);
        if (ret == nullptr) {
            return nullptr;
        }
        ret->Iterate([ret](ir::AstNode *child) {
            ES2PANDA_ASSERT(child->Parent() == nullptr);
            child->SetParent(ret);
        });
        return ret;
    }
};
}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_NODE_ALLOCATOR_H
