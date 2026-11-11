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

#include "ir/astNodeFlags.h"
#include "checkerPhase.h"
#include "checker/checker.h"
#include "checker/ETSchecker.h"
#include "util/options.h"

namespace ark::es2panda::compiler {

void CheckerPhase::Setup()
{
    Context()->GetChecker()->Initialize(Context()->parserProgram->VarBinder());

    // for ast-cache using
    // NOTE(dkofanov): If present, the whole cache should be restored at once, at program-restoration. To be moved.
    if (Context()->parserProgram->VarBinder()->Extension() != ScriptExtension::ETS) {
        return;
    }
    Context()->GetChecker()->AsETSChecker()->ReputCheckerData();
}

static void MarkStatementsNoCleanup(parser::Program *program)
{
    for (auto stmt : program->Ast()->Statements()) {
        stmt->AddAstNodeFlags(ir::AstNodeFlags::NOCLEANUP);
    }
}

bool CheckerPhase::Perform()
{
    Context()->parserProgram->GetExternalDecls()->Visit([](auto *extProg) {
        if (!extProg->IsASTLowered()) {
            MarkStatementsNoCleanup(extProg);
        }
    });
    MarkStatementsNoCleanup(Context()->parserProgram);

    if (Options()->IsParseOnly()) {
        return true;
    }

    if (Context()->parserProgram->Extension() == ScriptExtension::ETS) {
        try {
            return Context()->GetChecker()->StartChecker(Context()->parserProgram->VarBinder(),
                                                        *Context()->config->options);
        } catch (std::exception &) {
            return false;
        }
    }

    return Context()->GetChecker()->StartChecker(Context()->parserProgram->VarBinder(), *Context()->config->options);
}
}  // namespace ark::es2panda::compiler
