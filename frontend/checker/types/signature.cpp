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
#include "checker/queryCacheScope.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <optional>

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

varbinder::LocalVariable *GetParameterBinding(SignatureParameter const *parameter)
{
    return parameter->binding_;
}

SignatureInfo::SignatureInfo(const SignatureInfo *other) : SignatureInfo(other->Domain())
{
    kind = other->kind;
    typeParams = other->typeParams;
    minArgCount = other->minArgCount;
    params = other->params;
    restVar = other->restVar;
    resultArguments_ = other->resultArguments_;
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
        ES2PANDA_ASSERT(parameter->IsTypeParameter());
        types.CheckType(parameter);
    }
    for (auto *parameter : Params()) {
        types.CheckType(parameter->TsType());
    }
    if (RestVar() != nullptr) {
        types.CheckType(RestVar()->TsType());
    }
}

Type *RestParameterContainer(Type *type)
{
    // Signature construction checks constraint cycles before resolving parameters.
    while (type != nullptr && type->IsTypeParameter()) {
        type = type->AsTypeParameter()->GetConstraintType();
    }
    return type;
}

bool Signature::HasOpenRest() const
{
    auto *rest = RestContainer();
    return rest != nullptr && !rest->IsTupleType();
}

bool Signature::HasTypeError() const
{
    return ContainsTypeError(ReturnType()) || (RestVar() != nullptr && ContainsTypeError(RestVar()->TsType())) ||
           std::any_of(TypeParams().begin(), TypeParams().end(), ContainsTypeError) ||
           std::any_of(Params().begin(), Params().end(),
                       [](auto *param) { return ContainsTypeError(param->TsType()); });
}

bool Signature::HasSameParameterShape(Signature const *other) const
{
    return Kind() == other->Kind() && ArgCount() == other->ArgCount() &&
           HasRestParameter() == other->HasRestParameter() &&
           HasOpenRest() == other->HasOpenRest() && FixedParameterCount() == other->FixedParameterCount();
}

size_t Signature::FixedParameterCount() const
{
    auto *rest = RestContainer();
    return ArgCount() + (rest != nullptr && rest->IsTupleType() ? rest->AsTupleType()->GetTupleSize() : 0U);
}

size_t Signature::InvocationArity() const
{
    // An open rest occupies one array slot. A tuple rest occupies one slot per element.
    return FixedParameterCount() + static_cast<size_t>(HasOpenRest());
}

size_t Signature::MinimumParameterCount() const
{
    auto count = FixedParameterCount();
    return count == ArgCount() ? MinArgCount() : count;
}

Signature const *Signature::WithReturnType(Type *type) const
{
    if (type == returnType_) {
        return this;
    }
    return Domain().Allocator()->New<Signature>(signatureInfo_, type, func_, flags_, ownerObj_, ownerVar_, internalName_);
}

Signature const *Signature::WithInferredReturnType(TypeRelation *relation, Signature const *definition) const
{
    auto const *arguments = signatureInfo_->resultArguments_;
    if (arguments == nullptr && signatureInfo_ == definition->signatureInfo_) {
        return definition;
    }
    auto *type = definition->ReturnType();
    if (arguments != nullptr) {
        Substitution application(arguments->begin(), arguments->end());
        type = type->Substitute(relation, &application);
    }
    auto flags = static_cast<SignatureFlags>(
        (flags_ & ~SignatureFlags::NEED_RETURN_TYPE) |
        (definition->Flags() & (SignatureFlags::INFERRED_RETURN_TYPE | SignatureFlags::THIS_RETURN_TYPE)));
    return Domain().Allocator()->New<Signature>(signatureInfo_, type, func_, flags, ownerObj_, ownerVar_, internalName_);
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
    if (info == nullptr) {
        return WithReturnType(returnType);
    }
    // This private copy has no other writer. Publish it directly, as for a shared shape.
    SignatureInfo const *shape = info;
    return allocator->New<Signature>(shape, returnType, func_, flags_, ownerObj_, ownerVar_, internalName_);
}

util::StringView Signature::InternalName() const
{
    return internalName_.Empty() && func_ != nullptr ? func_->Scope()->InternalName() : internalName_;
}

Signature const *Signature::ApplyTypeArguments(TypeRelation *relation, const Substitution *substitution) const
{
    return Substitute(relation, substitution, true);
}

