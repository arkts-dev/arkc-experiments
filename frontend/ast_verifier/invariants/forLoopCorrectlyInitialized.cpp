/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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
#include "forLoopCorrectlyInitialized.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"

namespace ark::es2panda::compiler::ast_verifier {

[[nodiscard]] CheckResult ForLoopCorrectlyInitialized::operator()(const ir::AstNode *ast)
{
    if (ast->IsForInStatement()) {
        return HandleForInStatement(ast);
    }

    if (ast->IsForOfStatement()) {
        return HandleForOfStatement(ast);
    }

    if (ast->IsForUpdateStatement()) {
        return HandleForUpdateStatement(ast);
    }
    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

[[nodiscard]] CheckResult ForLoopCorrectlyInitialized::HandleForInStatement(const ir::AstNode *ast)
{
    auto const *left = ast->AsForInStatement()->Left();
    if (left == nullptr) {
        AddCheckMessage("The 'for...in' loop has no target.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    if (!left->IsIdentifier() && !left->IsVariableDeclaration()) {
        AddCheckMessage("The 'for...in' target must be an identifier or a variable declaration.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

[[nodiscard]] CheckResult ForLoopCorrectlyInitialized::HandleForOfStatement(const ir::AstNode *ast)
{
    auto const *left = ast->AsForOfStatement()->Left();
    if (left == nullptr) {
        AddCheckMessage("The 'for...of' loop has no target.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    if (!left->IsIdentifier() && !left->IsVariableDeclaration()) {
        AddCheckMessage("The 'for...of' target must be an identifier or a variable declaration.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

[[nodiscard]] CheckResult ForLoopCorrectlyInitialized::HandleForUpdateStatement(const ir::AstNode *ast)
{
    auto const *test = ast->AsForUpdateStatement()->Test();
    if (test == nullptr) {
        auto const *body = ast->AsForUpdateStatement()->Body();
        if (body == nullptr) {
            AddCheckMessage("The 'for' loop has neither a condition nor a body.", *ast);
            return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }

        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    if (!test->IsExpression()) {
        AddCheckMessage("The 'for' loop condition must be an expression.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }

    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

}  // namespace ark::es2panda::compiler::ast_verifier
