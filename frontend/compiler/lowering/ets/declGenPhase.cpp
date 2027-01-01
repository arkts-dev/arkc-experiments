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
#include "checker/publishedBinding.h"
#include "generated/signatures.h"
#include "ir/srcDump.h"
#include "parser/program/program.h"
#include "schemaMetadataGenerated.h"
#include "util/outputFiles.h"
#include "varbinder/binder.h"

#include <map>

namespace ark::es2panda::compiler {

struct Declaration {
    parser::Program *program;
    std::string text;
    ir::DeclarationIndex index;
};

static auto WriteReExports(flatbuffers::FlatBufferBuilder &builder, const Declaration &declaration)
{
    using Entries = std::vector<flatbuffers::Offset<Metadata::ReExport>>;
    Entries entries;
    auto *program = declaration.program;
    const auto &exports = program->Exports();
    if (!exports.wildcards.empty() || !exports.aliases.empty()) {
        auto *binder = program->Binder();
        auto *checker = binder->GetContext()->GetChecker();
        auto bindings = binder->GetNamedExports(program);
        auto defaultName = Signatures::REEXPORT_DEFAULT_ANONYMOUSLY;
        if (exports.aliases.count(defaultName) != 0) {
            if (auto *binding = binder->FindNamedExport(program, defaultName)) {
                bindings.emplace(defaultName, binding);
            }
        }
        for (auto [name, binding] : bindings) {
            const auto origin = checker::OriginOf(binding);
            const auto &forwards = declaration.index.forwards.names;
            auto route = forwards.find(name.Utf8());
            if (origin.module == program->ModuleName() && route == forwards.end()) {
                continue;
            }
            auto clause = route == forwards.end() ? 0U : route->second.clause + declaration.index.imports.clauses.size();
            auto imported = clause != 0 && route->second.imported != name.Utf8()
                                ? builder.CreateSharedString(route->second.imported)
                                : 0;
            // A library can forward the same overload group through many
            // modules. Share the spelling and exact signature bytes.
            auto key = builder.CreateSharedString(name.Utf8());
            auto provider = builder.CreateSharedString(origin.module);
            auto local = builder.CreateSharedString(origin.local);
            std::vector<flatbuffers::Offset<flatbuffers::String>> signatures;
            for (const auto &signature : checker::PublishedSignatures(checker, binding)) {
                signatures.push_back(builder.CreateSharedString(signature));
            }
            auto group = signatures.empty() ? 0 : builder.CreateVector(signatures);
            entries.push_back(Metadata::CreateReExport(builder, key, provider, local, origin.kind, group, clause,
                                                       imported));
        }
    }
    return entries.empty() ? 0 : builder.CreateVector(entries);
}

static bool WriteDeclarations(util::OutputFiles &outputs, const std::string &path,
                              const std::map<std::string, Declaration> &declarations)
{
    // Build in key order so a change in source enumeration cannot invalidate clients.
    flatbuffers::FlatBufferBuilder builder;
    std::vector<flatbuffers::Offset<Metadata::Module>> modules;
    for (const auto &[name, declaration] : declarations) {
        auto key = builder.CreateSharedString(name);
        auto entries = WriteReExports(builder, declaration);
        std::vector<Metadata::BindingClause> clauses;
        for (const auto *group : {&declaration.index.imports, &declaration.index.forwards}) {
            for (auto clause : group->clauses) {
                clauses.emplace_back(clause.start, clause.request);
            }
        }
        auto routes = clauses.empty() ? 0 : builder.CreateVectorOfStructs(clauses);
        std::vector<flatbuffers::Offset<Metadata::NamedImport>> imports;
        for (const auto &[spelling, item] : declaration.index.imports.names) {
            auto local = builder.CreateSharedString(spelling);
            auto imported = item.imported == spelling ? 0 : builder.CreateSharedString(item.imported);
            imports.push_back(Metadata::CreateNamedImport(builder, local, item.clause, imported));
        }
        auto bindings = imports.empty() ? 0 : builder.CreateVector(imports);
        std::vector<flatbuffers::Offset<Metadata::Member>> members;
        members.reserve(declaration.index.members.size());
        for (const auto &member : declaration.index.members) {
            auto spelling = builder.CreateSharedString(member.name);
            members.push_back(Metadata::CreateMember(builder, spelling, member.start, member.end, member.exported,
                                                     member.record, member.defaultExport, member.subtreeEnd));
        }
        auto index = builder.CreateVector(members);
        modules.push_back(Metadata::CreateModule(builder, key, builder.CreateString(declaration.text), entries, index,
                                                 routes, bindings));
    }
    auto index = Metadata::CreateDeclarationIndex(builder, builder.CreateVector(modules),
                                                   Metadata::InterfaceVersion_CURRENT);
    builder.Finish(index, "ETSD");
    auto bytes = builder.GetBufferSpan();
    return outputs.Write(path, {reinterpret_cast<const char *>(bytes.data()), bytes.size()});
}

bool DeclGenPhase::Perform()
{
    auto *context = Context();
    const auto *options = context->options;
    const bool embed = options->IsEmitDeclaration();
    const auto &path = options->GetDeclarationOutput();
    if (!embed && path.empty()) {
        return true;
    }

    std::map<std::string, Declaration> declarations;
    ProgramsToBeEmittedSelector::Apply(context, [&](parser::Program *program) {
        if (!program->Is<util::ModuleKind::SIMULT_MAIN>() &&
            (program != context->parserProgram || !context->options->IsGenStdlib())) {
            Declaration decl {program, {}, {}};
            decl.text = ir::Declgen(context).Generate(*program, path.empty() ? nullptr : &decl.index);
            if (embed) {
                context->moduleDeclarations.emplace(program->GlobalClass(), decl.text);
            }
            if (!path.empty()) {
                declarations.emplace(program->ModuleName(), std::move(decl));
            }
        }
    });
    return path.empty() || WriteDeclarations(*context->outputs, path, declarations);
}

}  // namespace ark::es2panda::compiler
