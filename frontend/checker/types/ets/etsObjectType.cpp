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

#include "ir/ts/tsQualifiedName.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "etsObjectType.h"

#include "checker/ETSchecker.h"
#include "checker/types/ets/etsFunctionType.h"
#include "checker/ets/conversion.h"

namespace ark::es2panda::checker {

static PropertySearchFlags UpdateMethodSearchFlags(const PropertySearchFlags &flags);

void ETSObjectType::IterateProperties(const PropertyTraverser &cb) const
{
    ForEachAllOwnProperties(cb);
    ForEachAllNonOwnProperties(cb);
}

void ETSObjectType::AddInterface(ETSObjectType *interfaceType)
{
    EnsureInterfacesInitialized();
    if (std::find(interfaces_->begin(), interfaces_->end(), interfaceType) == interfaces_->end()) {
        interfaces_->emplace_back(interfaceType);
        CacheSupertypeTransitive(interfaceType);
    }
}

void ETSObjectType::SetSuperType(ETSObjectType *super)
{
    superType_ = super;
    if (super == nullptr) {
        return;
    }
    CacheSupertypeTransitive(super);
}

void ETSObjectType::CacheSupertypeTransitive(ETSObjectType *type)
{
    EnsureTransitiveSupertypesInitialized();
    auto const insertType = [this](ETSObjectType *t) {
        return transitiveSupertypes_->insert(t->GetOriginalBaseType()).second;
    };
    if (insertType(type)) {
        type->EnsureTransitiveSupertypesInitialized();
        for (auto &t : *type->transitiveSupertypes_) {
            insertType(t);
        }
    }
}

varbinder::LocalVariable *ETSObjectType::SearchFieldsDecls(util::StringView name, PropertySearchFlags flags) const
{
    varbinder::LocalVariable *res {};
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_FIELD) != 0) {
        res = GetOwnProperty<PropertyType::INSTANCE_FIELD>(name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_FIELD) != 0)) {
        res = GetOwnProperty<PropertyType::STATIC_FIELD>(name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0)) {
        res = GetOwnProperty<PropertyType::INSTANCE_DECL>(name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0)) {
        res = GetOwnProperty<PropertyType::STATIC_DECL>(name);
    }

    return res;
}

varbinder::LocalVariable *ETSObjectType::SearchOwnMethod(util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        if (auto *res = GetOwnProperty<PropertyType::INSTANCE_METHOD>(name); res != nullptr) {
            return res;
        }
    }

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        if (auto *res = GetOwnProperty<PropertyType::STATIC_METHOD>(name); res != nullptr) {
            return res;
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ETSObjectType::SearchBaseFieldsDecls(util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_IN_BASE) == 0 ||
        (flags & (PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL)) == 0) {
        return nullptr;
    }

    constexpr auto FIELD_DECL_FLAGS =
        PropertySearchFlags::SEARCH_INSTANCE_FIELD | PropertySearchFlags::SEARCH_STATIC_FIELD |
        PropertySearchFlags::SEARCH_INSTANCE_DECL | PropertySearchFlags::SEARCH_STATIC_DECL;
    const auto fieldDeclFlags =
        static_cast<PropertySearchFlags>(flags & FIELD_DECL_FLAGS) | PropertySearchFlags::SEARCH_IN_BASE;

    for (auto type = SuperType(); type != nullptr; type = type->SuperType()) {
        if (auto *res = type->SearchFieldsDecls(name, fieldDeclFlags); res != nullptr) {
            return res;
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ETSObjectType::SearchMethods(util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_METHOD) == 0) {
        return nullptr;
    }

    if ((flags & PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION) != 0) {
        return SearchOwnMethod(name, flags);
    }

    return CreateSyntheticVarFromEverySignature(name, flags);
}

