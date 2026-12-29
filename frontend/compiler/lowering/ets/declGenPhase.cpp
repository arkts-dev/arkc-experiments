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
#include "schemaMetadataGenerated.h"
#include "util/outputFiles.h"

#include <map>

namespace ark::es2panda::compiler {

static bool WriteDeclarations(util::OutputFiles &outputs, const std::string &path,
                              const std::map<std::string, std::string> &declarations)
{
    // Build in key order so a change in source enumeration cannot invalidate clients.
    flatbuffers::FlatBufferBuilder builder;
    std::vector<flatbuffers::Offset<Metadata::Module>> modules;
    for (const auto &[name, text] : declarations) {
        auto key = builder.CreateString(name);
        auto data = builder.CreateVector(reinterpret_cast<const uint8_t *>(text.data()), text.size());
        modules.push_back(Metadata::CreateModule(builder, key, data));
    }
    builder.Finish(Metadata::CreateDeclarationIndex(builder, builder.CreateVector(modules)), "ETSD");
    auto bytes = builder.GetBufferSpan();
    return outputs.Write(path, {reinterpret_cast<const char *>(bytes.data()), bytes.size()});
}

bool DeclGenPhase::Perform()
{
    auto *context = Context();
    const auto *options = context->options;
    const bool embed = options->IsGenStdlib() || options->IsEmitDeclaration();
    const auto &path = options->GetDeclarationOutput();
    if (!embed && path.empty()) {
        return true;
    }

    std::map<std::string, std::string> declarations;
    ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        if (!program->Is<util::ModuleKind::SIMULT_MAIN>() &&
            (program != context->parserProgram || !context->options->IsGenStdlib())) {
            ir::Declgen dg {context};
            ir::SrcDumper dumper {&dg};
            program->Ast()->Dump(&dumper);
            dumper.DumpExports(*program);
            dg.Run();
            auto text = dumper.Str();
            if (!path.empty()) {
                declarations.emplace(program->ModuleName(), dg.DeclarationHeader(*program) + text);
            }
            if (embed) {
                context->moduleDeclarations.emplace(program->GlobalClass(), dg.Header(*program) + text);
            }
        }
    });
    return path.empty() || WriteDeclarations(*context->outputs, path, declarations);
}

}  // namespace ark::es2panda::compiler
