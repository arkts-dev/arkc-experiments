/**
 * Copyright (c) 2021 - 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_PROGRAM_ELEMENT_H
#define ES2PANDA_COMPILER_CORE_PROGRAM_ELEMENT_H

#include "compiler/base/literals.h"
#include "util/es2pandaMacros.h"

namespace ark::pandasm {
class Ins;
class Function;
}  // namespace ark::pandasm

namespace ark::es2panda::ir {
class ScriptFunction;
}

namespace ark::es2panda::compiler {
class ProgramElement final {
public:
    explicit ProgramElement() = default;
    ~ProgramElement();
    NO_COPY_SEMANTIC(ProgramElement);
    NO_MOVE_SEMANTIC(ProgramElement);

    std::set<std::string> &Strings();

    std::vector<LiteralBuffer> &BuffStorage();
    pandasm::Function *Function();
    ir::ScriptFunction const *SrcFunction() const;
    void SetFunction(pandasm::Function *func);
    void SetSrcFunction(ir::ScriptFunction const *func);

private:
    std::set<std::string> strings_;

    std::vector<LiteralBuffer> buffStorage_;
    pandasm::Function *asmFunc_ {};
    ir::ScriptFunction const *srcFunc_ {};
};
}  // namespace ark::es2panda::compiler
#endif