varbinder::LocalVariable *ETSObjectType::SearchInterfacesProperty(util::StringView name,
                                                                  PropertySearchFlags flags) const
{
    if (((flags & PropertySearchFlags::SEARCH_INSTANCE) == 0 && (flags & PropertySearchFlags::SEARCH_STATIC) != 0) ||
        (flags & PropertySearchFlags::SEARCH_IN_INTERFACES) == 0) {
        return nullptr;
    }

    EnsureInterfacesInitialized();
    for (auto *interface : *interfaces_) {
        if (auto *res = interface->GetProperty(name, flags); res != nullptr) {
            return res;
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ETSObjectType::GetProperty(util::StringView name, PropertySearchFlags flags) const
{
    if (auto *res = SearchFieldsDecls(name, flags); res != nullptr) {
        return res;
    }

    if (auto *res = SearchMethods(name, flags); res != nullptr) {
        return res;
    }

    if (auto *res = SearchInterfacesProperty(name, flags); res != nullptr) {
        return res;
    }

    if ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && superType_ != nullptr) {
        return superType_->GetProperty(name, flags);
    }

    return nullptr;
}

static PropertySearchFlags ExtractInheritedOverloadDeclSearchFlags(PropertySearchFlags flags)
{
    return static_cast<PropertySearchFlags>(
        flags & (PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
                 PropertySearchFlags::SEARCH_INSTANCE_DECL | PropertySearchFlags::SEARCH_STATIC_DECL));
}

void ETSObjectType::CollectInheritedOverloadDecls(std::vector<varbinder::LocalVariable *> &overloadVars,
                                                  util::StringView name, PropertySearchFlags flags) const
{
    auto declFlags = ExtractInheritedOverloadDeclSearchFlags(flags);
    if ((declFlags & PropertySearchFlags::SEARCH_DECL) == 0) {
        return;
    }

    if (auto *res = SearchFieldsDecls(name, declFlags);
        ETSChecker::IsVariableOverloadDeclaration(res) &&
        std::find(overloadVars.begin(), overloadVars.end(), res) == overloadVars.end()) {
        overloadVars.emplace_back(res);
    }

    if ((declFlags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && superType_ != nullptr) {
        superType_->CollectInheritedOverloadDecls(overloadVars, name, declFlags);
    }

    if ((declFlags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        EnsureInterfacesInitialized();
        for (auto *iface : *interfaces_) {
            iface->CollectInheritedOverloadDecls(overloadVars, name, declFlags);
        }
    }
}

static PropertySearchFlags ComputeOverloadMethodFlags(PropertySearchFlags flags)
{
    return static_cast<PropertySearchFlags>(
        UpdateMethodSearchFlags(flags) &
        (PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::SEARCH_IN_INTERFACES |
         PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::IGNORE_ABSTRACT));
}

void ETSObjectType::CollectPrecedingMethodsBeforeOverloadDecl(std::vector<Signature *> &signatures,
                                                              util::StringView name, PropertySearchFlags methodFlags,
                                                              PropertySearchFlags declFlags) const
{
    if (ETSChecker::IsVariableOverloadDeclaration(SearchFieldsDecls(name, declFlags))) {
        return;
    }

    auto *checker = GetRelation()->GetChecker()->AsETSChecker();
    if ((methodFlags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        AddSignatureFromFunction(signatures, methodFlags, checker, GetOwnProperty<PropertyType::STATIC_METHOD>(name));
    }
    if ((methodFlags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        AddSignatureFromFunction(signatures, methodFlags, checker, GetOwnProperty<PropertyType::INSTANCE_METHOD>(name));
    }

    if ((methodFlags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && SuperType() != nullptr) {
        SuperType()->CollectPrecedingMethodsBeforeOverloadDecl(signatures, name, methodFlags, declFlags);
    }
    if ((methodFlags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        EnsureInterfacesInitialized();
        for (auto *iface : *interfaces_) {
            iface->CollectPrecedingMethodsBeforeOverloadDecl(signatures, name, methodFlags, declFlags);
        }
    }
}

bool ETSObjectType::IsPropertyInherited(const varbinder::Variable *var)
{
    if (var->HasFlag(varbinder::VariableFlags::PRIVATE)) {
        return GetProperty(var->Name(), PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) == var;
    }

    if (var->HasFlag(varbinder::VariableFlags::PROTECTED)) {
        return (GetProperty(var->Name(), PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) ==
                var) ||
               this->IsPropertyOfAscendant(var);
    }

    return true;
}

bool ETSObjectType::IsPropertyOfAscendant(const varbinder::Variable *var) const
{
    if (this->SuperType() == nullptr) {
        return false;
    }

    if (this->SuperType()->GetProperty(var->Name(),
                                       PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) == var) {
        return true;
    }

    return this->SuperType()->IsPropertyOfAscendant(var);
}

bool ETSObjectType::IsSignatureInherited(Signature *signature)
{
    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
        return signature->Owner() == this;
    }

    if (signature->HasSignatureFlag(SignatureFlags::PROTECTED)) {
        return signature->Owner() == this || this->IsDescendantOf(signature->Owner());
    }

    return true;
}

bool ETSObjectType::IsDescendantOf(const ETSObjectType *ascendant) const
{
    if (this->SuperType() == nullptr) {
        return false;
    }

    if (this->SuperType() == ascendant) {
        return true;
    }

    return this->SuperType()->IsDescendantOf(ascendant);
}

static bool HasAccessor(const PropertySearchFlags &flags, const ETSFunctionType *funcType)
{
    if ((flags & (PropertySearchFlags::IS_GETTER | PropertySearchFlags::IS_SETTER)) != 0) {
        return true;
    }
    return funcType->HasTypeFlag(TypeFlag::GETTER) || funcType->HasTypeFlag(TypeFlag::SETTER);
}

static void UpdateDeclarationForGetterSetter(varbinder::LocalVariable *res, const ETSFunctionType *funcType,
                                             const PropertySearchFlags &flags)
{
    if (!HasAccessor(flags, funcType) || res->Declaration() != nullptr) {
        return;
    }

    auto frontGetter = std::find_if(funcType->CallSignatures().begin(), funcType->CallSignatures().end(),
                                    [](Signature *sig) { return sig->Function()->IsGetter(); });
    auto var = frontGetter == funcType->CallSignatures().end() ? funcType->CallSignatures().front()->OwnerVar()
                                                               : (*frontGetter)->OwnerVar();
    auto decl = var->Declaration();
    if (decl == nullptr || decl->Node() == nullptr) {
        return;
    }
    res->Reset(decl, var->Flags());
}

static PropertySearchFlags UpdateOverloadDeclarationSearchFlags(const PropertySearchFlags &flags)
{
    if ((flags & PropertySearchFlags::IGNORE_OVERLOAD) != 0) {
        return flags;
    }
    PropertySearchFlags syntheticFlags = flags;
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        syntheticFlags &= ~PropertySearchFlags::SEARCH_INSTANCE_METHOD;
        syntheticFlags |= PropertySearchFlags::SEARCH_INSTANCE_DECL;
    }
    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        syntheticFlags &= ~PropertySearchFlags::SEARCH_STATIC_METHOD;
        syntheticFlags |= PropertySearchFlags::SEARCH_STATIC_DECL;
    }
    return syntheticFlags;
}

static PropertySearchFlags UpdateMethodSearchFlags(const PropertySearchFlags &flags)
{
    if ((flags & PropertySearchFlags::IGNORE_OVERLOAD) != 0) {
        return flags;
    }
    PropertySearchFlags syntheticFlags = flags;
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0) {
        syntheticFlags &= ~PropertySearchFlags::SEARCH_INSTANCE_DECL;
        syntheticFlags |= PropertySearchFlags::SEARCH_INSTANCE_METHOD;
    }
    if ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0) {
        syntheticFlags &= ~PropertySearchFlags::SEARCH_STATIC_DECL;
        syntheticFlags |= PropertySearchFlags::SEARCH_STATIC_METHOD;
    }
    return syntheticFlags;
}

void ETSObjectType::CollectInheritedOverloadSignatures(
    std::vector<Signature *> &signatures, const util::StringView &name, PropertySearchFlags flags,
    const std::vector<varbinder::LocalVariable *> &overloadVars) const
{
    auto methodFlags = ComputeOverloadMethodFlags(flags);
    auto declFlags = UpdateOverloadDeclarationSearchFlags(flags);

    std::vector<Signature *> sameNameSignatures;
    CollectPrecedingMethodsBeforeOverloadDecl(sameNameSignatures, name, methodFlags, declFlags);
    bool skipSameNameItem = !sameNameSignatures.empty();
    for (auto *sig : sameNameSignatures) {
        if (std::find(signatures.begin(), signatures.end(), sig) == signatures.end()) {
            signatures.emplace_back(sig);
        }
    }
    for (auto *overloadVar : overloadVars) {
        CollectSignaturesFromOverloadDeclaration(signatures, flags, overloadVar, skipSameNameItem);
    }
}

varbinder::LocalVariable *ETSObjectType::CreateSyntheticVarFromEverySignature(const util::StringView &name,
                                                                              PropertySearchFlags flags) const
{
    std::vector<Signature *> signatures;
    auto *overloadDeclaration = SearchFieldsDecls(name, UpdateOverloadDeclarationSearchFlags(flags));
    std::vector<varbinder::LocalVariable *> inheritedOverloadVars;
    if (overloadDeclaration == nullptr) {
        CollectInheritedOverloadDecls(inheritedOverloadVars, name, UpdateOverloadDeclarationSearchFlags(flags));
    }
    auto *inheritedDecl = inheritedOverloadVars.empty() ? nullptr : inheritedOverloadVars.front();
    auto *effectiveDecl = (overloadDeclaration != nullptr) ? overloadDeclaration : inheritedDecl;
    SignatureCollectContext sigCtx {GetRelation()->GetChecker()->AsETSChecker(), effectiveDecl, true};

    if (ETSChecker::IsVariableOverloadDeclaration(overloadDeclaration)) {
        CollectSignaturesFromOverloadDeclaration(signatures, flags, overloadDeclaration, false);
    } else if (inheritedDecl != nullptr) {
        CollectInheritedOverloadSignatures(signatures, name, flags, inheritedOverloadVars);
    } else {
        auto syntheticFlags = sigCtx.IsOverloadDeclarationCall() ? UpdateOverloadDeclarationSearchFlags(flags) : flags;
        CollectSignaturesForSyntheticType(signatures, name, syntheticFlags);
    }

    if (signatures.empty()) {
        return nullptr;
    }

    varbinder::LocalVariable *res = sigCtx.CreateSyntheticVar(allocator_);
    if (inheritedDecl != nullptr) {
        res->Reset(inheritedDecl->Declaration(), res->Flags());
    }
    ETSFunctionType *funcType = CreateMethodTypeForProp(name);
    ES2PANDA_ASSERT(funcType != nullptr);
    for (auto &s : signatures) {
        funcType->AddCallSignature(s);
    }
    ES2PANDA_ASSERT(res != nullptr);
    res->SetTsType(funcType);
    funcType->SetVariable(res);

    UpdateDeclarationForGetterSetter(res, funcType, flags);

    return res;
}

ETSFunctionType *ETSObjectType::CreateMethodTypeForProp(util::StringView name) const
{
    ES2PANDA_ASSERT(GetRelation() != nullptr);
    return GetRelation()->GetChecker()->AsETSChecker()->CreateETSMethodType(name, {{}, Allocator()->Adapter()});
}

bool ETSObjectType::ReplaceArgumentInSignature(std::vector<Signature *> &signatures, Signature *sigToInsert,
                                               TypeRelation *relation) const
{
    for (auto *&sigToReplace : signatures) {
        if (sigToReplace->ArgCount() != sigToInsert->ArgCount()) {
            continue;
        }
        if (relation->IsSupertypeOf(sigToInsert->Owner(), sigToReplace->Owner()) &&
            relation->SignatureIsSupertypeOf(sigToInsert, sigToReplace)) {
            // Already overridden by a subtype's signature
            return true;
        }
        if (relation->IsSupertypeOf(sigToReplace->Owner(), sigToInsert->Owner()) &&
            relation->SignatureIsSupertypeOf(sigToReplace, sigToInsert)) {
            sigToReplace = sigToInsert;
            return true;
        }
    }

    return false;
}

void ETSObjectType::AddSignatureFromFunction(std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                             ETSChecker *checker, varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->TsType()->IsETSFunctionType()) {
        return;
    }

    for (auto *it : found->TsType()->AsETSFunctionType()->CallSignatures()) {
        if (std::find(signatures.begin(), signatures.end(), it) != signatures.end()) {
            continue;
        }
        if (((flags & PropertySearchFlags::IGNORE_ABSTRACT) != 0) && it->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
            continue;
        }
        if (ReplaceArgumentInSignature(signatures, it, checker->Relation())) {
            continue;
        }
        signatures.emplace_back(it);
    }
}

void ETSObjectType::AddSignatureFromOverload(std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                             varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
        return;
    }

    CollectSignaturesFromOverloadDeclaration(signatures, flags, found, false);
}

void ETSObjectType::CollectSignaturesFromOverloadDeclaration(std::vector<Signature *> &signatures,
                                                             PropertySearchFlags flags,
                                                             varbinder::LocalVariable *overloadVar,
                                                             bool skipSameNameItem) const
{
    if (overloadVar == nullptr || !ETSChecker::IsVariableOverloadDeclaration(overloadVar) ||
        !overloadVar->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
        return;
    }

    auto *overloadDeclaration = overloadVar->Declaration()->Node()->AsOverloadDeclaration();
    if (overloadDeclaration->Id()->IsErrorPlaceHolder()) {
        return;
    }

    if (overloadDeclaration->IsConstructorOverloadDeclaration()) {
        AddSignatureFromConstructor(signatures, overloadVar);
        return;
    }

    auto methodFlags = ComputeOverloadMethodFlags(flags);
    std::vector<Signature *> methodSignatures;

    for (auto *method : overloadDeclaration->OverloadedList()) {
        methodSignatures.clear();
        util::StringView methodName =
            method->IsIdentifier() ? method->AsIdentifier()->Name() : method->AsTSQualifiedName()->Right()->Name();
        if (skipSameNameItem && methodName == overloadDeclaration->Name()) {
            continue;
        }

        CollectSignaturesForSyntheticType(methodSignatures, methodName, methodFlags);
        for (auto *sig : methodSignatures) {
            if (std::find(signatures.begin(), signatures.end(), sig) == signatures.end()) {
                signatures.emplace_back(sig);
            }
        }
    }
}

void ETSObjectType::AddSignatureFromConstructor(std::vector<Signature *> &signatures,
                                                varbinder::LocalVariable *found) const
{
    auto *overloadDeclaration = found->Declaration()->Node()->AsOverloadDeclaration();
    for (auto *method : overloadDeclaration->OverloadedList()) {
        util::StringView orderConstructorName = method->AsIdentifier()->Name();

        // Constructor will lowering to multiple Constructor if have rest parameters or optional parameters.
        // Need to modify RestTupleConstructionPhase.
        std::vector<Signature *> matches;
        std::copy_if(
            constructSignatures_.begin(), constructSignatures_.end(), std::back_inserter(matches),
            [orderConstructorName](Signature *sig) { return sig->Function()->Id()->Name() == orderConstructorName; });

        if (!matches.empty()) {
            std::copy(matches.begin(), matches.end(), std::back_inserter(signatures));
        }
    }
}

varbinder::LocalVariable *ETSObjectType::CollectSignaturesForSyntheticType(std::vector<Signature *> &signatures,
                                                                           const util::StringView &name,
                                                                           PropertySearchFlags flags) const
{
    auto *checker = GetRelation()->GetChecker()->AsETSChecker();

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        auto *found = GetOwnProperty<PropertyType::STATIC_METHOD>(name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        auto *found = GetOwnProperty<PropertyType::INSTANCE_METHOD>(name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0) {
        auto *found = GetOwnProperty<PropertyType::STATIC_DECL>(name);
        AddSignatureFromOverload(signatures, flags, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0) {
        auto *found = GetOwnProperty<PropertyType::INSTANCE_DECL>(name);
        AddSignatureFromOverload(signatures, flags, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_METHOD) == 0 && (flags & PropertySearchFlags::SEARCH_DECL) == 0) {
        return nullptr;
    }

    if (superType_ != nullptr && ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0)) {
        superType_->CollectSignaturesForSyntheticType(signatures, name, flags);
    }

    if ((flags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        for (auto *interface : Interfaces()) {
            interface->CollectSignaturesForSyntheticType(signatures, name, flags);
        }
    }

    return nullptr;
}

void ETSObjectType::ForEachAllOwnProperties(const PropertyTraverser &cb) const
{
    EnsurePropertiesInstantiated();
    for (size_t i = 0; i < static_cast<size_t>(PropertyType::COUNT); ++i) {
        if (properties_[i] != nullptr) {
            PropertyMap &map = *properties_[i];
            for (const auto &[_, prop] : map) {
                (void)_;
                cb(prop);
            }
        }
    }
}

void ETSObjectType::ForEachAllNonOwnProperties(const PropertyTraverser &cb) const
{
    if (superType_ != nullptr) {
        superType_->IterateProperties(cb);
    }

    EnsureInterfacesInitialized();
    for (const auto *interface : *interfaces_) {
        interface->IterateProperties(cb);
    }
}

std::vector<varbinder::LocalVariable *> ETSObjectType::GetAllProperties() const
{
    std::vector<varbinder::LocalVariable *> allProperties;
    for (const auto &[_, prop] : InstanceFields()) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticFields()) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : InstanceMethods()) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticMethods()) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : InstanceDecls()) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticDecls()) {
        (void)_;
        allProperties.push_back(prop);
    }

    return allProperties;
}

