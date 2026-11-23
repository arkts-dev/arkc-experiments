/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/typeRelation.h"
#include "compiler/core/codeGen.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/ts/tsNonNullExpression.h"
#include "lreference.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::compiler {

static checker::Type const *GetMemberReceiverType(CodeGen *codegen, ir::MemberExpression const *member)
{
    if (auto *receiver = member->ReceiverType(); receiver != nullptr) {
        return receiver;
    }
    // LEGACY manually bound lowering/plugin nodes can omit this metadata.
    return codegen->Checker()->GetApparentType(member->Object()->TsType());
}

LReference::LReferenceBase LReference::CreateBase(CodeGen *cg, const ir::AstNode *node, bool isDeclaration)
{
    switch (node->Type()) {
        // NOTE: This case is never reached in case of
        case ir::AstNodeType::IDENTIFIER: {
            const util::StringView &name = node->AsIdentifier()->Name();
            auto res = cg->Scope()->Find(name, varbinder::ResolveBindingOptions::ALL);
            if (res.variable == nullptr) {
                res.variable = node->AsIdentifier()->Variable();
            }

            return {cg, node, ReferenceKind::VAR_OR_GLOBAL, res, isDeclaration};
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            return {cg, node, ReferenceKind::MEMBER, {}, false};
        }
        case ir::AstNodeType::VARIABLE_DECLARATION: {
            ES2PANDA_ASSERT(node->AsVariableDeclaration()->Declarators().size() == 1);
            return CreateBase(cg, node->AsVariableDeclaration()->Declarators()[0]->Id(), true);
        }
        case ir::AstNodeType::VARIABLE_DECLARATOR: {
            return CreateBase(cg, node->AsVariableDeclarator()->Id(), true);
        }
        case ir::AstNodeType::ARRAY_PATTERN:
        case ir::AstNodeType::OBJECT_PATTERN: {
            return {cg, node, ReferenceKind::DESTRUCTURING, {}, isDeclaration};
        }
        case ir::AstNodeType::ASSIGNMENT_PATTERN: {
            return CreateBase(cg, node->AsAssignmentPattern()->Left(), true);
        }
        case ir::AstNodeType::REST_ELEMENT: {
            return CreateBase(cg, node->AsRestElement()->Argument(), true);
        }
        case ir::AstNodeType::TS_NON_NULL_EXPRESSION: {
            return CreateBase(cg, node->AsTSNonNullExpression()->Expr(), isDeclaration);
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            ES2PANDA_ASSERT(node->AsNewClassInstanceExpression()->GetArguments().size() == 1);
            return CreateBase(cg, node->AsNewClassInstanceExpression()->GetArguments()[0], isDeclaration);
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

LReference::LReference(CodeGen *cg, const ir::AstNode *node, ReferenceKind refKind, varbinder::ConstScopeFindResult res,
                       bool isDeclaration)
    : node_(node), refKind_(refKind), res_(res), isDeclaration_(isDeclaration), etsg_(cg)
{
    if (Kind() != ReferenceKind::MEMBER) {
        SetKind(ResolveReferenceKind(res.variable));
        return;
    }

    const auto *memberExpr = Node()->AsMemberExpression();
    if (!memberExpr->IsComputed() && memberExpr->PropVar() != nullptr &&
        etsg_->Checker()->IsVariableStatic(memberExpr->PropVar())) {
        return;
    }

    auto const *receiver = GetMemberReceiverType(etsg_, memberExpr);
    TargetTypeContext ttctx(etsg_, receiver);
    etsg_->Compile(memberExpr->Object());
    etsg_->ApplyConversion(memberExpr->Object(), receiver);
    etsg_->SetAccumulatorType(receiver);
    baseReg_ = etsg_->AllocReg();
    etsg_->StoreAccumulator(node, baseReg_);

    if (memberExpr->IsComputed()) {
        TargetTypeContext pttctx(etsg_, memberExpr->Property()->TsType());
        etsg_->Compile(memberExpr->Property());
        etsg_->ApplyConversion(memberExpr->Property());
        ES2PANDA_ASSERT(memberExpr->Object()->TsType()->IsAnyType() ||
                        etsg_->GetAccumulatorType()->HasTypeFlag(checker::TypeFlag::INTEGRAL));
        propReg_ = etsg_->AllocReg();
        etsg_->StoreAccumulator(node, propReg_);
    }
}

LReference LReference::Create(CodeGen *const cg, const ir::AstNode *const node, const bool isDeclaration)
{
    if (node->Type() == ir::AstNodeType::IDENTIFIER) {
        auto *var = node->Variable();
        ES2PANDA_ASSERT(var != nullptr);
        varbinder::ConstScopeFindResult res;
        res.name = var->Name();
        res.variable = var;
        res.scope = var->GetScope();
        auto refKind = ReferenceKind::VAR_OR_GLOBAL;
        if (var->HasFlag(varbinder::VariableFlags::PROPERTY)) {
            refKind = ReferenceKind::FIELD;
        }
        return {cg, node, refKind, res, isDeclaration};
    }
    return std::make_from_tuple<LReference>(CreateBase(cg, node, isDeclaration));
}

ReferenceKind LReference::ResolveReferenceKind(const varbinder::Variable *variable)
{
    if (variable->HasFlag(varbinder::VariableFlags::SYNTHETIC)) {
        return ReferenceKind::METHOD;
    }
    if (variable->HasFlag(varbinder::VariableFlags::LOCAL)) {
        return ReferenceKind::LOCAL;
    }

    auto *declNode = variable->Declaration()->Node();

    switch (declNode->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY: {
            auto *classField = declNode->AsClassProperty();
            return classField->HasAnyModifier(ir::ModifierFlags::STATIC) ? ReferenceKind::STATIC_FIELD : ReferenceKind::FIELD;
        }
        case ir::AstNodeType::CLASS_DEFINITION: {
            auto *classDef = declNode->AsClassDefinition();
            return classDef->HasAnyModifier(ir::ModifierFlags::STATIC) ? ReferenceKind::STATIC_CLASS : ReferenceKind::CLASS;
        }
        case ir::AstNodeType::METHOD_DEFINITION: {
            return ReferenceKind::METHOD;
        }
        case ir::AstNodeType::TS_INTERFACE_DECLARATION: {
            return ReferenceKind::CLASS;
        }
        default: {
            break;
        }
    }

    return ReferenceKind::LOCAL;
}

void LReference::GetValue() const
{
    switch (Kind()) {
        case ReferenceKind::MEMBER: {
            etsg_->Compile(Node()->AsMemberExpression());
            break;
        }
        default: {
            ES2PANDA_ASSERT(Node()->IsIdentifier());
            auto const *const ident = Node()->AsIdentifier();
            auto const *const variable = Variable();
            etsg_->LoadVar(ident, variable);
            //  Process possible smart type of identifier.
            if (auto const *const smartType = ident->TsType();
                !etsg_->Checker()->Relation()->IsIdenticalTo(smartType, variable->TsType())) {
                etsg_->SetAccumulatorType(smartType);
            }
            break;
        }
    }
}

void LReference::SetValueComputed(const ir::MemberExpression *memberExpr) const
{
    auto const *objectType = GetMemberReceiverType(etsg_, memberExpr);

    if (objectType->IsArrayType() || objectType->IsResizableArrayType()) {
        auto vRegtype = etsg_->GetVRegType(baseReg_);
        ES2PANDA_ASSERT(vRegtype != nullptr);
        auto *elementType = vRegtype->IsArrayType() ? vRegtype->AsArrayType()->ElementType()
                                                    : vRegtype->AsResizableArrayType()->ElementType();
        etsg_->StoreArrayElement(Node(), baseReg_, propReg_, elementType);
        return;
    }

    ES2PANDA_ASSERT(objectType->IsNeverType());  // nothing to do, we're in dead code anyway
}

void LReference::SetValueGetterSetter(const ir::MemberExpression *memberExpr) const
{
    ES2PANDA_ASSERT(memberExpr->PropVar() != nullptr);
    ES2PANDA_ASSERT(memberExpr->Accessors() != nullptr);
    auto const *source = memberExpr->Accessors()->Setter();
    ES2PANDA_ASSERT(source != nullptr);
    auto const *sig = source->Function()->Signature();
    ES2PANDA_ASSERT(sig != nullptr);
    ES2PANDA_ASSERT(sig->Function() != nullptr);

    auto argReg = etsg_->AllocReg();
    etsg_->StoreAccumulator(Node(), argReg);
    if (sig->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        etsg_->CallExact(Node(), sig->InternalName(), argReg);
    } else if (memberExpr->Object()->IsSuperExpression()) {
        etsg_->CallExact(Node(), sig->InternalName(), baseReg_, argReg);
    } else {
        etsg_->CallVirtual(Node(), sig, baseReg_, argReg);
    }
}

void LReference::SetValue() const
{
    if (Kind() != ReferenceKind::MEMBER) {
        auto ident = Node()->AsIdentifier();
        // Top-level accessor
        if (checker::Checker::IsVariableGetterSetter(ident->Variable())) {
            ES2PANDA_ASSERT(ident->Accessors() != nullptr);
            auto const *source = ident->Accessors()->Setter();
            ES2PANDA_ASSERT(source != nullptr);
            auto const *sig = source->Function()->Signature();
            ES2PANDA_ASSERT(sig != nullptr);
            ES2PANDA_ASSERT(sig->Function() != nullptr);
            auto argReg = etsg_->AllocReg();
            etsg_->StoreAccumulator(Node(), argReg);
            etsg_->CallExact(Node(), sig->InternalName(), argReg);
        } else {
            etsg_->StoreVar(Node()->AsIdentifier(), Result());
        }
        return;
    }

    const auto *const memberExpr = Node()->AsMemberExpression();
    const auto *const memberExprTsType = memberExpr->TsType();
    etsg_->ApplyConversion(Node(), memberExprTsType);

    if (memberExpr->IsComputed()) {
        SetValueComputed(memberExpr);
        return;
    }

    ES2PANDA_ASSERT(memberExpr->PropVar() != nullptr);
    if (checker::Checker::IsVariableGetterSetter(memberExpr->PropVar())) {
        SetValueGetterSetter(memberExpr);
        return;
    }

    const util::StringView fullName = etsg_->FormClassPropReference(memberExpr->Property()->Variable());

    if (memberExpr->PropVar()->HasFlag(varbinder::VariableFlags::STATIC)) {
        etsg_->StoreStaticProperty(Node(), memberExprTsType, fullName);
        return;
    }

    const auto *type = memberExpr->PropVar()->TsType();

    etsg_->StoreProperty(Node(), type, baseReg_, fullName);
}

}  // namespace ark::es2panda::compiler
