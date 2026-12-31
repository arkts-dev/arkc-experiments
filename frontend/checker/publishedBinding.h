/**
 * Copyright (c) 2027 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_CHECKER_PUBLISHED_BINDING_H
#define ES2PANDA_CHECKER_PUBLISHED_BINDING_H

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace ark::es2panda::varbinder {
class Variable;
}

namespace ark::es2panda::checker {
class Checker;

// A forwarding module can rename an export, but cannot change its origin.
struct BindingOrigin {
    std::string_view module;
    std::string_view local;
    uint8_t kind;
};

BindingOrigin OriginOf(varbinder::Variable *binding);
std::vector<std::string> PublishedSignatures(Checker *checker, varbinder::Variable *binding);
}  // namespace ark::es2panda::checker

#endif
