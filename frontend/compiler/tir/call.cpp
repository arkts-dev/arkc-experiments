/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "checker/types/signature.h"
#include "compiler/base/lreference.h"
#include "compiler/tir/call.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsAsExpression.h"

namespace ark::es2panda::tir {

Call Call::From(ir::CallExpression const *expr)
{
    auto *signature = expr->Signature();
    auto *callee = expr->Callee();
    ES2PANDA_ASSERT(signature != nullptr && !callee->TsType()->IsArrowType());
    auto build = [expr, signature](Kind kind, ir::Expression const *receiver = nullptr,
                                   checker::Type const *receiverType = nullptr) {
        return Call {kind, expr, expr->TsType(), signature, Operands(expr->Arguments()), expr->UncheckedType(),
                     receiver, receiverType};
    };
    if (signature->HasSignatureFlag(checker::SignatureFlags::STATIC)) {
        return build(Kind::STATIC);
    }
    if (callee->IsIdentifier()) {
        return build(Kind::VIRTUAL);
    }
    if (callee->IsMemberExpression()) {
        auto *member = callee->AsMemberExpression();
        auto *receiver = member->Object();
        return build(receiver->IsSuperExpression() ? Kind::DIRECT : Kind::VIRTUAL, receiver,
                     compiler::GetMemberReceiverType(member));
    }
    if (callee->IsIntrinsicNode()) {
        auto *ref = callee->AsIntrinsicNode();
        ES2PANDA_ASSERT(ref->Id() == "directmethod" || ref->Id() == "virtualmethod");
        return build(ref->Id() == "directmethod" ? Kind::DIRECT : Kind::VIRTUAL, ref->Arguments()[2],
                     ref->Arguments()[0]->TsType());
    }
    ES2PANDA_ASSERT(expr->IsConstructorCall() && (callee->IsSuperExpression() || callee->IsThisExpression()));
    return build(Kind::DIRECT, callee, callee->TsType());
}

size_t Call::ArgumentCount() const
{
    ES2PANDA_ASSERT(arguments.Size() >= target->MinArgCount());
    ES2PANDA_ASSERT(target->HasRestParameter() || arguments.Size() <= target->ArgCount());
    return target->ArgCount() + static_cast<size_t>(target->HasRestParameter());
}

Argument Call::ArgumentAt(size_t index) const
{
    ES2PANDA_ASSERT(index < ArgumentCount());
    auto *declaration = target->HasFunction() ? target->Function()->Signature() : target;
    auto parameterAt = [index](checker::Signature const *signature) {
        return index < signature->ArgCount() ? signature->Params()[index] : signature->RestVar();
    };
    auto *parameter = parameterAt(target);
    auto *slot = parameterAt(declaration);
    ES2PANDA_ASSERT(parameter != nullptr);
    auto *type = parameter->TsType();
    auto *storage = slot != nullptr ? slot->TsType() : type;
    if (index < target->ArgCount()) {
        if (index >= arguments.Size()) {
            return {Argument::Omitted {}, type, storage};
        }
        return {arguments[index], type, storage};
    }

    auto rest = index < arguments.Size() ? arguments.SubSpan(index) : Operands {};
    if (!rest.Empty()) {
        auto *first = rest[0];
        if (first->IsTSAsExpression()) {
            first = first->AsTSAsExpression()->Expr();
        }
        if (first->IsSpreadElement()) {
            ES2PANDA_ASSERT(rest.Size() == 1U);
            return {first->AsSpreadElement()->Argument(), type, storage};
        }
    }
    ES2PANDA_ASSERT(type->IsArrayType());
    return {rest, type, storage};
}

}  // namespace ark::es2panda::tir
