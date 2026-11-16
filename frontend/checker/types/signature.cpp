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

#include "signature.h"
#include "varbinder/variable.h"
#include "varbinder/declaration.h"
#include "ir/base/scriptFunction.h"

#include "checker/checker.h"
#include "ets/objectType.h"
#include "compiler/lowering/util.h"

namespace ark::es2panda::checker {

SignatureInfo::SignatureInfo(const GlobalTypeContext &types)
    : typeParams(types.Allocator()->Adapter()), params(types.Allocator()->Adapter()), domain_(types)
{
}

SignatureInfo::SignatureInfo(const SignatureInfo *other) : SignatureInfo(other->Domain())
{
    auto *allocator = domain_.Allocator();
    typeParams = other->typeParams;
    minArgCount = other->minArgCount;
    for (auto *parameter : other->params) {
        params.push_back(parameter->Copy(allocator, parameter->Declaration()));
        params.back()->SetTsType(parameter->TsType());
    }
    if (other->restVar != nullptr) {
        restVar = other->restVar->Copy(allocator, other->restVar->Declaration());
        restVar->SetTsType(other->restVar->TsType());
    }
}

Signature::Signature(SignatureInfo *signatureInfo, Type *returnType, ir::ScriptFunction *func)
    : signatureInfo_(signatureInfo), returnType_(returnType), func_(func)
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

void Signature::SetReturnType(Type *type) noexcept
{
    Domain().CheckType(type);
    returnType_ = type;
}

void Signature::SetOwner(ObjectType *owner) noexcept
{
    Domain().CheckType(owner);
    ownerObj_ = owner;
}

void Signature::SetRestVar(varbinder::LocalVariable *restVar)
{
    if (restVar != nullptr) {
        Domain().CheckType(restVar->TsType());
    }
    signatureInfo_->restVar = restVar;
}

util::StringView Signature::InternalName() const
{
    return internalName_.Empty() && func_ != nullptr ? func_->Scope()->InternalName() : internalName_;
}

Signature *Signature::Substitute(TypeRelation *relation, const Substitution *substitution)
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
            auto *newParam = param->Copy(allocator, param->Declaration());
            newParam->SetTsType(newParamType);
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
            auto *newRestVar = signatureInfo_->restVar->Copy(allocator, signatureInfo_->restVar->Declaration());
            newRestVar->SetTsType(newRestType);
            newSigInfo->restVar = newRestVar;
        } else if (newSigInfo != nullptr) {
            newSigInfo->restVar = &*signatureInfo_->restVar;
        }
    }

    auto *newReturnType = returnType_->Substitute(relation, substitution);
    if (newSigInfo == nullptr && newReturnType == returnType_) {
        return this;
    }

    auto *result =
        allocator->New<Signature>(newSigInfo == nullptr ? &*signatureInfo_ : newSigInfo, newReturnType, func_);
    ES2PANDA_ASSERT(result != nullptr);
    result->flags_ = flags_;
    result->internalName_ = internalName_;
    result->ownerObj_ = ownerObj_;
    result->ownerVar_ = ownerVar_;
    return result;
}

void Signature::ToAssemblerType(std::stringstream &ss) const
{
    ss << compiler::Signatures::MANGLE_BEGIN;

    for (const auto *param : signatureInfo_->params) {
        param->TsType()->ToAssemblerTypeWithRank(ss);
        ss << compiler::Signatures::MANGLE_SEPARATOR;
    }

    if (signatureInfo_->restVar != nullptr) {
        signatureInfo_->restVar->TsType()->ToAssemblerTypeWithRank(ss);
        ss << compiler::Signatures::MANGLE_SEPARATOR;
    }

    returnType_->ToAssemblerTypeWithRank(ss);
    ss << compiler::Signatures::MANGLE_SEPARATOR;
}

