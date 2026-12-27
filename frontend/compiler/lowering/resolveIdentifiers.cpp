/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

#include "resolveIdentifiers.h"

#include <algorithm>
#include <iterator>

#include "ir/base/classDefinition.h"
#include "ir/ets/module.h"
#include "ir/statements/classDeclaration.h"
#include "util/options.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

static void DumpAstOutput(parser::Program *program, [[maybe_unused]] const std::string &dumpAstFile)
{
#ifdef ARKTSCONFIG_USE_FILESYSTEM
    auto dumpAstFilePath = fs::path(dumpAstFile);
    fs::create_directories(dumpAstFilePath.parent_path());
    std::ofstream outputFile(dumpAstFilePath);
    if (outputFile.is_open()) {
        outputFile << program->Dump() << std::endl;
        outputFile.close();
    }
#else
    std::cout << program->Dump() << std::endl;
#endif
}

// Keep the declaration order seen by later syntax readers independent of
// the order in which the binder happens to resolve references.
static void OrderModuleDeclarations(parser::Program *program)
{
    if (program->IsASTLowered()) {
        return;
    }
    auto &statements = program->Ast()->StatementsForUpdates();
    if (program->Is<util::ModuleKind::SIMULT_MAIN>()) {
        for (auto *statement : statements) {
            if (statement->Parent() == program->Ast()) {
                statement->SetParent(nullptr);
            }
        }
        statements.clear();
        return;
    }

    auto first = std::find_if(statements.rbegin(), statements.rend(), [](auto *statement) {
        return statement->IsResolvedImportDeclaration();
    }).base();
    auto global = std::find_if(first, statements.end(), [](auto *statement) {
        return statement->IsClassDeclaration() && statement->AsClassDeclaration()->Definition()->IsGlobal();
    });
    if (global != statements.end() && first != global) {
        std::rotate(first, global, std::next(global));
    }
}

bool PrepareModuleDeclarations::Perform()
{
    auto *program = Context()->parserProgram;
    ES2PANDA_ASSERT(program != nullptr);

    static bool firstDump = true;
    if (Options()->IsDumpAst() && firstDump) {
        firstDump = false;
        if (!Options()->GetDumpAstOutput().empty()) {
            DumpAstOutput(program, Options()->GetDumpAstOutput());
        } else {
            std::cout << program->Dump() << std::endl;
        }
    }

    if (Options()->IsDumpAstOnlySilent()) {
        program->DumpSilent();
    }

    if (Options()->IsParseOnly()) {
        return true;
    }

    program->GetExternalDecls()->Visit(OrderModuleDeclarations);
    OrderModuleDeclarations(program);
    return true;
}

bool ResolveIdentifiers::Perform()
{
    auto *program = Context()->parserProgram;
    auto *binder = program->Binder();
    binder->SetProgram(program);
    binder->IdentifierAnalysis();
    return true;
}

}  // namespace ark::es2panda::compiler