std::vector<varbinder::LocalVariable *> ETSObjectType::Overloads() const
{
    std::vector<varbinder::LocalVariable *> methods;
    for (const auto &[_, prop] : InstanceMethods()) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            methods.push_back(prop);
        }
    }

    for (const auto &[_, prop] : StaticMethods()) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            methods.push_back(prop);
        }
    }

    return methods;
}

std::vector<varbinder::LocalVariable *> ETSObjectType::Methods() const
{
    std::vector<varbinder::LocalVariable *> methods;
    for (const auto &[_, prop] : InstanceMethods()) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            continue;
        }
        methods.push_back(prop);
    }

    for (const auto &[_, prop] : StaticMethods()) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            continue;
        }
        methods.push_back(prop);
    }

    return methods;
}

std::vector<varbinder::LocalVariable *> ETSObjectType::Fields() const
{
    std::vector<varbinder::LocalVariable *> fields;
    for (const auto &[_, prop] : InstanceFields()) {
        (void)_;
        fields.push_back(prop);
    }

    for (const auto &[_, prop] : StaticFields()) {
        (void)_;
        fields.push_back(prop);
    }

    return fields;
}

std::vector<const varbinder::LocalVariable *> ETSObjectType::ForeignProperties() const
{
    std::vector<const varbinder::LocalVariable *> foreignProps;

    // spec 9.3: all names in static and, separately, non-static class declaration scopes must be unique.
    std::unordered_set<util::StringView> ownInstanceProps;
    std::unordered_set<util::StringView> ownStaticProps;

    EnsurePropertiesInstantiated();
    ownInstanceProps.reserve(static_cast<size_t>(PropertyType::COUNT));
    ownStaticProps.reserve(static_cast<size_t>(PropertyType::COUNT));

    ForEachAllOwnProperties([&](const varbinder::LocalVariable *prop) {
        if (prop->HasFlag(varbinder::VariableFlags::STATIC)) {
            ownStaticProps.insert(prop->Name());
        } else {
            ownInstanceProps.insert(prop->Name());
        }
    });
    ForEachAllNonOwnProperties([&](const varbinder::LocalVariable *var) {
        if (var->HasFlag(varbinder::VariableFlags::STATIC)) {
            if (ownStaticProps.find(var->Name()) == ownStaticProps.end()) {
                foreignProps.push_back(var);
            }
        } else {
            if (ownInstanceProps.find(var->Name()) == ownInstanceProps.end()) {
                foreignProps.push_back(var);
            }
        }
    });

    return foreignProps;
}