Signature *Signature::Copy(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes) const
{
    CheckDomain(relation->GetChecker()->Types());
    SignatureInfo *copiedInfo = allocator->New<SignatureInfo>(signatureInfo_);
    ES2PANDA_ASSERT(copiedInfo != nullptr);
    for (size_t idx = 0U; idx < signatureInfo_->params.size(); ++idx) {
        auto *const paramType = signatureInfo_->params[idx]->TsType();
        if (paramType->HasTypeFlag(TypeFlag::GENERIC) && paramType->IsObjectType()) {
            copiedInfo->params[idx]->SetTsType(paramType->Instantiate(allocator, relation, globalTypes));
            auto originalTypeArgs = paramType->AsObjectType()->GetOriginalBaseType()->TypeArguments();
            copiedInfo->params[idx]->TsType()->AsObjectType()->SetTypeArguments(std::move(originalTypeArgs));
        } else {
            copiedInfo->params[idx]->SetTsType(Checker::TryToInstantiate(paramType, allocator, relation, globalTypes));
        }
    }

    auto *const copiedSignature = allocator->New<Signature>(copiedInfo, returnType_, func_);
    ES2PANDA_ASSERT(copiedSignature != nullptr);
    copiedSignature->flags_ = flags_;
    copiedSignature->internalName_ = internalName_;
    copiedSignature->ownerObj_ = ownerObj_;
    copiedSignature->ownerVar_ = ownerVar_;

    return copiedSignature;
}

void Signature::ToString(std::stringstream &ss, const varbinder::Variable *variable, bool printAsMethod,
                         bool precise) const
{
    if (!signatureInfo_->typeParams.empty()) {
        ss << "<";
        for (auto it = signatureInfo_->typeParams.begin(); it != signatureInfo_->typeParams.end(); ++it) {
            (*it)->ToString(ss, precise);
            if (std::next(it) != signatureInfo_->typeParams.end()) {
                ss << ", ";
            }
        }
        ss << ">";
    }

    ss << "(";
    size_t pidx = 1;

    for (auto it = signatureInfo_->params.begin(); it != signatureInfo_->params.end(); it++) {
        ss << (!this->HasFunction()
                   ? "p" + std::to_string(pidx++)
                   : (!(*it)->Name().StartsWith(compiler::GENSYM_CORE) ? (*it)->Name().Utf8() : compiler::DUMMY_ID));

        if ((*it)->HasFlag(varbinder::VariableFlags::OPTIONAL)) {
            ss << "?";
        }

        ss << ": ";

        (*it)->TsType()->ToString(ss, precise);

        if (std::next(it) != signatureInfo_->params.end()) {
            ss << ", ";
        }
    }

    if (signatureInfo_->restVar != nullptr) {
        if (!signatureInfo_->params.empty()) {
            ss << ", ";
        }

        ss << "...";
        ss << (!this->HasFunction() ? "p" + std::to_string(pidx++)
               : !signatureInfo_->restVar->Name().StartsWith(compiler::GENSYM_CORE)
                   ? signatureInfo_->restVar->Name().Utf8()
                   : compiler::DUMMY_ID);
        ss << ": ";
        signatureInfo_->restVar->TsType()->ToString(ss, precise);
    }

    ss << ")";

    if (printAsMethod || (variable != nullptr && variable->HasFlag(varbinder::VariableFlags::METHOD))) {
        ss << ": ";
    } else {
        ss << " => ";
    }

    returnType_->ToString(ss, precise);
}

std::string Signature::ToString() const
{
    std::stringstream ss;
    ToString(ss, nullptr);
    return ss.str();
}

Signature *Signature::ToArrowSignature()
{
    auto *allocator = Domain().Allocator();
    auto *sigInfo = allocator->New<SignatureInfo>(signatureInfo_);
    ES2PANDA_ASSERT(sigInfo != nullptr);
    Type *retType = returnType_;

    auto *resultSig = allocator->New<Signature>(sigInfo, retType);
    ES2PANDA_ASSERT(resultSig != nullptr);
    resultSig->flags_ = flags_;
    // Whatever the original function. now we already know the return type.
    resultSig->flags_ &= ~SignatureFlags::NEED_RETURN_TYPE;
    resultSig->SetOwner(Owner());
    resultSig->SetOwnerVar(OwnerVar());
    ES2PANDA_ASSERT(!resultSig->HasFunction());
    return resultSig;
}

}  // namespace ark::es2panda::checker
