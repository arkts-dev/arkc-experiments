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
#include "checker/types/ets/tupleType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/util.h"
#include "ets/objectType.h"
#include "ir/base/scriptFunction.h"
#include "signature.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {

SignatureInfo::SignatureInfo(const GlobalTypeContext &types)
    : typeParams(types.Allocator()->Adapter()), params(types.Allocator()->Adapter()), domain_(types)
{
}

SignatureParameter::SignatureParameter(varbinder::LocalVariable *binding)
    : binding_(binding), type_(binding->TsType()), flags_(binding->Flags())
{
    ES2PANDA_ASSERT(type_ != nullptr);
}

SignatureParameter::SignatureParameter(SignatureParameter const &source, Type *type)
    : binding_(source.binding_), type_(type), flags_(source.flags_)
{
    ES2PANDA_ASSERT(type_ != nullptr);
}

varbinder::Decl *SignatureParameter::Declaration() const noexcept
{
    return binding_->Declaration();
}

util::StringView const &SignatureParameter::Name() const
{
    return binding_->Name();
}

SignatureInfo::SignatureInfo(const SignatureInfo *other) : SignatureInfo(other->Domain())
{
    typeParams = other->typeParams;
    minArgCount = other->minArgCount;
    params = other->params;
    restVar = other->restVar;
}

Signature::Signature(SignatureInfo *signatureInfo, Type *returnType, ir::ScriptFunction *func, SignatureFlags flags,
                     ObjectType *owner, varbinder::Variable *ownerVar, util::StringView internalName)
    : signatureInfo_(signatureInfo->Domain().Allocator()->New<SignatureInfo>(std::move(*signatureInfo))),
      returnType_(returnType), func_(func), flags_(flags), internalName_(internalName), ownerObj_(owner), ownerVar_(ownerVar)
{
    CheckDomain(Domain());
}

Signature::Signature(SignatureInfo const *shape, Type *returnType, ir::ScriptFunction *function, SignatureFlags flags,
                     ObjectType *owner, varbinder::Variable *ownerVar, util::StringView internalName)
    : signatureInfo_(shape), returnType_(returnType), func_(function), flags_(flags), internalName_(internalName),
      ownerObj_(owner), ownerVar_(ownerVar)
{
    CheckDomain(Domain());
}

void Signature::CheckDomain(const GlobalTypeContext &types) const
{
    types.CheckDomain(Domain());
    types.CheckType(returnType_);
    types.CheckType(ownerObj_);
    for (auto *parameter : TypeParams()) {
        types.CheckType(parameter);
    }
    for (auto *parameter : Params()) {
        types.CheckType(parameter->TsType());
    }
    if (RestVar() != nullptr) {
        types.CheckType(RestVar()->TsType());
    }
}

size_t Signature::FixedParameterCount() const
{
    auto const *rest = RestVar();
    return ArgCount() +
           (rest != nullptr && rest->TsType()->IsTupleType() ? rest->TsType()->AsTupleType()->GetTupleSize() : 0U);
}

size_t Signature::MinimumParameterCount() const
{
    auto const *rest = RestVar();
    // A nonempty tuple suffix fixes the last required position. An empty
    // tuple contributes no position, so optional prefix parameters stay optional.
    return rest != nullptr && rest->TsType()->IsTupleType() && rest->TsType()->AsTupleType()->GetTupleSize() != 0U
               ? FixedParameterCount()
               : MinArgCount();
}

Signature const *Signature::WithReturnType(Type *type) const
{
    if (type == returnType_) {
        return this;
    }
    auto *result = Domain().Allocator()->New<Signature>(signatureInfo_, type, func_, flags_, ownerObj_, ownerVar_, internalName_);
    return result;
}

Signature const *Signature::WithFlags(SignatureFlags flags) const
{
    if (flags == flags_) {
        return this;
    }
    return Domain().Allocator()->New<Signature>(signatureInfo_, returnType_, func_, flags, ownerObj_, ownerVar_, internalName_);
}

