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

#ifndef ES2PANDA_PLUGIN_CALLABLE_H
#define ES2PANDA_PLUGIN_CALLABLE_H

#include <cstddef>
#include <string_view>

namespace ark::es2panda::plugin {

struct QualifiedName {
    std::string_view module;
    std::string_view name;
};

// An annotation's name is relative to the defining module. It retains
// enclosing namespaces even if the use site imports a shorter name.
using AnnotationMatch = bool (*)(QualifiedName);

// One descriptor per kind, with static lifetime. Only the name is serialized.
// The source signature excludes the implicit inputs to the physical call.
struct CallableKind {
    std::string_view name;
    size_t implicitArguments;
    AnnotationMatch matches;
};

}  // namespace ark::es2panda::plugin
#endif
