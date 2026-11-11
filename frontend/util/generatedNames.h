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

#ifndef ES2PANDA_UTIL_GENERATED_NAMES_H
#define ES2PANDA_UTIL_GENERATED_NAMES_H

#include <atomic>
#include <cstddef>

namespace ark::es2panda::util {
// One compilation owns the namespace used for synthetic identifiers.
class GeneratedNames final {
public:
    GeneratedNames() = default;
    GeneratedNames(const GeneratedNames &) = delete;
    GeneratedNames &operator=(const GeneratedNames &) = delete;
    GeneratedNames(GeneratedNames &&) = delete;
    GeneratedNames &operator=(GeneratedNames &&) = delete;

    std::size_t NextTemporary()
    {
        return temporary_.fetch_add(1U, std::memory_order_relaxed) + 1U;
    }

    std::size_t NextLambda()
    {
        return lambda_.fetch_add(1U, std::memory_order_relaxed);
    }

    // Used only at the existing lambda-phase boundary before its traversal.
    void ResetLambda()
    {
        lambda_.store(0U, std::memory_order_relaxed);
    }

private:
    std::atomic<std::size_t> temporary_ {0U};
    std::atomic<std::size_t> lambda_ {0U};
};
}  // namespace ark::es2panda::util

#endif
