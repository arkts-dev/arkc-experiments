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

#include "checker/types/ets/methodType.h"
#include "checker/typeContext.h"

namespace ark::es2panda::checker {

MethodType::MethodType(const GlobalTypeContext &types, util::StringView name,
                       ArenaVector<Signature const *> &&signatures)
    : Type(types, TypeFlag::METHOD), name_(name), signatures_(std::move(signatures))
{
    for (auto *signature : signatures_) {
        signature->CheckDomain(types);
    }
}

bool MethodType::HasGetter() const
{
    return std::any_of(signatures_.begin(), signatures_.end(),
                       [](auto *signature) { return signature->HasSignatureFlag(SignatureFlags::GETTER); });
}

bool MethodType::HasSetter() const
{
    return std::any_of(signatures_.begin(), signatures_.end(),
                       [](auto *signature) { return signature->HasSignatureFlag(SignatureFlags::SETTER); });
}

bool MethodType::IsAccessor() const
{
    return HasGetter() || HasSetter();
}

void MethodType::Iterate(const TypeTraverser &func) const
{
    for (auto *signature : signatures_) {
        for (auto *parameter : signature->TypeParams()) {
            func(parameter);
        }
        for (auto *parameter : signature->Params()) {
            func(parameter->TsType());
        }
        if (signature->RestVar() != nullptr) {
            func(signature->RestVar()->TsType());
        }
        func(signature->ReturnType());
    }
}

MethodType *MethodType::WithSignatures(ArenaVector<Signature const *> &&signatures)
{
    auto *result = Domain().Allocator()->New<MethodType>(Domain(), name_, std::move(signatures));
    result->SetVariable(Variable());
    return result;
}

MethodType *MethodType::WithAddedSignature(Signature const *signature)
{
    auto signatures = CallSignatures();
    signatures.push_back(signature);
    return WithSignatures(std::move(signatures));
}

bool MethodType::IsExtensionFunctionType() const
{
    return std::any_of(signatures_.begin(), signatures_.end(), [](auto *signature) {
        return signature->IsExtensionFunction();
    });
}

bool MethodType::IsExtensionAccessorType() const
{
    return std::any_of(signatures_.begin(), signatures_.end(), [](auto *signature) {
        return signature->IsExtensionAccessor();
    });
}

MethodType *MethodType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }
    auto signatures = ArenaVector<Signature const *>(Domain().Allocator()->Adapter());
    bool changed = false;
    for (auto *signature : CallSignatures()) {
        auto *result = signature->Substitute(relation, substitution);
        changed |= result != signature;
        signatures.push_back(result);
    }
    return changed ? WithSignatures(std::move(signatures)) : this;
}

}  // namespace ark::es2panda::checker
