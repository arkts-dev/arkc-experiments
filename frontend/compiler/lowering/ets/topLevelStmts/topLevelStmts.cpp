/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

#include "compiler/lowering/ets/topLevelStmts/globalClassHandler.h"
#include "compiler/lowering/ets/topLevelStmts/topLevelStmts.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/ets/module.h"
#include "ir/statements/expressionStatement.h"
#include "ir/ts/tsInterfaceDeclaration.h"

namespace ark::es2panda::compiler {

static void AddExportModifierForInterface(ir::AstNode *const ast)
{
    auto body = ast->AsClassDeclaration()->Definition()->BodyForUpdate();
    for (auto it : body) {
        if (it->IsTSInterfaceDeclaration()) {
            it->AsTSInterfaceDeclaration()->AddModifiers(ir::ModifierFlags::EXPORT);
        }
    }
}

static void DeclareNamespaceExportAdjust(parser::Program *program)
{
    program->Ast()->Iterate([](ir::AstNode *const ast) {
        if (ast->IsClassDeclaration() && ast->AsClassDeclaration()->Definition()->IsNamespaceTransformed() &&
            ast->AsClassDeclaration()->Definition()->HasAnyModifier(ir::ModifierFlags::DECLARE) && (ir::IsExported(ast) || ir::IsDefaultExported(ast))) {
            AddExportModifierForInterface(ast);
        }
    });
}

static void CheckFileHeaderFlag(parser::Program *program)
{
    auto &statements = program->Ast()->StatementsForUpdates();
    if (statements.empty()) {
        return;
    }

    if (!statements.front()->IsExpressionStatement()) {
        return;
    }

    // If further processing based on "use static" is required later, such as throwing a warning or modifying the node,
    // perform the operation here.
    auto *expansion = statements.front()->AsExpressionStatement()->GetExpression();
    if (expansion->IsStringLiteral() && expansion->AsStringLiteral()->Str() == Signatures::STATIC_PROGRAM_FLAG) {
        statements.erase(statements.begin());
        return;
    }
}

bool TopLevelStatements::Perform()
{
    auto ctx = Context();
    parser::Program *globalProgram = ctx->parserProgram;
    CheckFileHeaderFlag(globalProgram);
    auto importsHandler = ImportExportDecls(ctx);
    importsHandler.IntroduceStdlibImportProgram();
    GlobalClassHandler globalClassIntroducer(ctx);
    // NOTE(dkofanov): Change 'Visit<false>' to 'Visit' when packages are merged:
    globalProgram->GetExternalDecls()->Visit<false>([&importsHandler, &globalClassIntroducer](auto *extProgram) {
        if (extProgram->IsASTLowered()) {
            return;
        }
        CheckFileHeaderFlag(extProgram);
        importsHandler.HandleGlobalStmts(extProgram);
        globalClassIntroducer.SetupGlobalClass(extProgram);
        extProgram->MaybeIteratePackage([](parser::Program *prog) { DeclareNamespaceExportAdjust(prog); });
    });

    importsHandler.HandleGlobalStmts(globalProgram);
    globalClassIntroducer.SetupGlobalClass(globalProgram);
    DeclareNamespaceExportAdjust(globalProgram);

    return true;
}

}  // namespace ark::es2panda::compiler