void ETSObjectType::ToString(std::stringstream &ss, bool precise) const
{
    if (IsPartial()) {
        ss << "Partial" << compiler::Signatures::GENERIC_BEGIN;
        ss << util::NameMangler::GetInstance()->GetOriginalClassNameFromPartial(name_.Mutf8());
        ss << compiler::Signatures::GENERIC_END;
        return;
    }

    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "Readonly" << compiler::Signatures::GENERIC_BEGIN;
    }
    if (HasObjectFlag(ETSObjectFlags::REQUIRED)) {
        ss << "Required" << compiler::Signatures::GENERIC_BEGIN;
    }

    ss << (precise ? internalName_ : name_);

    if (!typeArguments_.empty()) {
        ss << compiler::Signatures::GENERIC_BEGIN;
        for (auto arg = typeArguments_.cbegin(); arg != typeArguments_.cend(); ++arg) {
            (*arg)->ToString(ss, precise);

            if (next(arg) != typeArguments_.cend()) {
                ss << lexer::TokenToString(lexer::TokenType::PUNCTUATOR_COMMA);
            }
        }
        ss << compiler::Signatures::GENERIC_END;
    }

    if (HasObjectFlag(ETSObjectFlags::REQUIRED)) {
        ss << compiler::Signatures::GENERIC_END;
    }
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << compiler::Signatures::GENERIC_END;
    }
}

void ETSObjectType::SubstitutePartialTypes(TypeRelation *relation, Type *other)
{
    ES2PANDA_ASSERT(IsPartial());

    if ((baseType_->IsGeneric() || baseType_->IsETSTypeParameter()) && effectiveSubstitution_ != nullptr) {
        auto subst = ETSChecker::ArenaSubstitutionToSubstitution(effectiveSubstitution_);
        if (auto *newBaseType = baseType_->Substitute(relation, &subst);
            newBaseType->IsETSObjectType() && !relation->IsIdenticalTo(newBaseType, this) &&
            !relation->IsIdenticalTo(newBaseType, baseType_)) {
            baseType_ = newBaseType->AsETSObjectType();
        }
    }

    if (other->IsETSObjectType() && other->AsETSObjectType()->IsPartial()) {
        auto *otherPartial = other->AsETSObjectType();
        if (otherPartial->baseType_ != nullptr &&
            (otherPartial->baseType_->IsGeneric() || otherPartial->baseType_->IsETSTypeParameter()) &&
            otherPartial->effectiveSubstitution_ != nullptr) {
            auto subst = ETSChecker::ArenaSubstitutionToSubstitution(otherPartial->effectiveSubstitution_);
            if (auto *newBaseType = otherPartial->baseType_->Substitute(relation, &subst);
                newBaseType->IsETSObjectType() && !relation->IsIdenticalTo(newBaseType, otherPartial->baseType_)) {
                otherPartial->baseType_ = newBaseType->AsETSObjectType();
            }
        }
    }
    relation->Result(false);  // this function spoils the relation
}

void ETSObjectType::IdenticalUptoTypeArguments(TypeRelation *relation, Type *other)
{
    relation->Result(false);
    if (!other->IsETSObjectType() || !CheckIdenticalFlags(other->AsETSObjectType())) {
        return;
    }

    if (IsPartial()) {
        SubstitutePartialTypes(relation, other);
    }

    // NOTE: (DZ) only both Partial types can be compatible.
    if (static_cast<bool>(static_cast<std::byte>(IsPartial()) ^
                          static_cast<std::byte>(other->AsETSObjectType()->IsPartial()))) {
        return;
    }

    auto *thisBase = GetOriginalBaseType();
    auto *otherBase = other->AsETSObjectType()->GetOriginalBaseType();
    if (thisBase->Variable()->Declaration()->Node() != otherBase->Variable()->Declaration()->Node()) {
        return;
    }

    if ((relation->IgnoreTypeParameters() && !HasObjectFlag(ETSObjectFlags::FUNCTIONAL)) || (this == other)) {
        relation->Result(true);
        return;
    }

    auto const sourceTypeArguments = other->AsETSObjectType()->TypeArguments();
    if (typeArguments_.empty() != sourceTypeArguments.empty()) {
        return;
    }

    relation->Result(true);
}

void ETSObjectType::Identical(TypeRelation *relation, Type *other)
{
    IdenticalUptoTypeArguments(relation, other);

    if (!relation->IsTrue() || !HasTypeFlag(TypeFlag::GENERIC) || !other->IsETSObjectType()) {
        return;
    }

    if (HasTypeFlag(TypeFlag::READONLY) != other->HasTypeFlag(TypeFlag::READONLY)) {
        relation->Result(false);
        return;
    }

    if (relation->IgnoreTypeParameters()) {
        return;
    }

    auto const otherTypeArguments = other->AsETSObjectType()->TypeArguments();

    auto const argsNumber = typeArguments_.size();
    if (argsNumber != otherTypeArguments.size()) {
        relation->Result(false);
        return;
    }

    for (size_t idx = 0U; idx < argsNumber; ++idx) {
        // Skip checking for wildcard types, because '* != *' but 'C<*> == C<*>'
        if (typeArguments_[idx]->IsETSWildcardType() && otherTypeArguments[idx]->IsETSWildcardType()) {
            continue;
        }
        if (!relation->IsIdenticalTo(typeArguments_[idx], otherTypeArguments[idx])) {
            return;
        }
    }

    relation->Result(true);
}

bool ETSObjectType::CheckIdenticalFlags(ETSObjectType *other) const
{
    constexpr auto FLAGS_TO_REMOVE = ETSObjectFlags::INCOMPLETE_INSTANTIATION |
                                     ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY | ETSObjectFlags::EXTENSION_FUNCTION;

    auto cleanedTargetFlags = other->ObjectFlags();
    cleanedTargetFlags &= ~FLAGS_TO_REMOVE;

    auto cleanedSelfFlags = ObjectFlags();
    cleanedSelfFlags &= ~FLAGS_TO_REMOVE;

    return cleanedSelfFlags == cleanedTargetFlags;
}

bool ETSObjectType::AssignmentSource(TypeRelation *const relation, [[maybe_unused]] Type *const target)
{
    // NOTE: do not modify, to be implied by the relation
    return relation->IsSupertypeOf(target, this);
}

bool ETSObjectType::IsBoxedPrimitive() const
{
    if (this->IsETSEnumType()) {
        return false;
    }

    return this->IsETSUnboxableObject();
}

void ETSObjectType::AssignmentTarget(TypeRelation *const relation, Type *source)
{
    // NOTE: do not modify, to be implied by the relation
    relation->IsSupertypeOf(this, source);
}

ETSFunctionType *ETSObjectType::GetFunctionalInterfaceInvokeType() const
{
    ES2PANDA_ASSERT(HasObjectFlag(ETSObjectFlags::FUNCTIONAL));
    auto checker = GetRelation()->GetChecker()->AsETSChecker();

    // NOTE(vpukhov): this is still better than to retain any "functional" state in ETSObjectType
    auto [foundArity, hasRest] = [this, checker]() {
        auto baseType = GetConstOriginalBaseType();
        for (size_t arity = 0; arity <= checker->GlobalBuiltinFunctionTypeVariadicThreshold(); ++arity) {
            if (auto itf = checker->GlobalBuiltinFunctionType(arity, false); itf == baseType) {
                return std::make_pair(arity, false);
            }
            if (auto itf = checker->GlobalBuiltinFunctionType(arity, true); itf == baseType) {
                return std::make_pair(arity, true);
            }
        }
        ES2PANDA_UNREACHABLE();
    }();

    std::string invokeName = checker->FunctionalInterfaceInvokeName(foundArity, hasRest);
    auto *invoke = GetProperty(util::StringView(invokeName),
                               PropertySearchFlags::SEARCH_INSTANCE_METHOD | PropertySearchFlags::SEARCH_IN_INTERFACES |
                                   PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION);
    ES2PANDA_ASSERT(invoke != nullptr && invoke->TsType() != nullptr && invoke->TsType()->IsETSFunctionType());
    return invoke->TsType()->AsETSFunctionType();
}

