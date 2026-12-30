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

#include "ast_verifier/helpers.h"
#include "ast_verifier/invariants/modifierAccessValid.h"
#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "ir/astNode.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "varbinder/variable.h"
#include "varbinder/variableFlags.h"

#include <variant>

namespace ark::es2panda::compiler::ast_verifier {

static const checker::Type *GetClassDefinitionType(const ir::AstNode *ast)
{
    const ir::AstNode *tmpNode = ast;
    while (tmpNode->Parent() != nullptr && !tmpNode->IsClassDefinition()) {
        tmpNode = tmpNode->Parent();
    }
    if (!tmpNode->IsClassDefinition()) {
        return nullptr;
    }
    return tmpNode->AsClassDefinition()->TsType();
}

static const checker::Type *GetTSInterfaceDeclarationType(const ir::AstNode *ast)
{
    const ir::AstNode *tmpNode = ast;
    while (tmpNode->Parent() != nullptr && !tmpNode->IsTSInterfaceDeclaration()) {
        tmpNode = tmpNode->Parent();
    }
    if (!tmpNode->IsTSInterfaceDeclaration()) {
        return nullptr;
    }
    return tmpNode->AsTSInterfaceDeclaration()->TsType();
}

static bool ValidateMethodAccessForClass(const ir::AstNode *ast, const ir::AstNode *ownerSignDeclNode,
                                         checker::Signature const *signature)
{
    // Check if the method is used where it is declared
    if (IsContainedIn<const ir::AstNode>(ast, ownerSignDeclNode)) {
        return true;
    }
    if (signature->HasSignatureFlag(checker::SignatureFlags::PRIVATE)) {
        return false;
    }
    if (signature->HasSignatureFlag(checker::SignatureFlags::PROTECTED)) {
        // Check if the method is inherited and is used in class in which it is inherited
        auto *classDefinitionType = GetClassDefinitionType(ast);
        if (classDefinitionType == nullptr || !classDefinitionType->IsObjectType()) {
            return false;
        }
        auto *classObjectType = classDefinitionType->AsObjectType();
        return classObjectType->IsDescendantOf(signature->Owner());
    }
    return true;
}

static bool ValidateMethodAccessForTSInterface(const ir::AstNode *ast, const ir::AstNode *ownerSignDeclNode,
                                               checker::Signature const *signature)
{
    // Check if the method is used where it is declared
    if (IsContainedIn<const ir::AstNode>(ast, ownerSignDeclNode)) {
        return true;
    }
    if (signature->HasSignatureFlag(checker::SignatureFlags::PRIVATE)) {
        return false;
    }
    if (signature->HasSignatureFlag(checker::SignatureFlags::PROTECTED)) {
        // Check if the method is inherited and is used in class in which it is inherited
        auto *tsInterfaceDeclarationType = GetTSInterfaceDeclarationType(ast);
        if (tsInterfaceDeclarationType == nullptr || !tsInterfaceDeclarationType->IsObjectType()) {
            return false;
        }
        auto *tsInterfaceObjectType = tsInterfaceDeclarationType->AsObjectType();
        return tsInterfaceObjectType->IsDescendantOf(signature->Owner());
    }
    return true;
}

static bool ValidatePropertyAccessForClass(checker::Checker *checker, const ir::AstNode *ast,
                                           const ir::AstNode *propVarDeclNode, const ir::AstNode *propVarDeclNodeParent,
                                           const varbinder::LocalVariable *propVar)
{
    // Check if the variable is used where it is declared
    if (IsContainedIn<const ir::AstNode>(ast, propVarDeclNodeParent)) {
        return true;
    }
    if (propVarDeclNode->HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
        return false;
    }
    if (propVarDeclNode->HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
        auto *classDefinitionType = GetClassDefinitionType(ast);
        if (classDefinitionType != nullptr && classDefinitionType->IsObjectType()) {
            auto *classObjectType = classDefinitionType->AsObjectType();
            return classObjectType->IsPropertyOfAscendant(checker, propVar);
        }
        auto *interfaceDefType = GetTSInterfaceDeclarationType(ast);
        if (interfaceDefType != nullptr && interfaceDefType->IsObjectType()) {
            auto *interfaceObjectType = interfaceDefType->AsObjectType();
            return interfaceObjectType->IsPropertyOfAscendant(checker, propVar);
        }
        return false;
    }
    return true;
}

static bool ValidateSignatureAccess(ir::AstNode const *use, checker::Signature const *signature)
{
    auto *owner = signature->Owner();
    auto *declaration = owner == nullptr ? nullptr : owner->GetDeclNode();
    if (declaration == nullptr) {
        return false;
    }
    if (declaration->IsClassDefinition()) {
        return ValidateMethodAccessForClass(use, declaration, signature);
    }
    return declaration->IsTSInterfaceDeclaration() && ValidateMethodAccessForTSInterface(use, declaration, signature);
}

static bool ValidateAccessorAccess(ir::MemberExpression const *use, checker::AccessorResolution const *accessors)
{
    if (accessors == nullptr || (accessors->Getter() == nullptr && accessors->Setter() == nullptr)) {
        return false;
    }
    return (accessors->Getter() == nullptr || ValidateSignatureAccess(use, accessors->Getter())) &&
           (accessors->Setter() == nullptr || ValidateSignatureAccess(use, accessors->Setter()));
}

static bool ValidateBoundVariableAccess(checker::Checker *checker, varbinder::LocalVariable const *propVar,
                                        ir::MemberExpression const *ast, checker::ObjectType const *receiver)
{
    auto const *declaration = propVar->Declaration();
    auto const *node = declaration == nullptr ? nullptr : declaration->Node();
    if (node == nullptr || receiver == nullptr || receiver->GetDeclNode() == nullptr) {
        return false;
    }
    auto const *receiverDeclaration = receiver->GetDeclNode();
    if (receiverDeclaration->Parent() != nullptr && receiverDeclaration->Parent()->IsImportNamespaceSpecifier()) {
        return true;
    }
    // Accessor variables can be bound to the function or identifier inside a
    // method declaration. Find the class member that owns the access modifiers.
    auto const *owner = node->Parent();
    while (owner != nullptr && !owner->IsClassDefinition() && !owner->IsTSInterfaceDeclaration()) {
        node = owner;
        owner = owner->Parent();
    }
    if (owner == nullptr) {
        return false;
    }
    // Visibility belongs to the declaration's lexical owner. An interface member
    // can be accessed through a class receiver; their AST kinds need not match.
    return ValidatePropertyAccessForClass(checker, ast, node, owner, propVar);
}

static bool ValidateMemberAccess(checker::Checker *checker, ir::MemberExpression const *use)
{
    if (use->ReceiverType() == nullptr || !use->ReceiverType()->IsUnionType()) {
        if (auto *accessors = use->Accessors(); accessors != nullptr) {
            return ValidateAccessorAccess(use, accessors);
        }
        auto *field = use->PropVar();
        return field == nullptr || !field->HasFlag(varbinder::VariableFlags::PROPERTY) ||
               ValidateBoundVariableAccess(checker, field, use, use->ObjType());
    }
    for (auto const &[type, binding] : use->GetComponentTypeMemberAccessors()) {
        if (auto *accessors = std::get_if<checker::AccessorResolution const *>(&binding); accessors != nullptr) {
            if (!ValidateAccessorAccess(use, *accessors)) {
                return false;
            }
        } else if (auto *field = std::get_if<varbinder::LocalVariable *>(&binding); field != nullptr && *field != nullptr) {
            auto *receiver = type == nullptr ? nullptr : checker->GetMemberLookupType(type);
            if (receiver == nullptr || !receiver->IsObjectType() ||
                !ValidateBoundVariableAccess(checker, *field, use, receiver->AsObjectType())) {
                return false;
            }
        }
    }
    return true;
}

static bool ValidateCallAccess(ir::CallExpression const *ast, ir::MemberExpression const *memberExpression)
{
    // An arrow invocation calls the result of reading the member. The member
    // expression check validates the getter or field that produced it.
    if (ast->ArrowView() != nullptr) {
        return true;
    }
    auto *receiver = memberExpression->ReceiverType();
    if (receiver != nullptr && receiver->IsUnionType()) {
        for (auto const &[type, binding] : memberExpression->GetComponentTypeMemberAccessors()) {
            if (auto *match = std::get_if<checker::SignatureMatch const *>(&binding); match != nullptr &&
                (*match == nullptr || !ValidateSignatureAccess(ast, (*match)->applied))) {
                return false;
            }
        }
        return true;
    }
    auto *property = memberExpression->PropVar();
    if (property == nullptr || !property->HasFlag(varbinder::VariableFlags::METHOD) ||
        (receiver != nullptr && receiver->IsEnumType())) {
        return true;
    }
    auto *memberObjType = memberExpression->ObjType();
    if (memberObjType == nullptr) {
        return false;
    }
    if (memberObjType->HasObjectFlag(checker::ObjectFlags::RESOLVED_SUPER) && memberObjType->SuperType() != nullptr &&
        memberObjType->SuperType()->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_TYPE |
                                                                  checker::ObjectFlags::GLOBAL)) {
        return true;
    }
    const auto *memberObjTypeDeclNode = memberObjType->GetDeclNode();
    if (memberObjTypeDeclNode == nullptr) {
        return false;
    }
    if (memberObjTypeDeclNode->Parent() != nullptr && memberObjTypeDeclNode->Parent()->IsImportNamespaceSpecifier()) {
        return true;
    }
    auto *signature = ast->Signature();
    if (signature == nullptr) {
        return false;
    }
    auto *ownerSign = signature->Owner();
    if (ownerSign == nullptr) {
        return false;
    }
    auto *ownerSignDeclNode = ownerSign->GetDeclNode();
    if (ownerSignDeclNode == nullptr) {
        return false;
    }
    if (!ownerSignDeclNode->IsClassDefinition() && !ownerSignDeclNode->IsTSInterfaceDeclaration()) {
        return false;
    }
    bool ret = false;
    if (memberObjTypeDeclNode->IsClassDefinition()) {
        ret = ValidateMethodAccessForClass(ast, ownerSignDeclNode, signature);
    } else if (memberObjTypeDeclNode->IsTSInterfaceDeclaration()) {
        ret = ValidateMethodAccessForTSInterface(ast, ownerSignDeclNode, signature);
    }
    return ret;
}

[[nodiscard]] CheckResult ModifierAccessValid::operator()(checker::Checker *checker, ir::AstNode const *ast)
{
    if (ast->IsMemberExpression() && !ValidateMemberAccess(checker, ast->AsMemberExpression())) {
        AddCheckMessage("The property is inaccessible at this reference.", *ast);
        return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
    }
    if (ast->IsCallExpression()) {
        auto *call = ast->AsCallExpression();
        auto *callee = call->Callee();
        if (callee != nullptr && callee->IsMemberExpression() && !ValidateCallAccess(call, callee->AsMemberExpression())) {
            AddCheckMessage("The method is inaccessible at this call.", *callee);
            return {CheckDecision::INCORRECT, CheckAction::CONTINUE};
        }
    }
    return {CheckDecision::CORRECT, CheckAction::CONTINUE};
}

}  // namespace ark::es2panda::compiler::ast_verifier
