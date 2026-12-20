/*
 * Copyright (c) 2021 - 2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CORE_COMPILE_JOB_H
#define ES2PANDA_COMPILER_CORE_COMPILE_JOB_H

#include "compiler/core/programElement.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::varbinder {
class FunctionScope;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::compiler {
class CompileJob final {
public:
    CompileJob(public_lib::Context *context, varbinder::FunctionScope *scope) : context_(context), scope_(scope) {}

    NO_COPY_SEMANTIC(CompileJob);
    NO_MOVE_SEMANTIC(CompileJob);
    ~CompileJob() = default;

    void Run();

    ProgramElement *GetProgramElement()
    {
        return &programElement_;
    }

private:
    public_lib::Context *const context_;
    varbinder::FunctionScope *const scope_;
    ProgramElement programElement_;
};
}  // namespace ark::es2panda::compiler

#endif
