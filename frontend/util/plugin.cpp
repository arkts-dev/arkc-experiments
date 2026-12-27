/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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
#include "util/plugin.h"

#include <utility>

namespace ark::es2panda::util {

std::optional<Plugin> Plugin::Load(const std::string &name)
{
    namespace loader = os::library_loader;
    auto library = loader::Load(loader::DYNAMIC_LIBRARY_PREFIX + name + loader::DYNAMIC_LIBRARY_SUFFIX);
    if (!library.HasValue()) {
        return std::nullopt;
    }

    Plugin plugin;
    plugin.library_ = std::move(library.Value());
    auto resolve = [&](const char *suffix) -> Hook {
        auto symbol = loader::ResolveSymbol(plugin.library_, name + suffix);
        if (!symbol.HasValue()) {
            return {};
        }
        return reinterpret_cast<void (*)(public_lib::Context *)>(symbol.Value());
    };
    plugin.afterParse = resolve("_AfterParse");
    plugin.afterCheck = resolve("_AfterCheck");
    if (!plugin.afterParse && !plugin.afterCheck) {
        return std::nullopt;
    }
    return plugin;
}

}  // namespace ark::es2panda::util
