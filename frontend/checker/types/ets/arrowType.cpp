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
#include "checker/types/ets/arrowType.h"
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {

ArrowType::ArrowType(const GlobalTypeContext &types, Signature const *signature)
    : Type(types, TypeFlag::ARROW),
      signature_(signature->GetSignatureInfo(), signature->ReturnType(), nullptr,
                 static_cast<SignatureFlags>(signature->Flags() & ~SignatureFlags::NEED_RETURN_TYPE),
                 signature->Owner(), signature->OwnerVar(), util::StringView {})
{
    signature->CheckDomain(types);
}

void ArrowType::Iterate(const TypeTraverser &func) const
{
    for (auto *parameter : signature_.TypeParams()) {
        func(parameter);
    }
    for (auto *parameter : signature_.Params()) {
        func(parameter->TsType());
    }
    if (signature_.RestVar() != nullptr) {
        func(signature_.RestVar()->TsType());
    }
    func(signature_.ReturnType());
}

ArrowType *ArrowType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    auto *signature = ArrowSignature()->Substitute(relation, substitution);
    return signature == ArrowSignature() ? this : relation->GetChecker()->CreateArrowType(signature);
}

}  // namespace ark::es2panda::checker
