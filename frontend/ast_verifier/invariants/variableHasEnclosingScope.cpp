/*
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

#include "ast_verifier/helpers.h"
#include "ast_verifier/invariants/variableHasEnclosingScope.h"
#include "ir/astNode.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"
#include "variableHasScope.h"

namespace ark::es2panda::compiler::ast_verifier {

static bool CheckCatchClause(const ir::AstNode *ast, const ir::AstNode *node)
{
    if (node == nullptr) {
        return false;
    }

    // Check that ast node is contained within node parent for Catch Clause:
    // Catch Clause {
    //      Catch Body {
    //          AST that we need to check
    //      }
    //      Param (Scope Node) {
    //      }
    // }
    if (node->Parent() != nullptr && node->Parent()->IsCatchClause()) {
        return IsContainedIn(ast, node->Parent());
    }

    return false;
}

[[nodiscard]] CheckResult VariableHasEnclosingScope::operator()(const ir::AstNode *ast)
{
    if (!ast->IsIdentifier()) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }
    const auto *var = TryGetLocalScopeVariable(ast->AsIdentifier());
    if (var == nullptr) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }
    const auto scope = var->GetScope();
    if (scope == nullptr) {
        // already checked
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }
    const auto encloseScope = scope->EnclosingVariableScope();
    if (encloseScope == nullptr) {
        AddCheckMessage("The local scope has no enclosing variable scope.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }
    const auto node = scope->Node();
    auto result = std::make_tuple(CheckDecision::CORRECT, CheckAction::CONTINUE);
    if (!IsContainedIn(ast, node)) {
        if (CheckCatchClause(ast, node)) {
            return {CheckDecision::CORRECT, CheckAction::CONTINUE};
        }

        result = {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        AddCheckMessage("The identifier is outside the node that declares its scope.", *ast);
    }

    if (!IsContainedIn<varbinder::Scope>(scope, encloseScope)) {
        result = {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        AddCheckMessage("The enclosing variable scope is missing from the scope chain.", *ast);
    }

    return result;
}

}  // namespace ark::es2panda::compiler::ast_verifier