bool ETSObjectType::CastWidening(TypeRelation *const relation, Type *const target, TypeFlag unboxFlags,
                                 TypeFlag wideningFlags)
{
    if (target->HasTypeFlag(unboxFlags)) {
        conversion::Unboxing(relation, this);
        return true;
    }
    if (target->HasTypeFlag(wideningFlags)) {
        conversion::UnboxingWideningPrimitive(relation, this, target);
        return true;
    }
    return false;
}

bool ETSObjectType::TryCastByte(TypeRelation *const relation, Type *const target)
{
    if (target->HasTypeFlag(TypeFlag::BYTE)) {
        conversion::Unboxing(relation, this);
        return true;
    }
    if (target->HasTypeFlag(TypeFlag::SHORT | TypeFlag::INT | TypeFlag::LONG | TypeFlag::FLOAT | TypeFlag::DOUBLE)) {
        conversion::UnboxingWideningPrimitive(relation, this, target);
        return true;
    }
    if (target->HasTypeFlag(TypeFlag::CHAR)) {
        conversion::UnboxingWideningPrimitive(relation, this, target);
        return true;
    }
    return false;
}

bool ETSObjectType::TryCastIntegral(TypeRelation *const relation, Type *const target)
{
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_BYTE) && TryCastByte(relation, target)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_SHORT) &&
        CastWidening(relation, target, TypeFlag::SHORT,
                     TypeFlag::INT | TypeFlag::LONG | TypeFlag::FLOAT | TypeFlag::DOUBLE)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_CHAR) &&
        CastWidening(relation, target, TypeFlag::CHAR,
                     TypeFlag::SHORT | TypeFlag::INT | TypeFlag::LONG | TypeFlag::FLOAT | TypeFlag::DOUBLE)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_INT) &&
        CastWidening(relation, target, TypeFlag::INT, TypeFlag::LONG | TypeFlag::FLOAT | TypeFlag::DOUBLE)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_LONG) &&
        CastWidening(relation, target, TypeFlag::LONG, TypeFlag::FLOAT | TypeFlag::DOUBLE)) {
        return true;
    }
    return false;
}

bool ETSObjectType::TryCastFloating(TypeRelation *const relation, Type *const target)
{
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_FLOAT) &&
        CastWidening(relation, target, TypeFlag::FLOAT, TypeFlag::DOUBLE)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_DOUBLE) &&
        CastWidening(relation, target, TypeFlag::DOUBLE, TypeFlag::NONE)) {
        return true;
    }
    return false;
}

bool ETSObjectType::TryCastUnboxable(TypeRelation *const relation, Type *const target)
{
    if (target->HasTypeFlag(TypeFlag::ETS_OBJECT)) {
        if (!target->IsETSUnboxableObject()) {
            conversion::WideningReference(relation, this, target->AsETSObjectType());
            return true;
        }
        auto unboxedTarget = relation->GetChecker()->AsETSChecker()->MaybeUnboxInRelation(target);
        CastNumericObject(relation, unboxedTarget);
        if (relation->IsTrue()) {
            conversion::Boxing(relation, unboxedTarget);
            return true;
        }
        conversion::WideningReference(relation, this, target->AsETSObjectType());
        return true;
    }

    if (target->IsETSEnumType()) {
        auto unboxedThis = relation->GetChecker()->AsETSChecker()->MaybeUnboxInRelation(this);
        return relation->IsCastableTo(unboxedThis, target);
    }

    conversion::Forbidden(relation);
    return true;
}

bool ETSObjectType::CastNumericObject(TypeRelation *const relation, Type *const target)
{
    if (!target->IsETSPrimitiveType()) {
        return false;
    }
    if (relation->IsIdenticalTo(this, target)) {
        return true;
    }
    if (TryCastIntegral(relation, target)) {
        return true;
    }
    if (TryCastFloating(relation, target)) {
        return true;
    }
    if (this->HasObjectFlag(ETSObjectFlags::BUILTIN_BOOLEAN) && target->HasTypeFlag(TypeFlag::ETS_BOOLEAN)) {
        conversion::Unboxing(relation, this);
        return true;
    }
    if (this->IsETSUnboxableObject()) {
        return TryCastUnboxable(relation, target);
    }
    return false;
}

void ETSObjectType::Cast(TypeRelation *const relation, Type *const target)
{
    conversion::Forbidden(relation);
    conversion::Identity(relation, this, target);
    if (relation->IsTrue()) {
        return;
    }

    //  Lambda to avoid extra nesting level
    auto const checkGenericCast = [this, relation](ETSObjectType *objectType) {
        {
            SavedTypeRelationFlagsContext const savedFlags(relation, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
            //   Don't use relation->IsIdenticalTo(this, target) because possible caching doesn't
            //   take into account 'TypeRelationFlag::IGNORE_TYPE_PARAMETERS' flag usage.
            Identical(relation, objectType);
        }

        if (!relation->IsTrue()) {
            return;
        }

        auto *checker = relation->GetChecker()->AsETSChecker();
        for (std::size_t i = 0U; i < TypeArguments().size(); ++i) {
            auto *sourceTypeArgument = checker->GetApparentType(TypeArguments()[i]);
            auto *targetTypeArgument = checker->GetApparentType(objectType->TypeArguments()[i]);
            if (!relation->IsCastableTo(sourceTypeArgument, targetTypeArgument)) {
                break;
            }
        }
    };

    //  #16485: Probably temporary solution for generic bridges realization. Allows casting of generic classes
    //          in the form C<T> as C<U> (where U extends T) or C<T> as D (where D extends C<U>)
    if ((relation->GetChecker()->Context().Status() & CheckerStatus::IN_BRIDGE_TEST) != 0U) {
        SavedTypeRelationFlagsContext const savedFlags(relation, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
        relation->IsSupertypeOf(this, target);
    } else if (target->IsETSObjectType()) {
        auto *objectType = target->AsETSObjectType();
        if (conversion::WideningReference(relation, this, objectType); relation->IsTrue()) {
        } else if (conversion::NarrowingReference(relation, this, objectType); relation->IsTrue()) {
        } else if (IsGeneric()) {
            checkGenericCast(objectType);
        }
    } else if (target->HasTypeFlag(TypeFlag::ETS_ARRAY)) {
        conversion::NarrowingReference(relation, this, target->AsETSArrayType());
    } else if (target->HasTypeFlag(TypeFlag::ETS_TUPLE)) {
        conversion::NarrowingReference(relation, this, target->AsETSTupleType());
    } else if (target->IsETSPrimitiveType()) {
        CastNumericObject(relation, target);
    }
}

void ETSObjectType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    relation->Result(false);
    auto const checker = relation->GetChecker()->AsETSChecker();

    if (source->HasTypeFlag(TypeFlag::READONLY) && !IsGlobalETSObjectType()) {
        relation->Result(false);
        return;
    }
    if (IsPartial()) {
        source->IsETSObjectType() && source->AsETSObjectType()->IsPartial() &&
            relation->IsSupertypeOf(GetBaseType(), source->AsETSObjectType()->GetBaseType());
        return;
    }
    if (!source->IsETSObjectType()) {
        return;
    }

    auto const sourceObj = source->AsETSObjectType();
    if (IsGradual() != sourceObj->IsGradual()) {
        relation->Result(false);
        return;
    }
    // #23072 - superType_ of the current object is not intialized in recursive generics
    // NOTE(dslynko, #32028): JSValue should not be ETSObjectType
    if (GetConstOriginalBaseType() == checker->GlobalETSAnyType()) {  // Fastpath, all objects are subtypes of Any
        relation->Result(true);
        return;
    }
    if (sourceObj->HasObjectFlag(ETSObjectFlags::CLASS | ETSObjectFlags::INTERFACE)) {
        IdenticalUptoTypeArguments(relation, sourceObj);
        if (relation->IsTrue() && HasTypeFlag(TypeFlag::GENERIC) && !relation->IgnoreTypeParameters()) {
            IsGenericSupertypeOf(relation, sourceObj);
        }
        if (relation->IsTrue()) {
            return;
        }
    }
}

void ETSObjectType::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    if (target->IsETSObjectType()) {
        EnsureTransitiveSupertypesInitialized();
        auto &transitives = *transitiveSupertypes_;

        if (transitives.find(target->AsETSObjectType()->GetOriginalBaseType()) == transitives.end()) {
            relation->Result(false);
            return;
        }
    }

    if (auto super = SuperType(); super != nullptr) {
        if (relation->IsSupertypeOf(target, super)) {
            return;
        }
    }
    for (auto super : Interfaces()) {
        if (relation->IsSupertypeOf(target, super)) {
            return;
        }
    }
}

