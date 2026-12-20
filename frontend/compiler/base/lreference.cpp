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
#include "compiler/base/lreference.h"
#include "compiler/core/codeGen.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

checker::Type const *GetMemberReceiverType(ir::MemberExpression const *member)
{
    if (auto *receiver = member->ReceiverType(); receiver != nullptr) {
        return receiver;
    }
    // LEGACY manually bound lowering/plugin nodes can omit this metadata.
    return member->Object()->TsType();
}

static const ir::AstNode *AssignmentTarget(const ir::AstNode *node)
{
    while (node->IsTSNonNullExpression()) {
        node = node->AsTSNonNullExpression()->Expr();
    }
    ES2PANDA_ASSERT(node->IsIdentifier() || node->IsMemberExpression());
    return node;
}

LReference::LReference(CodeGen *cg, const ir::AstNode *target) : etsg_(cg), node_(AssignmentTarget(target))
{
    if (node_->IsIdentifier()) {
        return;
    }

    const auto *memberExpr = node_->AsMemberExpression();
    if (!memberExpr->IsComputed() && memberExpr->PropVar() != nullptr &&
        checker::Checker::IsVariableStatic(memberExpr->PropVar())) {
        return;
    }

    auto const *receiver = GetMemberReceiverType(memberExpr);
    TargetTypeContext ttctx(etsg_, receiver);
    etsg_->Compile(memberExpr->Object());
    etsg_->ApplyConversion(memberExpr->Object(), receiver);
    etsg_->SetAccumulatorType(receiver);
    baseReg_ = etsg_->AllocReg();
    etsg_->StoreAccumulator(node_, baseReg_);

    if (memberExpr->IsComputed()) {
        TargetTypeContext pttctx(etsg_, memberExpr->Property()->TsType());
        etsg_->Compile(memberExpr->Property());
        etsg_->ApplyConversion(memberExpr->Property());
        ES2PANDA_ASSERT(memberExpr->Object()->TsType()->IsAnyType() ||
                        etsg_->GetAccumulatorType()->HasTypeFlag(checker::TypeFlag::INTEGRAL));
        propReg_ = etsg_->AllocReg();
        etsg_->StoreAccumulator(node_, propReg_);
    }
}

void LReference::SetValueComputed(const ir::MemberExpression *memberExpr) const
{
    auto const *objectType = GetMemberReceiverType(memberExpr);

    if (objectType->IsArrayType() || objectType->IsResizableArrayType()) {
        auto vRegtype = etsg_->GetVRegType(baseReg_);
        ES2PANDA_ASSERT(vRegtype != nullptr);
        auto *elementType = vRegtype->IsArrayType() ? vRegtype->AsArrayType()->ElementType()
                                                    : vRegtype->AsResizableArrayType()->ElementType();
        etsg_->StoreArrayElement(node_, baseReg_, propReg_, elementType);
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
    etsg_->StoreAccumulator(node_, argReg);
    if (sig->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        etsg_->CallExact(node_, sig->InternalName(), argReg);
    } else if (memberExpr->Object()->IsSuperExpression()) {
        etsg_->CallExact(node_, sig->InternalName(), baseReg_, argReg);
    } else {
        etsg_->CallVirtual(node_, sig, baseReg_, argReg);
    }
}

void LReference::SetValue() const
{
    if (node_->IsIdentifier()) {
        auto ident = node_->AsIdentifier();
        // Top-level accessor
        if (checker::Checker::IsVariableGetterSetter(ident->Variable())) {
            ES2PANDA_ASSERT(ident->Accessors() != nullptr);
            auto const *source = ident->Accessors()->Setter();
            ES2PANDA_ASSERT(source != nullptr);
            auto const *sig = source->Function()->Signature();
            ES2PANDA_ASSERT(sig != nullptr);
            ES2PANDA_ASSERT(sig->Function() != nullptr);
            auto argReg = etsg_->AllocReg();
            etsg_->StoreAccumulator(node_, argReg);
            etsg_->CallExact(node_, sig->InternalName(), argReg);
        } else {
            etsg_->StoreVar(ident);
        }
        return;
    }

    const auto *const memberExpr = node_->AsMemberExpression();
    const auto *const memberExprTsType = memberExpr->TsType();
    etsg_->ApplyConversion(node_, memberExprTsType);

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
        etsg_->StoreStaticProperty(node_, memberExprTsType, fullName);
        return;
    }

    const auto *type = memberExpr->PropVar()->TsType();

    etsg_->StoreProperty(node_, type, baseReg_, fullName);
}

}  // namespace ark::es2panda::compiler
