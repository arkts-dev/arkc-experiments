/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#include "ir/astNode.h"
#include "nodeHasParent.h"

#include "ir/module/importDeclaration.h"
#include "ir/statements/blockStatement.h"

namespace ark::es2panda::compiler::ast_verifier {

CheckResult NodeHasParent::operator()(const ir::AstNode *ast)
{
    const auto isModule = ast->IsModule() || (ast->IsBlockStatement() && ast->AsBlockStatement()->IsProgram());
    const auto hasParent = ast->Parent() != nullptr;
    if (!isModule && !hasParent) {
        AddCheckMessage("The node has no parent.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    if (ast->IsModuleName() &&
        (!ast->Parent()->IsImportDeclaration() || ast->Parent()->AsImportDeclaration()->Source() != ast)) {
        AddCheckMessage("A module name must be the source of an import or re-export.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

}  // namespace ark::es2panda::compiler::ast_verifier
