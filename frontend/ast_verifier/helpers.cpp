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

#include "ast_verifier/helpers.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/type.h"
#include "checker/types/typeFlag.h"
#include "ir/astNode.h"
#include "ir/expressions/chainExpression.h"
#include "ir/typed.h"

namespace ark::es2panda::compiler::ast_verifier {

bool IsImportLike(const ir::AstNode *ast)
{
    return (ast->IsResolvedImportDeclaration() || ast->IsReExportDeclaration() || ast->IsImportSpecifier() ||
            ast->IsImportDefaultSpecifier() || ast->IsImportNamespaceSpecifier());
}

bool IsExportLike(const ir::AstNode *ast)
{
    return (ast->IsExportSpecifier() || ast->IsExportNamedDeclaration() || ast->IsReExportDeclaration());
}

bool IsSkippedOptionalChain(const ir::AstNode *ast)
{
    if (!ast->IsChainExpression()) {
        return false;
    }
    auto *chain = ast->AsChainExpression();
    // A nullish-only receiver leaves the skipped selector unbound. The
    // checker still visits its arguments for source diagnostics.
    return chain->TsType() != nullptr && chain->TsType()->IsNeverType() && chain->GetExpression()->TsType() == nullptr;
}

bool IsBooleanType(const ir::AstNode *ast)
{
    if (ast == nullptr) {
        return false;
    }

    if (!ast->IsTyped()) {
        return false;
    }

    auto typedAst = static_cast<const ir::TypedAstNode *>(ast);
    if (typedAst->TsType() == nullptr) {
        return false;
    }

    auto type = typedAst->TsType();
    if (type->HasTypeFlag(checker::TypeFlag::OBJECT)) {
        return type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_BOOLEAN);
    }

    return type->IsBooleanType();
}

bool IsValidTypeForBinaryOp(const ir::AstNode *ast, bool isBitwise)
{
    if (ast == nullptr) {
        return false;
    }

    if (!ast->IsTyped()) {
        return false;
    }

    auto typedAst = static_cast<const ir::TypedAstNode *>(ast);
    if (typedAst->TsType() == nullptr) {
        return false;
    }

    auto type = typedAst->TsType();
    if (IsBooleanType(ast)) {
        return isBitwise;
    }

    if (type->HasTypeFlag(checker::TypeFlag::OBJECT) &&
        type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_BIGINT)) {
        return true;
    }

    if (type->HasTypeFlag(checker::TypeFlag::OBJECT)) {
        return type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_TYPE) &&
               !type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_BOOLEAN);
    }

    return type->HasTypeFlag(checker::TypeFlag::CONVERTIBLE_TO_NUMERIC);
}

bool IsStringType(const ir::AstNode *ast)
{
    if (ast == nullptr) {
        return false;
    }

    if (!ast->IsTyped()) {
        return false;
    }

    auto typedAst = static_cast<const ir::TypedAstNode *>(ast);
    if (typedAst->TsType() == nullptr) {
        return false;
    }

    auto type = typedAst->TsType();
    return type->IsStringType();
}

}  // namespace ark::es2panda::compiler::ast_verifier
