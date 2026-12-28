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

#include <fstream>
#include <map>

namespace ark::es2panda::compiler {

static std::string CheckedDeclaration(public_lib::Context *ctx, parser::Program *prog)
{
    ir::Declgen dg {ctx};
    ir::SrcDumper dumper {&dg};
    prog->Ast()->Dump(&dumper);
    dumper.GetDeclgen()->Run();

    return dg.Header(*prog) + dumper.Str();
}

static bool WriteDeclarations(const std::string &path, const std::map<std::string, std::string> &declarations)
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
    std::ofstream out(path, std::ios::binary);
    out.write(reinterpret_cast<const char *>(bytes.data()), bytes.size());
    out.close();
    return out.good();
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
            auto text = CheckedDeclaration(context, program);
            if (!path.empty()) {
                declarations.emplace(program->ModuleName(), text);
            }
            if (embed) {
                context->moduleDeclarations.emplace(program->GlobalClass(), std::move(text));
            }
        }
    });
    if (!path.empty() && !WriteDeclarations(path, declarations)) {
        context->diagnosticEngine->LogFatalError(diagnostic::OPEN_FAILED, util::DiagnosticMessageParams {path},
                                                lexer::SourcePosition {});
        return false;
    }
    return true;
}

}  // namespace ark::es2panda::compiler