void ETSObjectType::IsGenericSupertypeOf(TypeRelation *relation, ETSObjectType *source)
{
    ES2PANDA_ASSERT(HasTypeFlag(TypeFlag::GENERIC));

    auto const &sourceTypeArguments = source->TypeArguments();
    auto const typeArgumentsNumber = typeArguments_.size();
    if (typeArgumentsNumber > sourceTypeArguments.size()) {
        relation->Result(false);
        return;
    }

    ES2PANDA_ASSERT(declNode_ == source->GetDeclNode());

    auto *typeParamsDecl = GetTypeParams();
    ES2PANDA_ASSERT(typeParamsDecl != nullptr || typeArguments_.empty());

    if (typeParamsDecl == nullptr) {
        return;
    }

    auto &typeParams = typeParamsDecl->Params();
    ES2PANDA_ASSERT(typeParams.size() == typeArgumentsNumber);

    for (size_t idx = 0U; idx < typeArgumentsNumber; ++idx) {
        auto *typeArg = typeArguments_[idx];
        auto *sourceTypeArg = sourceTypeArguments[idx];
        auto *typeParam = typeParams[idx];

        relation->Result(false);

        if (typeParam->IsOut()) {
            relation->IsSupertypeOf(typeArg, sourceTypeArg);
        } else if (typeParam->IsIn()) {
            relation->IsSupertypeOf(sourceTypeArg, typeArg);
        } else {
            relation->IsIdenticalTo(typeArg, sourceTypeArg);
        }

        if (!relation->IsTrue()) {
            return;
        }
    }

    relation->Result(true);
}

