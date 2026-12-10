/**
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#ifndef PANDA_PLUGINS_ETS_RUNTIME_ANI_INTERACTION_API_H
#define PANDA_PLUGINS_ETS_RUNTIME_ANI_INTERACTION_API_H

#include <cstdint>
#include <string_view>

#include "plugins/ets/runtime/ani/ani.h"

namespace ark::ets::ani {
const __ani_interaction_api *GetInteractionAPI();
bool IsVersionSupported(uint32_t version);

// Keep the exact legacy signatures in both dispatch tables. A stale binary calling a retired slot receives
// ANI_ERROR without inspecting its arguments, modifying its output, or entering managed/verified code.
template <typename... Args>
static constexpr ani_status RejectRetiredOperation(Args...)
{
    return ANI_ERROR;
}

struct EnumArrayNames {
    static constexpr std::string_view NAMES = "#NamesArray";
    static constexpr std::string_view VALUES = "#ValuesArray";
    static constexpr std::string_view STRING_VALUES = "#StringValuesArray";
    static constexpr std::string_view BOXED_ITEMS = "#ItemsArray";
};
}  // namespace ark::ets::ani

#endif  // PANDA_PLUGINS_ETS_RUNTIME_ANI_INTERACTION_API_H
