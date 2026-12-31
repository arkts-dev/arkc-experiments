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
#include "compiler/lowering/ets/topLevelStmts/importExportDecls.h"
#include "compiler/lowering/ets/topLevelStmts/topLevelStmts.h"
#include "generated/signatures.h"
#include "ir/ets/module.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/statements/expressionStatement.h"
#include "parser/parser.h"
#include "util/perfMetrics.h"

namespace ark::es2panda::compiler {

static void RemoveStaticDirective(ir::Module *module)
{
    auto &statements = module->StatementsForUpdates();
    if (statements.empty() || !statements.front()->IsExpressionStatement()) {
        return;
    }
    const auto *expr = statements.front()->AsExpressionStatement()->GetExpression();
    if (expr->IsStringLiteral() && expr->AsStringLiteral()->Str() == Signatures::STATIC_PROGRAM_FLAG) {
        statements.front()->SetParent(nullptr);
        statements.erase(statements.begin());
    }
}

bool TopLevelStatements::Perform()
{
    auto *ctx = Context();
    {
        ES2PANDA_PERF_SCOPE("@phases/TopLevelStatements/LoadStandardLibrary");
        if (!ctx->parser->GetImportPathManager()->LoadStandardLibrary()) {
            return false;
        }
    }
    {
        ES2PANDA_PERF_SCOPE("@phases/TopLevelStatements/ParseSources");
        ctx->parser->ParseSources();
        ctx->parser->GetImportPathManager()->ReleaseDeclarationIndexes();
    }
    ES2PANDA_PERF_SCOPE("@phases/TopLevelStatements/PrepareDeclarations");
    auto lower = [ctx](parser::Program *program) {
        if (program->IsASTLowered()) {
            return;
        }
        RemoveStaticDirective(program->Ast()->AsModule());
        ImportExportDecls(ctx).HandleGlobalStmts(program);
        GlobalClassHandler(ctx, program).SetupGlobalClass();
    };
    ctx->parserProgram->GetExternalDecls()->Visit(lower);
    lower(ctx->parserProgram);
    return true;
}

}  // namespace ark::es2panda::compiler