// Specializing an enclosing declaration must also specialize its methods'
// quantifiers. For C<T>.take<U extends T>(value: U), C<String> exposes a fresh
// U constrained by String. Keeping the declaration's U rejects even String
// arguments against the unrelated, universally quantified class binder T.
// Replacing U by its upper bound would instead erase the method's quantifier
// and admit arguments that do not satisfy the actual chosen U.
//
// Bounds and defaults can refer to other method parameters or recursively to
// their own parameter. Reserve the whole remaining binder scope first, then
// publish its bounds/defaults using the combined outer and local substitution.
// Never mutate a declaration binder or capture a partly constructed bound in a
// fresh signature. Explicitly supplied method arguments already replace their
// binders; independent method scopes need no fresh allocation.
static std::optional<Substitution> SpecializeSignatureBinders(Signature const *signature, TypeRelation *relation,
                                                              Substitution const &outer)
{
    bool changed = false;
    for (auto *type : signature->TypeParams()) {
        if (outer.count(type->AsTypeParameter()->GetOriginal()) != 0) {
            continue;
        }
        auto *parameter = type->AsTypeParameter();
        auto *bound = parameter->GetConstraintType();
        if (bound == nullptr) {
            QueryCacheScope::MarkIncomplete();
            return std::nullopt;
        }
        auto *defaultType = parameter->GetDefaultType();
        changed |= bound->Substitute(relation, &outer) != bound ||
                   (defaultType != nullptr && defaultType->Substitute(relation, &outer) != defaultType);
    }
    if (!changed) {
        return std::nullopt;
    }
    auto *checker = relation->GetChecker();
    auto composed = outer;
    for (auto *type : signature->TypeParams()) {
        if (outer.count(type->AsTypeParameter()->GetOriginal()) != 0) {
            continue;
        }
        auto *parameter = type->AsTypeParameter();
        auto *fresh = checker->Allocator()->New<TypeParameter>(
            checker->Types(), parameter->GetDeclNode(), parameter->AllowsUnsafeVariance(), parameter->GetVariance());
        fresh->SetVariable(parameter->Variable());
        composed.emplace(parameter->GetOriginal(), fresh);
    }
    for (auto *type : signature->TypeParams()) {
        if (outer.count(type->AsTypeParameter()->GetOriginal()) != 0) {
            continue;
        }
        auto *parameter = type->AsTypeParameter();
        auto *fresh = composed.at(parameter->GetOriginal())->AsTypeParameter();
        fresh->SetConstraintType(parameter->GetConstraintType()->Substitute(relation, &composed));
        if (auto *defaultType = parameter->GetDefaultType(); defaultType != nullptr) {
            fresh->SetDefaultType(defaultType->Substitute(relation, &composed));
        }
    }
    return composed;
}

Signature const *Signature::Substitute(TypeRelation *relation, const Substitution *substitution) const
{
    return Substitute(relation, substitution, false);
}

Signature const *Signature::Substitute(TypeRelation *relation, const Substitution *substitution, bool apply) const
{
    CheckDomain(relation->GetChecker()->Types());
    if (substitution == nullptr || substitution->empty()) {
        if (!apply || TypeParams().empty()) {
            return this;
        }
        SignatureInfo info(signatureInfo_);
        info.typeParams.clear();
        return Domain().Allocator()->New<Signature>(&info, returnType_, func_, flags_, ownerObj_, ownerVar_, internalName_);
    }
    auto *checker = relation->GetChecker();
    auto *allocator = checker->Allocator();
    auto specialized = apply ? std::nullopt : SpecializeSignatureBinders(this, relation, *substitution);
    if (specialized.has_value()) {
        substitution = &*specialized;
    }
    SignatureInfo *newSigInfo = nullptr;
    size_t typeParamIndex = 0;
    size_t paramIndex = 0;
    auto ensureSigInfo = [&]() {
        if (newSigInfo != nullptr) {
            return;
        }
        newSigInfo = allocator->New<SignatureInfo>(checker->Types());
        ES2PANDA_ASSERT(newSigInfo != nullptr);
        newSigInfo->kind = Kind();
        newSigInfo->minArgCount = signatureInfo_->minArgCount;
        newSigInfo->restVar = signatureInfo_->restVar;
        newSigInfo->typeParams.insert(newSigInfo->typeParams.end(), signatureInfo_->typeParams.begin(),
                                      signatureInfo_->typeParams.begin() + typeParamIndex);
        newSigInfo->params.reserve(Params().size());
        newSigInfo->params.insert(newSigInfo->params.end(), signatureInfo_->params.begin(),
                                  signatureInfo_->params.begin() + paramIndex);
    };

    if (apply && !TypeParams().empty()) {
        ensureSigInfo();
    } else {
        for (auto *parameter : TypeParams()) {
            auto *replacement = parameter->Substitute(relation, substitution);
            if (replacement != parameter) {
                ensureSigInfo();
            }
            if (newSigInfo != nullptr && replacement->IsTypeParameter()) {
                newSigInfo->typeParams.push_back(replacement);
            }
            ++typeParamIndex;
        }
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
        }
    }

    if (HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
        // The header can be applied before the definition has a result. Its
        // eventual result uses the same class and method arguments as its inputs.
        ensureSigInfo();
        auto application = *substitution;
        if (auto const *previous = signatureInfo_->resultArguments_; previous != nullptr) {
            for (auto [parameter, argument] : *previous) {
                application[parameter] = argument->Substitute(relation, substitution);
            }
        }
        newSigInfo->resultArguments_ = allocator->New<SignatureInfo::ResultArguments>(
            application.begin(), application.end(), allocator->Adapter());
    }
    auto *newReturnType = returnType_->Substitute(relation, substitution);
    if (newSigInfo == nullptr) {
        return WithReturnType(newReturnType);
    }
    SignatureInfo const *shape = newSigInfo;
    return allocator->New<Signature>(shape, newReturnType, func_, flags_, ownerObj_, ownerVar_, internalName_);
}

}  // namespace ark::es2panda::checker
