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

#ifndef ES2PANDA_VARBINDER_EARLY_TYPE_LOOKUP_H
#define ES2PANDA_VARBINDER_EARLY_TYPE_LOOKUP_H

#include "generated/tokenType.h"

#include <string_view>
#include <unordered_set>

namespace ark::es2panda::ir {
class TypeNode;
}

namespace ark::es2panda::parser {
class Program;
}

namespace ark::es2panda::varbinder {
class Binder;
class Scope;

// Enum layout precedes import binding because it replaces each enum with its
// runtime class. At this point any import of a name hides the standard type,
// regardless of which declaration the provider eventually supplies.
class EarlyTypeLookup final {
public:
    EarlyTypeLookup(Binder *binder, parser::Program *program);
    lexer::TokenType Builtin(const ir::TypeNode *type, const Scope *scope) const;

private:
    std::unordered_set<std::string_view> imports_;
};
}  // namespace ark::es2panda::varbinder

#endif