Type *ETSObjectType::AsSuper(Checker *checker, varbinder::Variable *sourceVar)
{
    if (sourceVar == nullptr) {
        return nullptr;
    }

    if (variable_ == sourceVar) {
        return this;
    }

    if (HasObjectFlag(ETSObjectFlags::INTERFACE)) {
        Type *res = nullptr;
        for (auto *const it : checker->AsETSChecker()->GetInterfaces(this)) {
            res = it->AsSuper(checker, sourceVar);
            if (res != nullptr) {
                return res;
            }
        }
        return checker->GetGlobalTypesHolder()->GlobalETSObjectType()->AsSuper(checker, sourceVar);
    }

    Type *const superType = checker->AsETSChecker()->GetSuperType(this);

    if (superType == nullptr) {
        return nullptr;
    }

    if (!superType->IsETSObjectType()) {
        return nullptr;
    }

    if (ETSObjectType *const superObj = superType->AsETSObjectType(); superObj->HasObjectFlag(ETSObjectFlags::CLASS)) {
        Type *const res = superObj->AsSuper(checker, sourceVar);
        if (res != nullptr) {
            return res;
        }
    }

    if (sourceVar->TsType()->IsETSObjectType() &&
        sourceVar->TsType()->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::INTERFACE)) {
        for (auto *const it : checker->AsETSChecker()->GetInterfaces(this)) {
            Type *const res = it->AsSuper(checker, sourceVar);
            if (res != nullptr) {
                return res;
            }
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ETSObjectType::CopyProperty(varbinder::LocalVariable *prop, ArenaAllocator *allocator,
                                                      TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto *const copiedProp = prop->Copy(allocator, prop->Declaration());
    auto *const copiedPropType = ETSChecker::TryToInstantiate(
        relation->GetChecker()->AsETSChecker()->GetTypeOfVariable(prop), allocator, relation, globalTypes);
    // NOTE: don't change type variable if it differs from copying one!
    if (copiedPropType->Variable() == prop) {
        copiedPropType->SetVariable(copiedProp);
    }
    ES2PANDA_ASSERT(copiedProp != nullptr);
    copiedProp->SetTsType(copiedPropType);
    return copiedProp;
}

Type *ETSObjectType::Instantiate(ArenaAllocator *const allocator, TypeRelation *const relation,
                                 GlobalTypesHolder *const globalTypes)
{
    EnsurePropertiesInstantiated();

    auto *const checker = relation->GetChecker()->AsETSChecker();
    std::lock_guard guard {*checker->Mutex()};
    auto *const base = GetOriginalBaseType();

    if (!relation->IsAtTypeDepthLimit(base)) {
        return this;
    }

    relation->IncreaseTypeRecursionCount(base);

    auto *const copiedType = checker->CreateETSObjectType(declNode_, flags_);
    copiedType->SetRelation(relation);

    ES2PANDA_ASSERT(copiedType->internalName_ == internalName_);
    ES2PANDA_ASSERT(copiedType->name_ == name_);
    ES2PANDA_ASSERT(copiedType != nullptr);

    copiedType->typeFlags_ = typeFlags_;
    copiedType->RemoveObjectFlag(ETSObjectFlags::INCOMPLETE_INSTANTIATION | ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY);

    copiedType->SetVariable(variable_);
    copiedType->SetSuperType(superType_);
    copiedType->SetBaseType(this);
    copiedType->SetEnclosingType(enclosingType_);

    if (interfaces_ != nullptr && !interfaces_->empty()) {
        for (auto *const it : *interfaces_) {
            copiedType->AddInterface(it);
        }
    }

    if (reExports_ != nullptr && !reExports_->empty()) {
        for (auto *const it : *reExports_) {
            copiedType->AddReExports(it);
        }
    }

    if (reExportAlias_ != nullptr && !reExportAlias_->empty()) {
        for (auto const &item : *reExportAlias_) {
            copiedType->AddReExportAlias(item.first, item.second);
        }
    }

    if (!typeArguments_.empty()) {
        for (auto *const typeArgument : typeArguments_) {
            copiedType->typeArguments_.emplace_back(typeArgument->Instantiate(allocator, relation, globalTypes));
        }
    }
    copiedType->effectiveSubstitution_ = effectiveSubstitution_;

    relation->DecreaseTypeRecursionCount(base);

    return copiedType;
}

static Type *SubstituteVariableType(TypeRelation *relation, const Substitution *substitution, Type *const varType)
{
    auto *substitutedType = varType->Substitute(relation, substitution);

    if (varType->HasTypeFlag(TypeFlag::ETS_REQUIRED_TYPE_PARAMETER)) {
        substitutedType = relation->GetChecker()->AsETSChecker()->HandleRequiredType(substitutedType);
    }

    return substitutedType;
}

static varbinder::LocalVariable *CopyPropertyWithTypeArguments(varbinder::LocalVariable *prop, TypeRelation *relation,
                                                               const Substitution *substitution)
{
    auto *const checker = relation->GetChecker()->AsETSChecker();
    auto *const varType = ETSChecker::IsVariableGetterSetter(prop) ? prop->TsType() : checker->GetTypeOfVariable(prop);
    auto *const copiedPropType = SubstituteVariableType(relation, substitution, varType);
    auto *const copiedProp = prop->Copy(checker->Allocator(), prop->Declaration());
    // NOTE: some situation copiedPropType we get here are types cached in Checker,
    // uncontrolled SetVariable will pollute the cache.
    if (copiedPropType->Variable() == prop || copiedPropType->Variable() == nullptr) {
        copiedPropType->SetVariable(copiedProp);
    }
    ES2PANDA_ASSERT(copiedProp != nullptr);
    copiedProp->SetTsType(copiedPropType);
    return copiedProp;
}

ETSObjectType const *ETSObjectType::GetConstOriginalBaseType() const noexcept
{
    if (auto *baseIter = GetBaseType(); baseIter != nullptr) {
        auto *baseIterNext = baseIter->GetBaseType();
        while (baseIterNext != nullptr && baseIterNext != baseIter) {
            baseIter = baseIterNext;
            baseIterNext = baseIter->GetBaseType();
        }
        return baseIter;
    }
    return this;
}

bool ETSObjectType::SubstituteTypeArgs(TypeRelation *const relation, std::vector<Type *> &newTypeArgs,
                                       const Substitution *const substitution)
{
    bool anyChange = false;
    newTypeArgs.reserve(typeArguments_.size());

    for (auto *const arg : typeArguments_) {
        auto *const newArg = arg->Substitute(relation, substitution);
        newTypeArgs.push_back(newArg);
        anyChange = anyChange || (newArg != arg);
    }

    return anyChange;
}

static ArenaSubstitution *ComputeEffectiveSubstitution(TypeRelation *const relation,
                                                       const ArenaVector<Type *> &baseTypeParams,
                                                       ArenaVector<Type *> &newTypeArgs)
{
    ES2PANDA_ASSERT(baseTypeParams.size() == newTypeArgs.size());
    auto *const checker = relation->GetChecker()->AsETSChecker();
    auto *effectiveSubstitution = checker->NewArenaSubstitution();

    for (size_t ix = 0; ix < baseTypeParams.size(); ix++) {
        checker->EmplaceSubstituted(effectiveSubstitution, baseTypeParams[ix]->AsETSTypeParameter(), newTypeArgs[ix]);
    }

    return effectiveSubstitution;
}

void ETSObjectType::SetCopiedTypeProperties(TypeRelation *const relation, ETSObjectType *const copiedType,
                                            std::vector<Type *> &&newTypeArgs, ETSObjectType *base)
{
    ES2PANDA_ASSERT(copiedType != nullptr);
    copiedType->typeFlags_ = typeFlags_;
    copiedType->RemoveObjectFlag(ETSObjectFlags::INCOMPLETE_INSTANTIATION | ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY);
    copiedType->SetVariable(variable_);

    // #25295 Need to do some refactor on baseType for partial
    if (IsPartial() && HasObjectFlag(ETSObjectFlags::INTERFACE)) {
        copiedType->SetBaseType(this);
    } else {
        copiedType->SetBaseType(base);
    }

    auto typeArgs = ArenaVector<Type *>(relation->Allocator()->Adapter());
    for (auto *const type : newTypeArgs) {
        typeArgs.emplace_back(type);
    }

    auto const &baseTypeParams = base->TypeArguments();
    copiedType->effectiveSubstitution_ = ComputeEffectiveSubstitution(relation, baseTypeParams, typeArgs);

    copiedType->SetTypeArguments(std::move(typeArgs));
    ES2PANDA_ASSERT(relation);
    copiedType->relation_ = relation;
}

static std::string GetHashFromTArgs(std::vector<Type *> &targs, const bool isReadonly, const bool extensionFuncFlag)
{
    std::stringstream ss;
    if (extensionFuncFlag) {
        ss << "@efn";
    }
    if (isReadonly) {
        ss << "@rdo";
    }
    for (auto t : targs) {
        ss << ":" << t;
    }
    return ss.str();
}

// #22951: remove isExtensionFunctionType flag
ETSObjectType *ETSObjectType::Substitute(TypeRelation *relation, const Substitution *substitution, bool cache,
                                         bool isExtensionFunctionType)
{
    relation = relation_;
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *const base = GetOriginalBaseType();

    std::vector<Type *> newTypeArgs {};
    const bool anyChange = SubstituteTypeArgs(relation, newTypeArgs, substitution);
    // Lambda types can capture type params in their bodies, normal classes cannot.
    // NOTE: gogabr. determine precise conditions where we do not need to copy.
    // Perhaps keep track of captured type parameters for each type.
    if (!anyChange && !HasObjectFlag(ETSObjectFlags::FUNCTIONAL)) {
        return this;
    }

    auto checker = relation->GetChecker()->AsETSChecker();

    auto const cacheSource = UNLIKELY(IsPartial()) ? this : GetOriginalBaseType();
    auto hash = GetHashFromTArgs(newTypeArgs, HasTypeFlag(TypeFlag::READONLY), isExtensionFunctionType);
    if (cache) {
        if (auto *inst = cacheSource->GetTypeInstantiation(checker, hash); inst != nullptr) {
            return inst;
        }
    }

    if (!relation->IsAtTypeDepthLimit(base)) {
        return this;
    }
    relation->IncreaseTypeRecursionCount(base);

    auto const copiedType = checker->CreateETSObjectType(declNode_, flags_, {{Allocator(), GetRelation()}});
    SetCopiedTypeProperties(relation, copiedType, std::move(newTypeArgs), base);
    if (isExtensionFunctionType) {
        copiedType->AddObjectFlag(checker::ETSObjectFlags::EXTENSION_FUNCTION);
    }

    if (cache) {
        ES2PANDA_ASSERT(copiedType->GetRelation());
        cacheSource->InsertTypeInstantiation(checker, hash, copiedType);
    }

    if (superType_ != nullptr) {
        copiedType->SetSuperType(superType_->Substitute(relation, substitution)->AsETSObjectType());
    }
    EnsureInterfacesInitialized();
    for (auto *itf : *interfaces_) {
        auto *newItf = itf->Substitute(relation, substitution)->AsETSObjectType();
        copiedType->AddInterface(newItf);
    }

    relation->DecreaseTypeRecursionCount(base);

    return copiedType;
}

ETSObjectType *ETSObjectType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    return Substitute(relation, substitution, true);
}

ETSObjectType *ETSObjectType::SubstituteArguments(TypeRelation *relation, ArenaVector<Type *> const &arguments)
{
    if (arguments.empty()) {
        return this;
    }

    auto substitution = Substitution {};

    ES2PANDA_ASSERT(baseType_ == nullptr);
    ES2PANDA_ASSERT(typeArguments_.size() == arguments.size());

    for (size_t ix = 0; ix < typeArguments_.size(); ix++) {
        ES2PANDA_ASSERT(!arguments[ix]->IsETSPrimitiveType());
        substitution.emplace(typeArguments_[ix]->AsETSTypeParameter(), arguments[ix]);
    }

    return Substitute(relation, &substitution);
}

void ETSObjectType::CheckAndInstantiateProperties() const
{
    auto *checker = relation_->GetChecker()->AsETSChecker();
    auto *declNode = GetDeclNode();
    if (HasObjectFlag(ETSObjectFlags::BUILTIN_TYPE) && declNode == nullptr) {
        declNode = SuperType()->GetDeclNode();
    }
    if (declNode == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    TypeStackElement tse {checker, this, {{diagnostic::CIRCULAR_DEPENDENCY, {this->Name()}}}, declNode->Start()};
    if (tse.HasTypeError()) {
        return;
    }
    InstantiateProperties();
}

template <typename MapFn>
void ETSObjectType::CopyPropertyGroup(PropertyType type, MapFn &&mapFn, const Substitution &subst) const
{
    auto &srcMap = (baseType_->*mapFn)();
    for (auto const &[_, prop] : srcMap) {
        (void)_;
        auto *copied = CopyPropertyWithTypeArguments(prop, relation_, &subst);
        EnsurePropertyMapInitialized(type);
        properties_[static_cast<size_t>(type)]->emplace(prop->Name(), copied);
    }
}

void ETSObjectType::InstantiateProperties() const
{
    ES2PANDA_ASSERT(relation_ != nullptr);
    auto *checker = relation_->GetChecker()->AsETSChecker();

    if (baseType_ == nullptr || baseType_ == this) {
        checker->ResolveDeclaredMembersOfObject(this);
        return;
    }

    ES2PANDA_ASSERT(!propertiesInstantiated_);
    declNode_->Check(checker);

    auto subst = effectiveSubstitution_ == nullptr
                     ? Substitution {}
                     : ETSChecker::ArenaSubstitutionToSubstitution(effectiveSubstitution_);

    for (auto *const it : baseType_->ConstructSignatures()) {
        auto *newSig = it->Substitute(relation_, &subst);
        constructSignatures_.push_back(newSig);
    }

    CopyPropertyGroup(PropertyType::INSTANCE_FIELD, &ETSObjectType::InstanceFields, subst);
    CopyPropertyGroup(PropertyType::STATIC_FIELD, &ETSObjectType::StaticFields, subst);
    CopyPropertyGroup(PropertyType::INSTANCE_METHOD, &ETSObjectType::InstanceMethods, subst);
    CopyPropertyGroup(PropertyType::STATIC_METHOD, &ETSObjectType::StaticMethods, subst);
    CopyPropertyGroup(PropertyType::INSTANCE_DECL, &ETSObjectType::InstanceDecls, subst);
    CopyPropertyGroup(PropertyType::STATIC_DECL, &ETSObjectType::StaticDecls, subst);
}

std::string ETSObjectType::NameToDescriptor(util::StringView name)
{
    auto desc = std::string(compiler::Signatures::CLASS_REF_BEGIN)
                    .append(name.Utf8())
                    .append(std::string(compiler::Signatures::MANGLE_SEPARATOR));
    std::replace(desc.begin(), desc.end(), *compiler::Signatures::METHOD_SEPARATOR.begin(),
                 *compiler::Signatures::NAMESPACE_SEPARATOR.begin());
    return desc;
}

std::uint32_t ETSObjectType::GetPrecedence(checker::ETSChecker *checker, ETSObjectType const *type) noexcept
{
    ES2PANDA_ASSERT(type != nullptr);
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_BYTE)) {
        return 1U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_CHAR)) {
        return 2U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_SHORT)) {
        return 3U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_INT)) {
        return 4U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_LONG)) {
        return 5U;
    }
    if (checker->Relation()->IsIdenticalTo(const_cast<ETSObjectType *>(type),
                                           checker->GetGlobalTypesHolder()->GlobalIntegralBuiltinType())) {
        return 5U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_FLOAT)) {
        return 6U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_DOUBLE)) {
        return 7U;
    }
    if (checker->Relation()->IsIdenticalTo(const_cast<ETSObjectType *>(type),
                                           checker->GetGlobalTypesHolder()->GlobalFloatingBuiltinType())) {
        return 7U;
    }
    if (type->HasObjectFlag(ETSObjectFlags::BUILTIN_BIGINT)) {
        return 8U;
    }
    return 0U;
}
void ETSObjectType::AddReExports(ETSObjectType *reExport)
{
    EnsureReExportsInitialized();
    if (std::find(reExports_->begin(), reExports_->end(), reExport) == reExports_->end()) {
        reExports_->push_back(reExport);
    }
}

