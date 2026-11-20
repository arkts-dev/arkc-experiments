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

#ifndef ES2PANDA_CHECKER_SCOPE_CONTEXT_H
#define ES2PANDA_CHECKER_SCOPE_CONTEXT_H

#include "libarkbase/macros.h"

namespace ark::es2panda::parser {
class Program;
}
namespace ark::es2panda::varbinder {
class Scope;
}
namespace ark::es2panda::checker {
class Checker;

class ScopeContext final {
public:
    explicit ScopeContext(Checker *checker, varbinder::Scope *newScope);
    ~ScopeContext();
    NO_COPY_SEMANTIC(ScopeContext);
    NO_MOVE_SEMANTIC(ScopeContext);

private:
    Checker *checker_;
    varbinder::Scope *prevScope_;
    parser::Program *prevProgram_;
};
}  // namespace ark::es2panda::checker

#endif  // ES2PANDA_CHECKER_SCOPE_CONTEXT_H
