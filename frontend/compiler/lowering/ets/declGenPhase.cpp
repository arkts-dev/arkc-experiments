/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/ets/declGenPhase.h"
#include "ir/srcDump.h"
#include "parser/program/program.h"

namespace ark::es2panda::compiler {

static void CallDeclgen(public_lib::Context *ctx, parser::Program *prog)
{
    ir::Declgen dg {ctx};
    ir::SrcDumper dumper {&dg};
    prog->Ast()->Dump(&dumper);
    dumper.GetDeclgen()->Run();

    ctx->moduleDeclarations.emplace(prog->GlobalClass(), dg.Header(*prog) + dumper.Str());
}

bool DeclGenPhase::Perform()
{
    auto *context = Context();
    const auto *options = context->config->options;
    if (!options->IsGenStdlib() && !options->IsEmitDeclaration()) {
        return true;
    }

    // Take the declaration snapshot before executable lowering changes the
    // checked tree. Each producer writes the snapshot for its own module.
    return ProgramsToBeEmittedSelector::Apply(context, [context](parser::Program *program) {
        // The simultaneous root only coordinates the emitting source modules.
        if (!program->Is<util::ModuleKind::SIMULT_MAIN>() &&
            (program != context->parserProgram || !context->config->options->IsGenStdlib())) {
            CallDeclgen(context, program);
        }
    });
}

}  // namespace ark::es2panda::compiler