Signature const *Signature::MapTypes(const std::function<Type *(Type *, size_t)> &parameters,
                                     const std::function<Type *(Type *)> &result) const
{
    auto *allocator = Domain().Allocator();
    SignatureInfo *info = nullptr;
    auto replace = [&](SignatureParameter const *parameter, size_t index) {
        auto *type = parameters(parameter->TsType(), index);
        if (type == parameter->TsType()) {
            return parameter;
        }
        if (info == nullptr) {
            info = allocator->New<SignatureInfo>(signatureInfo_);
        }
        return static_cast<SignatureParameter const *>(allocator->New<SignatureParameter>(*parameter, type));
    };
    for (size_t index = 0; index < Params().size(); ++index) {
        auto *parameter = replace(Params()[index], index);
        if (info != nullptr) {
            info->params[index] = parameter;
        }
    }
    if (RestVar() != nullptr) {
        auto *parameter = replace(RestVar(), Params().size());
        if (info != nullptr) {
            info->restVar = parameter;
        }
    }
    auto *returnType = result(ReturnType());
    if (info != nullptr) {
        return allocator->New<Signature>(info, returnType, func_, flags_, ownerObj_, ownerVar_, internalName_);
    }
    return WithReturnType(returnType);
}

util::StringView Signature::InternalName() const
{
    return internalName_.Empty() && func_ != nullptr ? func_->Scope()->InternalName() : internalName_;
}

Signature const *Signature::ApplyTypeArguments(TypeRelation *relation, const Substitution *substitution) const
{
    auto *applied = Substitute(relation, substitution);
    if (applied->TypeParams().empty()) {
        return applied;
    }
    auto *info = Domain().Allocator()->New<SignatureInfo>(applied->GetSignatureInfo());
    info->typeParams.clear();
    return Domain().Allocator()->New<Signature>(info, applied->ReturnType(), applied->func_, applied->flags_,
                                               applied->ownerObj_, applied->ownerVar_, applied->internalName_);
}

Signature const *Signature::Substitute(TypeRelation *relation, const Substitution *substitution) const
{
    CheckDomain(relation->GetChecker()->Types());
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }
    auto *checker = relation->GetChecker();
    auto *allocator = checker->Allocator();
    SignatureInfo *newSigInfo = nullptr;
    size_t typeParamIndex = 0;
    size_t paramIndex = 0;
    auto ensureSigInfo = [&]() {
        if (newSigInfo != nullptr) {
            return;
        }
        newSigInfo = allocator->New<SignatureInfo>(checker->Types());
        ES2PANDA_ASSERT(newSigInfo != nullptr);
        newSigInfo->minArgCount = signatureInfo_->minArgCount;
        newSigInfo->typeParams.insert(newSigInfo->typeParams.end(), signatureInfo_->typeParams.begin(),
                                      signatureInfo_->typeParams.begin() + typeParamIndex);
        newSigInfo->params.insert(newSigInfo->params.end(), signatureInfo_->params.begin(),
                                  signatureInfo_->params.begin() + paramIndex);
    };

    for (auto *tparam : signatureInfo_->typeParams) {
        auto *newTparam = tparam->Substitute(relation, substitution);
        if (newTparam != tparam) {
            ensureSigInfo();
        }
        if (newSigInfo != nullptr) {
            newSigInfo->typeParams.push_back(newTparam);
        }
        ++typeParamIndex;
    }

    for (auto *param : signatureInfo_->params) {
        auto *newParamType = param->TsType()->Substitute(relation, substitution);
        if (newParamType != param->TsType()) {
            ensureSigInfo();
            auto *newParam = allocator->New<SignatureParameter>(*param, newParamType);
            newSigInfo->params.push_back(newParam);
        } else if (newSigInfo != nullptr) {
            newSigInfo->params.push_back(param);
        }
        ++paramIndex;
    }

    if (signatureInfo_->restVar != nullptr) {
        auto *newRestType = signatureInfo_->restVar->TsType()->Substitute(relation, substitution);
        if (newRestType != signatureInfo_->restVar->TsType()) {
            ensureSigInfo();
            auto *newRestVar = allocator->New<SignatureParameter>(*signatureInfo_->restVar, newRestType);
            newSigInfo->restVar = newRestVar;
        } else if (newSigInfo != nullptr) {
            newSigInfo->restVar = &*signatureInfo_->restVar;
        }
    }

    auto *newReturnType = returnType_->Substitute(relation, substitution);
    if (newSigInfo == nullptr && newReturnType == returnType_) {
        return this;
    }

    if (newSigInfo == nullptr) {
        return allocator->New<Signature>(signatureInfo_, newReturnType, func_, flags_, ownerObj_, ownerVar_, internalName_);
    }
    return allocator->New<Signature>(newSigInfo, newReturnType, func_, flags_, ownerObj_, ownerVar_, internalName_);
}

}  // namespace ark::es2panda::checker
