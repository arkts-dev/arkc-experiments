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

#ifndef ES2PANDA_CHECKER_QUERY_CACHE_SCOPE_H
#define ES2PANDA_CHECKER_QUERY_CACHE_SCOPE_H

namespace ark::es2panda::checker {
// A query result is publishable only when every proof/construction dependency
// it read was complete. This execution-local scope crosses relation, apparent,
// effective and representation queries; it is not a semantic type/checking mode.
// Tracking only each subsystem's own recursion stack loses dependencies when
// one query normalizes an enclosing generic application through another query.
class QueryCacheScope final {
public:
    QueryCacheScope() : parent_(active_)
    {
        active_ = this;
    }
    ~QueryCacheScope()
    {
        active_ = parent_;
    }
    QueryCacheScope(QueryCacheScope const &) = delete;
    QueryCacheScope &operator=(QueryCacheScope const &) = delete;
    bool IsComplete() const noexcept
    {
        return complete_;
    }
    static void MarkIncomplete() noexcept
    {
        for (auto *scope = active_; scope != nullptr; scope = scope->parent_)
            scope->complete_ = false;
    }
    template <typename Map, typename Key, typename Value>
    void CacheResult(Map &map, Key const &key, Value const &value) const
    {
        if (complete_)
            map.emplace(key, value);
    }

private:
    inline static thread_local QueryCacheScope *active_ {nullptr};
    QueryCacheScope *const parent_;
    bool complete_ {true};
};
}  // namespace ark::es2panda::checker
#endif
