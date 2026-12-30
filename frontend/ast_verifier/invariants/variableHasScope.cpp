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
#include "ast_verifier/invariants/variableHasScope.h"
#include "ir/astNode.h"
#include "ir/base/scriptFunction.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/typeNode.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler::ast_verifier {

CheckResult VariableHasScope::operator()(const ir::AstNode *ast)
{
    if (!ast->IsIdentifier()) {
        // Check invariant of Identifier only
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    // we will check invariant for only local variables of identifiers
    if (const auto var = TryGetLocalScopeVariable(ast->AsIdentifier()); var != nullptr) {
        const auto scope = var->GetScope();
        if (scope == nullptr) {
            AddCheckMessage("The local variable has no scope.", *ast);
            return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }

        auto result = std::make_tuple(CheckDecision::CORRECT, CheckAction::CONTINUE);
        if (!ScopeEncloseVariable(var)) {
            result = {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }

        return result;
    }

    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

bool VariableHasScope::ScopeEncloseVariable(const varbinder::LocalVariable *var)
{
    ES2PANDA_ASSERT(var);

    const auto scope = var->GetScope();
    if (scope == nullptr || var->Declaration() == nullptr) {
        return true;
    }

    const auto node = var->Declaration()->Node();
    if (node == nullptr) {
        return true;
    }

    bool isOk = true;
    auto binding = scope->Bindings().find(var->Name());
    if (binding == scope->Bindings().end()) {
        AddCheckMessage("The scope has no binding for the local variable.", *node);
        isOk = false;
    }

    const auto scopeNode = scope->Node();
    const auto varNode = node;

    if (!IsContainedIn(varNode, scopeNode) || scopeNode == nullptr) {
        AddCheckMessage("The node that declares the scope does not contain the variable.", *node);
        isOk = false;
    }

    if (binding != scope->Bindings().end() && binding->second->Declaration() != var->Declaration()) {
        AddCheckMessage("The scope binds this name to a different declaration.", *node);
        isOk = false;
    }

    return isOk;
}

}  // namespace ark::es2panda::compiler::ast_verifier
