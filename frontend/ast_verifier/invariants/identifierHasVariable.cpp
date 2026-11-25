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
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsEnumDeclaration.h"

namespace ark::es2panda::compiler::ast_verifier {

class IdentifierHasVariable::ExceptionsMatcher final {
public:
    ExceptionsMatcher(const IdentifierHasVariable *inv, const ir::Identifier *ast) : inv_(inv), ast_(ast) {}
    bool Match()
    {
        auto res = IsLengthProp() || IsEmptyName() || IsInObjectExpr() || IsInPackageDecl() || IsBuiltinType() ||
                   IsUnionMemberAccess();
        return res;
    }

private:
    bool IsLengthProp()
    {
        return ast_->Parent() != nullptr && ast_->Parent()->IsMemberExpression() && ast_->Name().Is("length");
    }

    bool IsEmptyName()
    {
        // NOTE(kkonkuznetsov): some identifiers have empty names
        return ast_->Name().Empty();
    }

    bool IsInObjectExpr()
    {
        // NOTE(kkonkuznetsov): object expressions
        const auto *parent = ast_->Parent();
        while (parent != nullptr) {
            if (parent->IsObjectExpression()) {
                return true;
            }

            parent = parent->Parent();
        }
        return false;
    }

    bool IsInPackageDecl()
    {
        // NOTE(kkonkuznetsov): skip package declarations
        const auto *parent = ast_->Parent();
        while (parent != nullptr) {
            if (parent->IsPackageDeclaration()) {
                return true;
            }
            parent = parent->Parent();
        }
        return false;
    }

    bool IsBuiltinType()
    {
        auto name = ast_->Name();
        // NOTE(mmartin): find a better solution to handle utility type resolution
        return name.Is(Signatures::PARTIAL_TYPE_NAME) || name.Is(Signatures::REQUIRED_TYPE_NAME) ||
               name.Is(Signatures::READONLY_TYPE_NAME) || name.Is(Signatures::FIXED_ARRAY_TYPE_NAME) ||
               name.Is(Signatures::VALUE_ARRAY_TYPE_NAME) || name.Is(compiler::Signatures::ANY_TYPE_NAME) ||
               name.Is(Signatures::ANY) || name.Is(compiler::Signatures::AWAITED_TYPE_NAME) ||
               name.Is(compiler::Signatures::RETURN_TYPE_TYPE_NAME);
    }

    bool IsUnionMemberAccess()
    {
        return ast_->Parent() != nullptr && ast_->Parent()->IsMemberExpression() &&
               ast_->Parent()->AsMemberExpression()->Object()->TsType()->IsUnionType() &&
               !inv_->UnionLoweringOccurred();
    }

private:
    const IdentifierHasVariable *inv_ {};
    const ir::Identifier *ast_ {};
};

CheckResult IdentifierHasVariable::operator()(const ir::AstNode *ast)
{
    if (ast->IsScriptFunction() && ast->AsScriptFunction()->IsExternal()) {
        // Identifiers in external functions' definitions are not resolved, so skip it
        ES2PANDA_ASSERT(!ast->AsScriptFunction()->IsExternalOverload());
        return {CheckDecision::CORRECT, CheckAction::SKIP_SUBTREE};
    }
    if (!ast->IsIdentifier()) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    if (ast->AsIdentifier()->IsLabel()) {
        // Labels denote control destinations, never storage or value bindings.
        if (ast->AsIdentifier()->Variable() == nullptr) {
            return {CheckDecision::CORRECT, CheckAction::CONTINUE};
        }
        AddCheckMessage("LABEL_HAS_VARIABLE", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }
    if (ast->AsIdentifier()->Variable() != nullptr) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    const auto *id = ast->AsIdentifier();
    if (ExceptionsMatcher {this, id}.Match()) {
        return {CheckDecision::CORRECT, CheckAction::CONTINUE};
    }

    AddCheckMessage("NULL_VARIABLE", *id);
    return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
}

}  // namespace ark::es2panda::compiler::ast_verifier
