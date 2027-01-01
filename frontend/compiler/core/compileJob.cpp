/*
 * Copyright (c) 2021 - 2024 Huawei Device Co., Ltd.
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

#include "assembler/assembly-program.h"
#include "compiler/core/codeGen.h"
#include "compiler/core/compileJob.h"
#include "compiler/core/emitter.h"
#include "compiler/core/functionCompiler.h"
#include "compiler/core/regSpiller.h"
#include "ir/irnode.h"
#include "ir/statement.h"
#include "public/public.h"
#include "util/eheap.h"

namespace ark::es2panda::compiler {

CompileJob::CompileJob(public_lib::Context *context, varbinder::FunctionScope *scope, tir::Body const *body)
    : emitter_(context->emitter)
{
    RegSpiller regSpiller;
    CodeGen cg(&arena_, &regSpiller, context, scope, &programElement_);
    FunctionCompiler::Compile(&cg, body);
    FunctionEmitter(&cg, &programElement_).Generate();
    entryOrigin_ = cg.Debuginfo().EntryOrigin();
    totalRegs_ = cg.TotalRegsNum();
    instructions_.swap(cg.Insns());
}

void CompileJob::Run()
{
    auto &output = programElement_.Function()->ins;
    output.resize(instructions_.size());
    size_t index = 0;
    const ir::AstNode *previous = nullptr;
    parser::Program const *source = nullptr;
    lexer::LineIndex const *lines = nullptr;
    uint32_t debugLine = 0;
    for (const auto *ins : instructions_) {
        auto &encoded = output[index++];
        ins->Transform(&encoded, &programElement_, totalRegs_);
        const auto *node = ins->Node() == FIRST_NODE_OF_FUNCTION ? entryOrigin_ : ins->Node();
        if (node != nullptr) {
            if (node != previous) {
                auto pos = node->Start();
                if (!pos.HasExplicitLine() && pos.Program() != source) {
                    source = pos.Program();
                    lines = source == nullptr ? nullptr : &emitter_->SourceLines(source);
                }
                auto line = pos.Line(lines);
                debugLine = line == 0 ? static_cast<uint32_t>(-1) : static_cast<uint32_t>(line + 1U);
                previous = node;
            }
            encoded.insDebug.SetLineNumber(debugLine);
        }
    }
}
}  // namespace ark::es2panda::compiler
