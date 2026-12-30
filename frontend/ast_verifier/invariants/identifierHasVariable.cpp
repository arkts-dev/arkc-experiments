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

#include "ast_verifier/invariants/identifierHasVariable.h"
#include "ast_verifier/helpers.h"
#include "checker/types/type.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"

namespace ark::es2panda::compiler::ast_verifier {

static bool HasImplicitBinding(const ir::Identifier *id)
{
    auto const *parent = id->Parent();
    if (parent == nullptr) {
        return false;
    }
    if (parent->IsTypeReference() && parent->AsTypeReference()->BaseName() == id) {
        auto name = id->Name();
        return name.Is(Signatures::FIXED_ARRAY_TYPE_NAME) || name.Is(Signatures::VALUE_ARRAY_TYPE_NAME) ||
               name.Is(Signatures::ANY_TYPE_NAME) || name.Is(Signatures::ANY) ||
               name.Is(Signatures::AWAITED_TYPE_NAME) || name.Is(Signatures::RETURN_TYPE_TYPE_NAME);
    }
    if (!parent->IsMemberExpression() || id->Role() != ir::IdentifierRole::SELECTOR) {
        return false;
    }
    auto const *member = parent->AsMemberExpression();
    auto const *receiver = member->ReceiverType();
    if (receiver != nullptr && receiver->IsArrayType() && id->Name().Is("length")) {
        return true;
    }
    if (!member->GetComponentTypeMemberAccessors().empty()) {
        return true;
    }
    auto const *use = member->Parent();
    return use != nullptr && use->IsCallExpression() && use->AsCallExpression()->Callee() == member &&
           ir::GetExtensionReceiver(use->AsCallExpression()) != nullptr;
}

CheckResult IdentifierHasVariable::operator()(const ir::AstNode *ast)
{
    if (ast->IsScriptFunction() && ast->AsScriptFunction()->IsExternal()) {
        // Identifiers in external functions' definitions are not resolved, so skip it
        return {CheckDecision::CORRECT, CheckAction::SKIP_SUBTREE};
    }
    if (IsSkippedOptionalChain(ast)) {
        return {CheckDecision::CORRECT, CheckAction::SKIP_SUBTREE};
    }
    if (!ast->IsIdentifier()) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    if (ast->AsIdentifier()->Role() == ir::IdentifierRole::LABEL) {
        // Labels denote control destinations, never storage or value bindings.
        if (ast->AsIdentifier()->Variable() == nullptr) {
            return {CheckDecision::CORRECT, CheckAction::CONTINUE};
        }
        AddCheckMessage("A label has a variable binding.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }
    if (ast->AsIdentifier()->Variable() != nullptr) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    const auto *id = ast->AsIdentifier();
    if (HasImplicitBinding(id)) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    AddCheckMessage("The identifier has no variable binding.", *id);
    return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
}

}  // namespace ark::es2panda::compiler::ast_verifier
