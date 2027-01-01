/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "compiler/core/compilerImpl.h"
#include "assembler/assembly-program.h"
#include "checker/checker.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/ets/module.h"
#include "parser/parser.h"
#include "parser/program/program.h"
#include "public/public.h"
#include "schemaMetadataGenerated.h"
#include "util/memoryUsage.h"

#include <iostream>
#include <map>
#include <sstream>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::compiler {

static void DumpAst(std::ostream &out, const public_lib::Context &context)
{
    std::map<ir::AstNodeType, util::MemoryUsage> nodes;
    std::vector<ir::AstNode const *> work;
    for (auto const &program : context.programs) {
        if (program->Ast() != nullptr) {
            work.push_back(program->Ast());
        }
        if (auto *declarations = program->Declarations()) {
            work.insert(work.end(), declarations->units.begin(), declarations->units.end());
            for (auto request : declarations->requests) {
                if (request.source != nullptr) {
                    work.push_back(request.source);
                }
            }
        }
    }
    while (!work.empty()) {
        auto *node = work.back();
        work.pop_back();
        auto const size = ir::NodeSize(node->Type());
        nodes[node->Type()].Add(1, size, size);
        node->Iterate([&work](auto *child) { work.push_back(child); });
    }
    for (auto const &[kind, usage] : nodes) {
        usage.Print(out, "ast." + std::string(ir::ToString(kind)));
    }
}

static void DumpInstructions(std::ostream &out,
                             const std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> &programs)
{
    util::MemoryUsage instructions;
    util::MemoryUsage ids;
    std::unordered_set<std::string const *> distinct;
    util::MemoryUsage storage;
    for (auto const &entry : programs) {
        auto const &program = *entry.second;
        for (auto const *table : {&program.functionStaticTable, &program.functionInstanceTable}) {
            for (auto const &method : *table) {
                instructions.AddElements(method.second.ins);
                for (auto const &ins : method.second.ins) {
                    for (size_t i = 0; i < ins.IDSize(); ++i) {
                        auto const &id = ins.GetID(i);
                        ids.Add(1, id.size(), id.capacity());
                        if (distinct.insert(&id).second) {
                            storage.Add(1, id.size(), id.capacity());
                        }
                    }
                }
            }
        }
    }
    instructions.Print(out, "assembly.instructions");
    ids.Print(out, "assembly.id_uses");
    storage.Print(out, "assembly.id_text");
}

void DumpMemoryUsage(public_lib::Context *context,
                     const std::unordered_map<std::string, std::unique_ptr<pandasm::Program>> &programs)
{
    auto label = context->parserProgram->SourceFilePath().Utf8();
    if (context->sourceFile->filePath.empty() && programs.size() == 1U) {
        label = programs.begin()->first;
    }
    std::ostringstream out;
    out << "==== Memory for " << label
        << " (overlapping stores, bytes exclude allocator overhead) ====\n";
    util::MemoryUsage {1, EHeap::AllocatedSize(), EHeap::CommittedSize()}.Print(out, "arena");
    EHeap::Sources().DumpMemoryUsage(out);
    util::MemoryUsage lines;
    for (const auto &program : context->programs) {
        program->AddLineIndexUsage(lines);
    }
    lines.Print(out, "source.lines");
    context->importCache->SourceUsage().Print(out, "imports.session_text");
    util::MemoryUsage inputs;
    util::MemoryUsage interfaces;
    std::unordered_set<const std::string *> files;
    for (auto const &buffer : context->importBuffers) {
        if (auto *module = std::get_if<parser::CompiledModule>(&buffer->contents)) {
            const auto &file = *module->storage;
            if (files.insert(&file).second) {
                interfaces.Add(1, file.size(), file.capacity());
            }
        } else if (auto *text = std::get_if<std::string>(&buffer->contents)) {
            inputs.Add(1, text->size(), text->capacity());
        } else {
            const auto &data = std::get<std::vector<uint8_t>>(buffer->contents);
            inputs.Add(1, data.size(), data.capacity());
        }
    }
    inputs.Print(out, "imports.input_buffers");
    interfaces.Print(out, "imports.interfaces");
    util::MemoryUsage pending;
    util::MemoryUsage parsed;
    for (auto const &program : context->programs) {
        if (auto *declarations = program->Declarations()) {
            const auto *members = program->GetImportInfo().Interface()->entry->members();
            parsed.Add(declarations->units.size(), 0, 0);
            pending.Add(declarations->pending.size(), 0, 0);
            for (uint32_t i = 0; i < members->size(); ++i) {
                auto *entry = members->Get(i);
                auto bytes = entry->end() - entry->start();
                // Charge children individually, even if the namespace has been opened.
                for (auto j = i + 1U; j < entry->subtree_end();) {
                    auto *child = members->Get(j);
                    bytes -= child->end() - child->start();
                    j = child->subtree_end() == 0 ? j + 1U : child->subtree_end();
                }
                auto &usage = declarations->pending.count(entry->name()->string_view()) != 0 ? pending : parsed;
                usage.Add(0, bytes, bytes);
            }
        }
    }
    pending.Print(out, "parser.pending_declarations");
    parsed.Print(out, "parser.parsed_units");
    context->GetChecker()->Relation()->DumpMemoryUsage(out);
    context->allocatedValues.Print(out, "tir.allocated_values");
    DumpAst(out, *context);
    DumpInstructions(out, programs);
    std::cout << out.str();
}

}  // namespace ark::es2panda::compiler
