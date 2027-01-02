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

#ifndef ES2PANDA_COMPILER_INCLUDE_COMPILER_IMPL_H
#define ES2PANDA_COMPILER_INCLUDE_COMPILER_IMPL_H

#include "compiler/core/compileQueue.h"
#include "es2panda.h"
#include "parser/program/ImportCache.h"

namespace ark::pandasm {
struct Program;
}  // namespace ark::pandasm

namespace ark::es2panda::public_lib {
struct Context;
}

namespace ark::es2panda::compiler {

std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> EmitProgram(const public_lib::Context &context,
                                                                              CompileQueue &queue);
void DumpMemoryUsage(public_lib::Context *context,
                     const std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> &programs);

class CompilationUnit final {
public:
    explicit CompilationUnit(const SourceFile &i, const util::Options &o, uint32_t s, util::DiagnosticEngine &de)
        : input(i), options(o), rawParserStatus(s), diagnosticEngine(de)
    {
    }

    // NOLINTBEGIN(misc-non-private-member-variables-in-classes)
    const SourceFile &input;
    const util::Options &options;
    uint32_t rawParserStatus;

    util::DiagnosticEngine &diagnosticEngine;
    // NOLINTEND(misc-non-private-member-variables-in-classes)
};

class CompilerImpl final {
public:
    explicit CompilerImpl(size_t threadCount, std::vector<util::Plugin> const *plugins)
        : queue_(threadCount), plugins_(plugins)
    {
    }
    NO_COPY_SEMANTIC(CompilerImpl);
    NO_MOVE_SEMANTIC(CompilerImpl);
    ~CompilerImpl() = default;

    std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> Compile(const CompilationUnit &unit,
                                                                               public_lib::Context *context);

    std::vector<util::Plugin> const &Plugins()
    {
        return *plugins_;
    }

    static void DumpAsm(const ark::pandasm::Program *prog);
    static std::string GetPhasesList();

    CompileQueue *Queue()
    {
        return &queue_;
    }

private:
    std::shared_ptr<parser::ImportCache> importCache_ = std::make_shared<parser::ImportCache>();
    CompileQueue queue_;
    std::vector<util::Plugin> const *plugins_;
};
}  // namespace ark::es2panda::compiler

#endif