void ETSObjectType::AddReExportAlias(util::StringView const &value, util::StringView const &key)
{
    EnsureReExportAliasInitialized();
    reExportAlias_->insert({key, value});
}

util::StringView ETSObjectType::GetReExportAliasValue(util::StringView const &key) const
{
    EnsureReExportAliasInitialized();
    auto ret = reExportAlias_->find(key);
    if (reExportAlias_->end() == ret) {
        return key;
    }
    return ret->second;
}

bool ETSObjectType::IsReExportHaveAliasValue(util::StringView const &key) const
{
    EnsureReExportAliasInitialized();
    return std::any_of(reExportAlias_->begin(), reExportAlias_->end(),
                       [&](const auto &val) { return val.second == key; });
}

const ArenaVector<ETSObjectType *> &ETSObjectType::ReExports() const
{
    EnsureReExportsInitialized();
    return *reExports_;
}

util::StringView ETSObjectType::AssemblerName() const
{
    if (IsGradual()) {
        // We need to emit "Any" as the closest common ancestor between "Object" and "JSValue"
        //  in order to avoid generation of "JSValue" in bytecode in signatures or instructions.
        return compiler::Signatures::ANY_ASSEMBLY_TYPE;
    }
    return internalName_;
}

void ETSObjectType::ToAssemblerType([[maybe_unused]] std::stringstream &ss) const
{
    ss << AssemblerName();
}

void ETSObjectType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << NameToDescriptor(AssemblerName());
}

void ETSObjectType::ToDebugInfoSignatureType(std::stringstream &ss) const
{
    ss << compiler::Signatures::GENERIC_BEGIN;
    ss << AssemblerName();
    ss << compiler::Signatures::GENERIC_END;
}

ir::TSTypeParameterDeclaration *ETSObjectType::GetTypeParams() const
{
    if (HasObjectFlag(ETSObjectFlags::ENUM) || !HasTypeFlag(TypeFlag::GENERIC)) {
        return nullptr;
    }

    if (HasObjectFlag(ETSObjectFlags::CLASS)) {
        ES2PANDA_ASSERT(declNode_->IsClassDefinition() && declNode_->AsClassDefinition()->TypeParams());
        return declNode_->AsClassDefinition()->TypeParams();
    }

    ES2PANDA_ASSERT(declNode_->IsTSInterfaceDeclaration() && declNode_->AsTSInterfaceDeclaration()->TypeParams());
    return declNode_->AsTSInterfaceDeclaration()->TypeParams();
}

bool ETSObjectType::IsSameBasedGeneric(TypeRelation *relation, Type const *other) const
{
    const_cast<ETSObjectType *>(this)->IdenticalUptoTypeArguments(relation, const_cast<Type *>(other));
    return relation->IsTrue();
}

void ETSObjectType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    if (HasObjectFlag(ETSObjectFlags::FUNCTIONAL)) {
        relation->CheckVarianceRecursively(GetFunctionalInterfaceInvokeType(), varianceFlag);
        return;
    }

    // according to the spec(GENERICS chapter), only class/interface/function/
    // method/lambda and type alias can have type parameters. since
    // 1. the type of function and method is ETSFunctionType
    // 2. lambda has been checked above
    // here we just need check
    // 1. class
    // 2. interface
    // 3. type alias(which will be redirected to its real type)
    // And all of them should have declarations
    if (declNode_ == nullptr) {
        // If the type is not declared, then we do not need to check variance.
        return;
    }
    ir::TSTypeParameterDeclaration *params;
    if (GetDeclNode()->IsClassDefinition()) {
        params = GetDeclNode()->AsClassDefinition()->TypeParams();
    } else if (GetDeclNode()->IsTSInterfaceDeclaration()) {
        params = GetDeclNode()->AsTSInterfaceDeclaration()->TypeParams();
    } else {
        // If the type is not a class or interface or type alias, then we do not need to check variance.
        return;
    }

    if (params == nullptr) {
        return;
    }

    auto typeArgs = TypeArguments();
    for (size_t i = 0; i < typeArgs.size(); ++i) {
        // If the Variance of type Args is the same as the Variance of type params, then the class is Covariant.
        // If the Variance of type Args is the opposite of the Variance of type params, then the class is
        // Contravariant.
        auto param = params->Params().at(i);
        relation->CheckVarianceRecursively(
            typeArgs.at(i), relation->TransferVariant(varianceFlag, param->IsIn()    ? VarianceFlag::CONTRAVARIANT
                                                                    : param->IsOut() ? VarianceFlag::COVARIANT
                                                                                     : VarianceFlag::INVARIANT));
    }
}

ETSObjectType *ETSObjectType::GetTypeInstantiation(ETSChecker *checker, std::string const &hash)
{
    auto &instantiationMap = checker->GetObjectInstantiationMap();

    auto typeMap = instantiationMap.find(this);
    if (typeMap == instantiationMap.end()) {
        return nullptr;
    }

    auto type = typeMap->second.find(hash);
    if (type == typeMap->second.end()) {
        return nullptr;
    }
    return type->second;
}

void ETSObjectType::InsertTypeInstantiation(ETSChecker *checker, std::string &hash, ETSObjectType *value)
{
    auto &instantiationMap = checker->GetObjectInstantiationMap();

    std::unordered_map<std::string, ETSObjectType *> *typeMap;
    if (auto it = instantiationMap.find(this); it != instantiationMap.end()) {
        typeMap = &it->second;
    } else {
        std::unordered_map<std::string, ETSObjectType *> newTypeMap;
        typeMap = &instantiationMap.emplace(this, std::move(newTypeMap)).first->second;
    }

    typeMap->emplace(hash, value);
}

void ETSObjectType::Iterate(const TypeTraverser &func) const
{
    for (auto const *const type : typeArguments_) {
        func(type);
    }

    if (interfaces_ != nullptr) {
        for (auto const *const interface : *interfaces_) {
            func(interface);
        }
    }

    func(superType_);
}
}  // namespace ark::es2panda::checker
