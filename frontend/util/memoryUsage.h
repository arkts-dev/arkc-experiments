/**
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

#ifndef ES2PANDA_UTIL_MEMORY_USAGE_H
#define ES2PANDA_UTIL_MEMORY_USAGE_H

#include <cstddef>
#include <ostream>
#include <string_view>

namespace ark::es2panda::util {

// One store's payload. Capacity includes unused slots, excluding allocator
// headers. A view of an arena-backed store overlaps the arena total.
struct MemoryUsage {
    size_t count {};
    size_t used {};
    size_t capacity {};

    void Add(size_t items, size_t bytes, size_t reserved)
    {
        count += items;
        used += bytes;
        capacity += reserved;
    }

    template <typename T>
    void AddElements(T const &container)
    {
        constexpr size_t WIDTH = sizeof(typename T::value_type);
        Add(container.size(), container.size() * WIDTH, container.capacity() * WIDTH);
    }

    void Print(std::ostream &out, std::string_view name) const
    {
        out << "@memory/" << name << " count=" << count << " used_bytes=" << used << " capacity_bytes=" << capacity
            << '\n';
    }
};

}  // namespace ark::es2panda::util

#endif  // ES2PANDA_UTIL_MEMORY_USAGE_H
