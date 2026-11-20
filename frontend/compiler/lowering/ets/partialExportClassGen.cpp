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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "partialExportClassGen.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

static void GeneratePartialDeclForExported(const public_lib::Context *const ctx, ir::AstNode *const node)
{
    // NOTE (mmartin): handle interfaces
    if (node->IsClassDeclaration() && !node->AsClassDeclaration()->Definition()->IsModule()) {
        auto type = node->AsClassDeclaration()->Definition()->TsType()->AsObjectType();
        if (type->IsPartial()) {
            return;
        }
        ctx->GetChecker()->CreatePartialType(type);
    }
    if (node->IsTSInterfaceDeclaration()) {
        auto type = node->AsTSInterfaceDeclaration()->TsType()->AsObjectType();
        if (type->IsPartial()) {
            return;
        }
        ctx->GetChecker()->CreatePartialType(type);
    }
}

static void CreatePartialDecls(public_lib::Context *ctx, parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx, program](ir::AstNode *const ast) {
            if ((ast->IsClassDeclaration() || ast->IsTSInterfaceDeclaration()) &&
                (ir::IsExported(ast) || ir::IsDefaultExported(ast))) {
                auto *const savedProg = ctx->GetChecker()->Binder()->Program();
                ctx->GetChecker()->Binder()->SetProgram(program);
                GeneratePartialDeclForExported(ctx, ast);
                ctx->GetChecker()->Binder()->SetProgram(savedProg);
            }

            return ast;
        });
}

bool PartialExportClassGen::PerformForProgram(parser::Program *program)
{
    CreatePartialDecls(Context(), program);
    return true;
}

}  // namespace ark::es2panda::compiler
