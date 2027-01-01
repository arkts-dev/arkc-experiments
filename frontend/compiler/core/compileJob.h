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
#include "util/eheap.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::ir {
class AstNode;
}  // namespace ark::es2panda::ir

namespace ark::es2panda::varbinder {
class FunctionScope;
}  // namespace ark::es2panda::varbinder

namespace ark::es2panda::public_lib {
struct Context;
}  // namespace ark::es2panda::public_lib

namespace ark::es2panda::tir {
struct Body;
}  // namespace ark::es2panda::tir

namespace ark::es2panda::compiler {
class Emitter;
class IRNode;

// The compiler thread selects instructions and records dependencies. Workers
// encode the resulting instructions into a private program element.
class CompileJob final {
public:
    CompileJob(public_lib::Context *context, varbinder::FunctionScope *scope, tir::Body const *body);

    NO_COPY_SEMANTIC(CompileJob);
    NO_MOVE_SEMANTIC(CompileJob);
    ~CompileJob() = default;

    void Run();

    ProgramElement *GetProgramElement()
    {
        return &programElement_;
    }

private:
    Emitter *emitter_;
    SArenaAllocator arena_ {ScopedAllocatorsManager::CreateAllocator()};
    SArenaVector<IRNode *> instructions_ {arena_.Adapter()};
    const ir::AstNode *entryOrigin_ {};
    uint32_t totalRegs_ {};
    ProgramElement programElement_;
};
}  // namespace ark::es2panda::compiler

#endif
