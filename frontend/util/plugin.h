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
#ifndef ES2PANDA_UTIL_PLUGINS_H
#define ES2PANDA_UTIL_PLUGINS_H

#include "libarkbase/os/library_loader.h"

#include <functional>
#include <optional>
#include <string>

namespace ark::es2panda::public_lib {
struct Context;
}

namespace ark::es2panda::util {

class Plugin final {
    os::library_loader::LibraryHandle library_ {nullptr};

public:
    using Hook = std::function<void(public_lib::Context *)>;

    static std::optional<Plugin> Load(const std::string &name);

    Hook afterParse;
    Hook afterCheck;
};

}  // namespace ark::es2panda::util

#endif
