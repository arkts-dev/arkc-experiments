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

#include "checker/checker.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/base/lreference.h"
#include "compiler/core/codeGen.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "varbinder/variable.h"

#include <string>

namespace ark::es2panda::compiler {

checker::Type const *GetMemberReceiverType(ir::MemberExpression const *member)
{
    if (auto *receiver = member->ReceiverType(); receiver != nullptr) {
        return receiver;
    }
    // LEGACY manually bound lowering/plugin nodes can omit this metadata.
    return member->Object()->TsType();
}

varbinder::LocalVariable *GetTupleField(checker::Checker *checker, checker::TupleType const *tuple, size_t index)
{
    ES2PANDA_ASSERT(index < tuple->GetTupleSize());
    auto *field = tuple->GetWrapperType()->GetOwnProperty(checker, checker::PropertyType::INSTANCE_FIELD,
                                                          util::StringView("$" + std::to_string(index)));
    ES2PANDA_ASSERT(field != nullptr);
    return field;
}

varbinder::LocalVariable *GetTupleField(checker::Checker *checker, ir::MemberExpression const *member)
{
    auto *receiver = GetMemberReceiverType(member);
    if (!member->IsComputed() || receiver == nullptr || !receiver->IsTupleType()) {
        return nullptr;
    }
    auto const &index = member->Property()->AsNumberLiteral()->Number();
    ES2PANDA_ASSERT(index.IsInteger() && index.GetLong() >= 0);
    return GetTupleField(checker, receiver->AsTupleType(), static_cast<size_t>(index.GetLong()));
}

LReference::LReference(CodeGen *cg, const ir::AstNode *target) : etsg_(cg), node_(target)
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

void LReference::SetValue() const
{
    if (node_->IsIdentifier()) {
        etsg_->StoreVar(node_->AsIdentifier());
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
    auto *field = memberExpr->PropVar();
    etsg_->StoreField(node_, field, checker::Checker::IsVariableStatic(field) ? VReg::Invalid() : baseReg_);
}

}  // namespace ark::es2panda::compiler
