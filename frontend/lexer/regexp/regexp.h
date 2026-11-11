/**
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_PARSER_CORE_REGEXP_H
#define ES2PANDA_PARSER_CORE_REGEXP_H

#include <cstdint>

#include "util/enumbitops.h"

namespace ark::es2panda::lexer {

using ENUMBITOPS_OPERATORS;

enum class RegExpFlags : uint32_t {
    EMPTY = 0U,
    GLOBAL = 1U << 0U,
    IGNORE_CASE = 1U << 1U,
    MULTILINE = 1U << 2U,
    DOTALL = 1U << 3U,
    UNICODE = 1U << 4U,
    STICKY = 1U << 5U,
};

}  // namespace ark::es2panda::lexer

template <>
struct enumbitops::IsAllowedType<ark::es2panda::lexer::RegExpFlags> final : std::true_type {};

#endif
