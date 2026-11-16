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

#include "checker/signatureRelations.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "objectType.h"

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/types/ets/functionType.h"

namespace ark::es2panda::checker {


static PropertySearchFlags UpdateMethodSearchFlags(const PropertySearchFlags &flags);

void ObjectType::IterateProperties(Checker *checker, const PropertyTraverser &cb) const
{
    ForEachAllOwnProperties(checker, cb);
    ForEachAllNonOwnProperties(checker, cb);
}

void ObjectType::AddInterface(ObjectType *interfaceType)
{
    CheckDomain(interfaceType);
    EnsureInterfacesInitialized();
    if (std::find(interfaces_->begin(), interfaces_->end(), interfaceType) == interfaces_->end()) {
        interfaces_->emplace_back(interfaceType);
        CacheSupertypeTransitive(interfaceType);
    }
}

void ObjectType::SetSuperType(ObjectType *super)
{
    CheckDomain(super);
    superType_ = super;
    if (super == nullptr) {
        return;
    }
    CacheSupertypeTransitive(super);
}

void ObjectType::CacheSupertypeTransitive(ObjectType *type)
{
    EnsureTransitiveSupertypesInitialized();
    auto const insertType = [this](ObjectType *t) {
        return transitiveSupertypes_->insert(t->GetOriginalBaseType()).second;
    };
    if (insertType(type)) {
        type->EnsureTransitiveSupertypesInitialized();
        for (auto &t : *type->transitiveSupertypes_) {
            insertType(t);
        }
    }
}

varbinder::LocalVariable *ObjectType::SearchFieldsDecls(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    varbinder::LocalVariable *res {};
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_FIELD) != 0) {
        res = GetOwnProperty<PropertyType::INSTANCE_FIELD>(checker, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_FIELD) != 0)) {
        res = GetOwnProperty<PropertyType::STATIC_FIELD>(checker, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0)) {
        res = GetOwnProperty<PropertyType::INSTANCE_DECL>(checker, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0)) {
        res = GetOwnProperty<PropertyType::STATIC_DECL>(checker, name);
    }

    return res;
}

varbinder::LocalVariable *ObjectType::SearchOwnMethod(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        if (auto *res = GetOwnProperty<PropertyType::INSTANCE_METHOD>(checker, name); res != nullptr) {
            return res;
        }
    }

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        if (auto *res = GetOwnProperty<PropertyType::STATIC_METHOD>(checker, name); res != nullptr) {
            return res;
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ObjectType::SearchMethods(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_METHOD) == 0) {
        return nullptr;
    }

    if ((flags & PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION) != 0) {
        return SearchOwnMethod(checker, name, flags);
    }

    return CreateSyntheticVarFromEverySignature(checker, name, flags);
}

varbinder::LocalVariable *ObjectType::SearchInterfacesProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    if (((flags & PropertySearchFlags::SEARCH_INSTANCE) == 0 && (flags & PropertySearchFlags::SEARCH_STATIC) != 0) ||
        (flags & PropertySearchFlags::SEARCH_IN_INTERFACES) == 0) {
        return nullptr;
    }

    EnsureInterfacesInitialized();
    for (auto *interface : *interfaces_) {
        if (auto *res = interface->GetProperty(checker, name, flags); res != nullptr) {
            return res;
        }
    }

    return nullptr;
}

varbinder::LocalVariable *ObjectType::GetProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    if (auto *res = SearchFieldsDecls(checker, name, flags); res != nullptr) {
        return res;
    }

    if (auto *res = SearchMethods(checker, name, flags); res != nullptr) {
        return res;
    }

    if (auto *res = SearchInterfacesProperty(checker, name, flags); res != nullptr) {
        return res;
    }

    if ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && superType_ != nullptr) {
        return superType_->GetProperty(checker, name, flags);
    }

    return nullptr;
}

static PropertySearchFlags ExtractInheritedOverloadDeclSearchFlags(PropertySearchFlags flags)
{
    return static_cast<PropertySearchFlags>(
        flags & (PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
                 PropertySearchFlags::SEARCH_INSTANCE_DECL | PropertySearchFlags::SEARCH_STATIC_DECL));
}

void ObjectType::CollectInheritedOverloadDecls(Checker *checker, std::vector<varbinder::LocalVariable *> &overloadVars,
                                               util::StringView name, PropertySearchFlags flags) const
{
    auto declFlags = ExtractInheritedOverloadDeclSearchFlags(flags);
    if ((declFlags & PropertySearchFlags::SEARCH_DECL) == 0) {
        return;
    }

    if (auto *res = SearchFieldsDecls(checker, name, declFlags);
        Checker::IsVariableOverloadDeclaration(res) &&
        std::find(overloadVars.begin(), overloadVars.end(), res) == overloadVars.end()) {
        overloadVars.emplace_back(res);
    }

    if ((declFlags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && superType_ != nullptr) {
        superType_->CollectInheritedOverloadDecls(checker, overloadVars, name, declFlags);
    }

    if ((declFlags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        EnsureInterfacesInitialized();
        for (auto *iface : *interfaces_) {
            iface->CollectInheritedOverloadDecls(checker, overloadVars, name, declFlags);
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

void ObjectType::CollectPrecedingMethodsBeforeOverloadDecl(Checker *checker, std::vector<Signature *> &signatures, util::StringView name,
                                                           PropertySearchFlags methodFlags,
                                                           PropertySearchFlags declFlags) const
{
    if (Checker::IsVariableOverloadDeclaration(SearchFieldsDecls(checker, name, declFlags))) {
        return;
    }

    if ((methodFlags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        AddSignatureFromFunction(signatures, methodFlags, checker, GetOwnProperty<PropertyType::STATIC_METHOD>(checker, name));
    }
    if ((methodFlags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        AddSignatureFromFunction(signatures, methodFlags, checker, GetOwnProperty<PropertyType::INSTANCE_METHOD>(checker, name));
    }

    if ((methodFlags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && SuperType() != nullptr) {
        SuperType()->CollectPrecedingMethodsBeforeOverloadDecl(checker, signatures, name, methodFlags, declFlags);
    }
    if ((methodFlags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        EnsureInterfacesInitialized();
        for (auto *iface : *interfaces_) {
            iface->CollectPrecedingMethodsBeforeOverloadDecl(checker, signatures, name, methodFlags, declFlags);
        }
    }
}

bool ObjectType::IsPropertyInherited(Checker *checker, const varbinder::Variable *var)
{
    if (var->HasFlag(varbinder::VariableFlags::PRIVATE)) {
        return GetProperty(checker, var->Name(), PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) == var;
    }

    if (var->HasFlag(varbinder::VariableFlags::PROTECTED)) {
        return (GetProperty(checker, var->Name(), PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) ==
                var) ||
               this->IsPropertyOfAscendant(checker, var);
    }

    return true;
}

bool ObjectType::IsPropertyOfAscendant(Checker *checker, const varbinder::Variable *var) const
{
    if (this->SuperType() == nullptr) {
        return false;
    }

    if (this->SuperType()->GetProperty(checker, var->Name(),
                                       PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL) == var) {
        return true;
    }

    return this->SuperType()->IsPropertyOfAscendant(checker, var);
}

bool ObjectType::IsSignatureInherited(Signature *signature)
{
    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
        return signature->Owner() == this;
    }

    if (signature->HasSignatureFlag(SignatureFlags::PROTECTED)) {
        return signature->Owner() == this || this->IsDescendantOf(signature->Owner());
    }

    return true;
}

bool ObjectType::IsDescendantOf(const ObjectType *ascendant) const
{
    if (this->SuperType() == nullptr) {
        return false;
    }

    if (this->SuperType() == ascendant) {
        return true;
    }

    return this->SuperType()->IsDescendantOf(ascendant);
}

static bool HasAccessor(const PropertySearchFlags &flags, const FunctionType *funcType)
{
    if ((flags & (PropertySearchFlags::IS_GETTER | PropertySearchFlags::IS_SETTER)) != 0) {
        return true;
    }
    return funcType->HasTypeFlag(TypeFlag::GETTER) || funcType->HasTypeFlag(TypeFlag::SETTER);
}

static void UpdateDeclarationForGetterSetter(varbinder::LocalVariable *res, const FunctionType *funcType,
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

void ObjectType::CollectInheritedOverloadSignatures(Checker *checker, std::vector<Signature *> &signatures, const util::StringView &name,
                                                    PropertySearchFlags flags,
                                                    const std::vector<varbinder::LocalVariable *> &overloadVars) const
{
    auto methodFlags = ComputeOverloadMethodFlags(flags);
    auto declFlags = UpdateOverloadDeclarationSearchFlags(flags);

    std::vector<Signature *> sameNameSignatures;
    CollectPrecedingMethodsBeforeOverloadDecl(checker, sameNameSignatures, name, methodFlags, declFlags);
    bool skipSameNameItem = !sameNameSignatures.empty();
    for (auto *sig : sameNameSignatures) {
        if (std::find(signatures.begin(), signatures.end(), sig) == signatures.end()) {
            signatures.emplace_back(sig);
        }
    }
    for (auto *overloadVar : overloadVars) {
        CollectSignaturesFromOverloadDeclaration(checker, signatures, flags, overloadVar, skipSameNameItem);
    }
}

varbinder::LocalVariable *ObjectType::CreateSyntheticVarFromEverySignature(Checker *checker, const util::StringView &name,
                                                                           PropertySearchFlags flags) const
{
    std::vector<Signature *> signatures;
    auto *overloadDeclaration = SearchFieldsDecls(checker, name, UpdateOverloadDeclarationSearchFlags(flags));
    std::vector<varbinder::LocalVariable *> inheritedOverloadVars;
    if (overloadDeclaration == nullptr) {
        CollectInheritedOverloadDecls(checker, inheritedOverloadVars, name, UpdateOverloadDeclarationSearchFlags(flags));
    }
    auto *inheritedDecl = inheritedOverloadVars.empty() ? nullptr : inheritedOverloadVars.front();
    auto *effectiveDecl = (overloadDeclaration != nullptr) ? overloadDeclaration : inheritedDecl;
    SignatureCollectContext sigCtx {checker, effectiveDecl, true};

    if (Checker::IsVariableOverloadDeclaration(overloadDeclaration)) {
        CollectSignaturesFromOverloadDeclaration(checker, signatures, flags, overloadDeclaration, false);
    } else if (inheritedDecl != nullptr) {
        CollectInheritedOverloadSignatures(checker, signatures, name, flags, inheritedOverloadVars);
    } else {
        auto syntheticFlags = sigCtx.IsOverloadDeclarationCall() ? UpdateOverloadDeclarationSearchFlags(flags) : flags;
        CollectSignaturesForSyntheticType(checker, signatures, name, syntheticFlags);
    }

    if (signatures.empty()) {
        return nullptr;
    }

    varbinder::LocalVariable *res = sigCtx.CreateSyntheticVar(allocator_);
    if (inheritedDecl != nullptr) {
        res->Reset(inheritedDecl->Declaration(), res->Flags());
    }
    ES2PANDA_ASSERT(checker != nullptr);
    auto *funcType =
        Allocator()->New<FunctionType>(checker->Types(), name, ArenaVector<Signature *> {Allocator()->Adapter()});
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

bool ObjectType::ReplaceArgumentInSignature(std::vector<Signature *> &signatures, Signature *sigToInsert,
                                            TypeRelation *relation) const
{
    for (auto *&sigToReplace : signatures) {
        if (sigToReplace->ArgCount() != sigToInsert->ArgCount()) {
            continue;
        }
        if (relation->IsSupertypeOf(sigToInsert->Owner(), sigToReplace->Owner()) &&
            checker::SignatureIsSupertypeOf(relation, sigToInsert, sigToReplace)) {
            // Already overridden by a subtype's signature
            return true;
        }
        if (relation->IsSupertypeOf(sigToReplace->Owner(), sigToInsert->Owner()) &&
            checker::SignatureIsSupertypeOf(relation, sigToReplace, sigToInsert)) {
            sigToReplace = sigToInsert;
            return true;
        }
    }

    return false;
}

void ObjectType::AddSignatureFromFunction(std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                          Checker *checker, varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->TsType()->IsFunctionType()) {
        return;
    }

    for (auto *it : found->TsType()->AsFunctionType()->CallSignatures()) {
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

void ObjectType::AddSignatureFromOverload(Checker *checker, std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                          varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
        return;
    }

    CollectSignaturesFromOverloadDeclaration(checker, signatures, flags, found, false);
}

void ObjectType::CollectSignaturesFromOverloadDeclaration(Checker *checker, std::vector<Signature *> &signatures,
                                                          PropertySearchFlags flags,
                                                          varbinder::LocalVariable *overloadVar,
                                                          bool skipSameNameItem) const
{
    if (overloadVar == nullptr || !Checker::IsVariableOverloadDeclaration(overloadVar) ||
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

        CollectSignaturesForSyntheticType(checker, methodSignatures, methodName, methodFlags);
        for (auto *sig : methodSignatures) {
            if (std::find(signatures.begin(), signatures.end(), sig) == signatures.end()) {
                signatures.emplace_back(sig);
            }
        }
    }
}

void ObjectType::AddSignatureFromConstructor(std::vector<Signature *> &signatures,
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

varbinder::LocalVariable *ObjectType::CollectSignaturesForSyntheticType(Checker *checker, std::vector<Signature *> &signatures,
                                                                        const util::StringView &name,
                                                                        PropertySearchFlags flags) const
{

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        auto *found = GetOwnProperty<PropertyType::STATIC_METHOD>(checker, name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        auto *found = GetOwnProperty<PropertyType::INSTANCE_METHOD>(checker, name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0) {
        auto *found = GetOwnProperty<PropertyType::STATIC_DECL>(checker, name);
        AddSignatureFromOverload(checker, signatures, flags, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0) {
        auto *found = GetOwnProperty<PropertyType::INSTANCE_DECL>(checker, name);
        AddSignatureFromOverload(checker, signatures, flags, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_METHOD) == 0 && (flags & PropertySearchFlags::SEARCH_DECL) == 0) {
        return nullptr;
    }

    if (superType_ != nullptr && ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0)) {
        superType_->CollectSignaturesForSyntheticType(checker, signatures, name, flags);
    }

    if ((flags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        for (auto *interface : Interfaces()) {
            interface->CollectSignaturesForSyntheticType(checker, signatures, name, flags);
        }
    }

    return nullptr;
}

void ObjectType::ForEachAllOwnProperties(Checker *checker, const PropertyTraverser &cb) const
{
    EnsurePropertiesInstantiated(checker);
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

void ObjectType::ForEachAllNonOwnProperties(Checker *checker, const PropertyTraverser &cb) const
{
    if (superType_ != nullptr) {
        superType_->IterateProperties(checker, cb);
    }

    EnsureInterfacesInitialized();
    for (const auto *interface : *interfaces_) {
        interface->IterateProperties(checker, cb);
    }
}

std::vector<varbinder::LocalVariable *> ObjectType::GetAllProperties(Checker *checker) const
{
    std::vector<varbinder::LocalVariable *> allProperties;
    for (const auto &[_, prop] : InstanceFields(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticFields(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : InstanceMethods(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticMethods(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : InstanceDecls(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    for (const auto &[_, prop] : StaticDecls(checker)) {
        (void)_;
        allProperties.push_back(prop);
    }

    return allProperties;
}

std::vector<varbinder::LocalVariable *> ObjectType::Overloads(Checker *checker) const
{
    std::vector<varbinder::LocalVariable *> methods;
    for (const auto &[_, prop] : InstanceMethods(checker)) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            methods.push_back(prop);
        }
    }

    for (const auto &[_, prop] : StaticMethods(checker)) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            methods.push_back(prop);
        }
    }

    return methods;
}

std::vector<varbinder::LocalVariable *> ObjectType::Methods(Checker *checker) const
{
    std::vector<varbinder::LocalVariable *> methods;
    for (const auto &[_, prop] : InstanceMethods(checker)) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            continue;
        }
        methods.push_back(prop);
    }

    for (const auto &[_, prop] : StaticMethods(checker)) {
        (void)_;
        if (prop->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
            continue;
        }
        methods.push_back(prop);
    }

    return methods;
}

std::vector<varbinder::LocalVariable *> ObjectType::Fields(Checker *checker) const
{
    std::vector<varbinder::LocalVariable *> fields;
    for (const auto &[_, prop] : InstanceFields(checker)) {
        (void)_;
        fields.push_back(prop);
    }

    for (const auto &[_, prop] : StaticFields(checker)) {
        (void)_;
        fields.push_back(prop);
    }

    return fields;
}

std::vector<const varbinder::LocalVariable *> ObjectType::ForeignProperties(Checker *checker) const
{
    std::vector<const varbinder::LocalVariable *> foreignProps;

    // spec 9.3: all names in static and, separately, non-static class declaration scopes must be unique.
    std::unordered_set<util::StringView> ownInstanceProps;
    std::unordered_set<util::StringView> ownStaticProps;

    EnsurePropertiesInstantiated(checker);
    ownInstanceProps.reserve(static_cast<size_t>(PropertyType::COUNT));
    ownStaticProps.reserve(static_cast<size_t>(PropertyType::COUNT));

    ForEachAllOwnProperties(checker, [&](const varbinder::LocalVariable *prop) {
        if (prop->HasFlag(varbinder::VariableFlags::STATIC)) {
            ownStaticProps.insert(prop->Name());
        } else {
            ownInstanceProps.insert(prop->Name());
        }
    });
    ForEachAllNonOwnProperties(checker, [&](const varbinder::LocalVariable *var) {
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

void ObjectType::ToString(std::stringstream &ss, bool precise) const
{
    if (IsPartial()) {
        ss << "Partial" << compiler::Signatures::GENERIC_BEGIN;
        ss << util::NameMangler::GetOriginalClassNameFromPartial(name_.Mutf8());
        ss << compiler::Signatures::GENERIC_END;
        return;
    }

    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "Readonly" << compiler::Signatures::GENERIC_BEGIN;
    }
    if (HasObjectFlag(ObjectFlags::REQUIRED)) {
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

    if (HasObjectFlag(ObjectFlags::REQUIRED)) {
        ss << compiler::Signatures::GENERIC_END;
    }
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << compiler::Signatures::GENERIC_END;
    }
}

void ObjectType::SubstitutePartialTypes(TypeRelation *relation, Type *other)
{
    ES2PANDA_ASSERT(IsPartial());

    if ((baseType_->IsGeneric() || baseType_->IsTypeParameter()) && effectiveSubstitution_ != nullptr) {
        auto subst = Checker::ArenaSubstitutionToSubstitution(effectiveSubstitution_);
        if (auto *newBaseType = baseType_->Substitute(relation, &subst);
            newBaseType->IsObjectType() && !relation->IsIdenticalTo(newBaseType, this) &&
            !relation->IsIdenticalTo(newBaseType, baseType_)) {
            baseType_ = newBaseType->AsObjectType();
        }
    }

    if (other->IsObjectType() && other->AsObjectType()->IsPartial()) {
        auto *otherPartial = other->AsObjectType();
        if (otherPartial->baseType_ != nullptr &&
            (otherPartial->baseType_->IsGeneric() || otherPartial->baseType_->IsTypeParameter()) &&
            otherPartial->effectiveSubstitution_ != nullptr) {
            auto subst = Checker::ArenaSubstitutionToSubstitution(otherPartial->effectiveSubstitution_);
            if (auto *newBaseType = otherPartial->baseType_->Substitute(relation, &subst);
                newBaseType->IsObjectType() && !relation->IsIdenticalTo(newBaseType, otherPartial->baseType_)) {
                otherPartial->baseType_ = newBaseType->AsObjectType();
            }
        }
    }
}

bool ObjectType::IdenticalUptoTypeArguments(TypeRelation *relation, Type *other)
{
    if (!other->IsObjectType() || !CheckIdenticalFlags(other->AsObjectType())) {
        return false;
    }

    if (IsPartial()) {
        SubstitutePartialTypes(relation, other);
    }

    // NOTE: (DZ) only both Partial types can be compatible.
    if (static_cast<bool>(static_cast<std::byte>(IsPartial()) ^
                          static_cast<std::byte>(other->AsObjectType()->IsPartial()))) {
        return false;
    }

    auto *thisBase = GetOriginalBaseType();
    auto *otherBase = other->AsObjectType()->GetOriginalBaseType();
    if (thisBase->Variable()->Declaration()->Node() != otherBase->Variable()->Declaration()->Node()) {
        return false;
    }

    if ((relation->IgnoreTypeParameters() && !HasObjectFlag(ObjectFlags::FUNCTIONAL)) || (this == other)) {
        return true;
    }

    auto const sourceTypeArguments = other->AsObjectType()->TypeArguments();
    if (typeArguments_.empty() != sourceTypeArguments.empty()) {
        return false;
    }

    return true;
}

bool ObjectType::Identical(TypeRelation *relation, Type *other)
{
    auto const sameBase = IdenticalUptoTypeArguments(relation, other);

    if (!sameBase || !HasTypeFlag(TypeFlag::GENERIC) || !other->IsObjectType()) {
        return sameBase;
    }

    if (HasTypeFlag(TypeFlag::READONLY) != other->HasTypeFlag(TypeFlag::READONLY)) {
        return false;
    }

    if (relation->IgnoreTypeParameters()) {
        return true;
    }

    auto const otherTypeArguments = other->AsObjectType()->TypeArguments();

    auto const argsNumber = typeArguments_.size();
    if (argsNumber != otherTypeArguments.size()) {
        return false;
    }

    for (size_t idx = 0U; idx < argsNumber; ++idx) {
        // Skip checking for wildcard types, because '* != *' but 'C<*> == C<*>'
        if (typeArguments_[idx]->IsWildcardType() && otherTypeArguments[idx]->IsWildcardType()) {
            continue;
        }
        if (!relation->IsIdenticalTo(typeArguments_[idx], otherTypeArguments[idx])) {
            return false;
        }
    }

    return true;
}

bool ObjectType::CheckIdenticalFlags(ObjectType *other) const
{
    constexpr auto FLAGS_TO_REMOVE = ObjectFlags::INCOMPLETE_INSTANTIATION | ObjectFlags::CHECKED_INVOKE_LEGITIMACY |
                                     ObjectFlags::EXTENSION_FUNCTION;

    auto cleanedTargetFlags = other->GetObjectFlags();
    cleanedTargetFlags &= ~FLAGS_TO_REMOVE;

    auto cleanedSelfFlags = GetObjectFlags();
    cleanedSelfFlags &= ~FLAGS_TO_REMOVE;

    return cleanedSelfFlags == cleanedTargetFlags;
}

bool ObjectType::IsBoxedPrimitive() const
{
    if (this->IsEnumType()) {
        return false;
    }

    return this->IsUnboxableObject();
}

FunctionType *ObjectType::GetFunctionalInterfaceInvokeType(Checker *checker) const
{
    ES2PANDA_ASSERT(HasObjectFlag(ObjectFlags::FUNCTIONAL));

    // NOTE(vpukhov): this is still better than to retain any "functional" state in ObjectType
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
    auto *invoke = GetProperty(checker, util::StringView(invokeName),
                               PropertySearchFlags::SEARCH_INSTANCE_METHOD | PropertySearchFlags::SEARCH_IN_INTERFACES |
                                   PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION);
    ES2PANDA_ASSERT(invoke != nullptr && invoke->TsType() != nullptr && invoke->TsType()->IsFunctionType());
    return invoke->TsType()->AsFunctionType();
}

Type *ObjectType::AsSuper(Checker *checker, varbinder::Variable *sourceVar)
{
    if (sourceVar == nullptr) {
        return nullptr;
    }

    if (variable_ == sourceVar) {
        return this;
    }

    if (HasObjectFlag(ObjectFlags::INTERFACE)) {
        Type *res = nullptr;
        for (auto *const it : checker->GetInterfaces(this)) {
            res = it->AsSuper(checker, sourceVar);
            if (res != nullptr) {
                return res;
            }
        }
        return checker->GetGlobalTypesHolder()->GlobalObjectType()->AsSuper(checker, sourceVar);
    }

    Type *const superType = checker->GetSuperType(this);

    if (superType == nullptr) {
        return nullptr;
    }

    if (!superType->IsObjectType()) {
        return nullptr;
    }

    if (ObjectType *const superObj = superType->AsObjectType(); superObj->HasObjectFlag(ObjectFlags::CLASS)) {
        Type *const res = superObj->AsSuper(checker, sourceVar);
        if (res != nullptr) {
            return res;
        }
    }

    if (sourceVar->TsType()->IsObjectType() &&
        sourceVar->TsType()->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE)) {
        for (auto *const it : checker->GetInterfaces(this)) {
            Type *const res = it->AsSuper(checker, sourceVar);
            if (res != nullptr) {
                return res;
            }
        }
    }

    return nullptr;
}

Type *ObjectType::Instantiate(ArenaAllocator *const allocator, TypeRelation *const relation,
                              GlobalTypesHolder *const globalTypes)
{
    auto *const checker = relation->GetChecker();
    EnsurePropertiesInstantiated(checker);
    std::lock_guard guard {*checker->Mutex()};
    auto *const base = GetOriginalBaseType();

    if (!relation->GetChecker()->ExpansionContext()->CanExpand(base)) {
        PreventRelationCaching(relation);
        return this;
    }

    TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), base};

    auto *const copiedType = checker->CreateObjectType(declNode_, flags_);
    ES2PANDA_ASSERT(relation != nullptr);

    ES2PANDA_ASSERT(copiedType->internalName_ == internalName_);
    ES2PANDA_ASSERT(copiedType->name_ == name_);
    ES2PANDA_ASSERT(copiedType != nullptr);

    copiedType->typeFlags_ = typeFlags_;
    copiedType->RemoveObjectFlag(ObjectFlags::INCOMPLETE_INSTANTIATION | ObjectFlags::CHECKED_INVOKE_LEGITIMACY);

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

    return copiedType;
}

ObjectType const *ObjectType::GetConstOriginalBaseType() const noexcept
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

bool ObjectType::SubstituteTypeArgs(TypeRelation *const relation, std::vector<Type *> &newTypeArgs,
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
    auto *const checker = relation->GetChecker();
    auto *effectiveSubstitution = checker->NewArenaSubstitution();

    for (size_t ix = 0; ix < baseTypeParams.size(); ix++) {
        checker->EmplaceSubstituted(effectiveSubstitution, baseTypeParams[ix]->AsTypeParameter(), newTypeArgs[ix]);
    }

    return effectiveSubstitution;
}

void ObjectType::SetCopiedTypeProperties(TypeRelation *const relation, ObjectType *const copiedType,
                                         std::vector<Type *> &&newTypeArgs, ObjectType *base)
{
    ES2PANDA_ASSERT(copiedType != nullptr);
    copiedType->typeFlags_ = typeFlags_;
    copiedType->RemoveObjectFlag(ObjectFlags::INCOMPLETE_INSTANTIATION | ObjectFlags::CHECKED_INVOKE_LEGITIMACY);
    copiedType->SetVariable(variable_);

    // #25295 Need to do some refactor on baseType for partial
    if (IsPartial() && HasObjectFlag(ObjectFlags::INTERFACE)) {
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
    ES2PANDA_ASSERT(relation != nullptr);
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
ObjectType *ObjectType::Substitute(TypeRelation *relation, const Substitution *substitution, bool cache,
                                   bool isExtensionFunctionType)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *const base = GetOriginalBaseType();

    std::vector<Type *> newTypeArgs {};
    const bool anyChange = SubstituteTypeArgs(relation, newTypeArgs, substitution);
    // Lambda types can capture type params in their bodies, normal classes cannot.
    // NOTE: gogabr. determine precise conditions where we do not need to copy.
    // Perhaps keep track of captured type parameters for each type.
    if (!anyChange && !HasObjectFlag(ObjectFlags::FUNCTIONAL)) {
        return this;
    }

    auto checker = relation->GetChecker();

    auto const cacheSource = UNLIKELY(IsPartial()) ? this : GetOriginalBaseType();
    auto hash = GetHashFromTArgs(newTypeArgs, HasTypeFlag(TypeFlag::READONLY), isExtensionFunctionType);
    if (cache) {
        if (auto *inst = checker->Types().FindObjectInstantiation(cacheSource, hash); inst != nullptr) {
            return inst;
        }
    }

    if (!relation->GetChecker()->ExpansionContext()->CanExpand(base)) {
        PreventRelationCaching(relation);
        return this;
    }
    TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), base};

    auto const copiedType = checker->CreateObjectType(declNode_, flags_);
    SetCopiedTypeProperties(relation, copiedType, std::move(newTypeArgs), base);
    if (isExtensionFunctionType) {
        copiedType->AddObjectFlag(checker::ObjectFlags::EXTENSION_FUNCTION);
    }

    if (cache) {
        checker->Types().CacheObjectInstantiation(cacheSource, hash, copiedType);
    }

    if (superType_ != nullptr) {
        copiedType->SetSuperType(superType_->Substitute(relation, substitution)->AsObjectType());
    }
    EnsureInterfacesInitialized();
    for (auto *itf : *interfaces_) {
        auto *newItf = itf->Substitute(relation, substitution)->AsObjectType();
        copiedType->AddInterface(newItf);
    }

    return copiedType;
}

ObjectType *ObjectType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    return Substitute(relation, substitution, true);
}

ObjectType *ObjectType::SubstituteArguments(TypeRelation *relation, ArenaVector<Type *> const &arguments)
{
    if (arguments.empty()) {
        return this;
    }

    auto substitution = Substitution {};

    ES2PANDA_ASSERT(baseType_ == nullptr);
    ES2PANDA_ASSERT(typeArguments_.size() == arguments.size());

    for (size_t ix = 0; ix < typeArguments_.size(); ix++) {
        ES2PANDA_ASSERT(!arguments[ix]->IsPrimitiveType());
        substitution.emplace(typeArguments_[ix]->AsTypeParameter(), arguments[ix]);
    }

    return Substitute(relation, &substitution);
}

void ObjectType::EnsurePropertiesInstantiated(Checker *checker) const
{
    if (propertiesInstantiated_) {
        return;
    }
    ES2PANDA_ASSERT(checker != nullptr);
    ResolveMembers(checker, this);
}

std::string ObjectType::NameToDescriptor(util::StringView name)
{
    auto desc = std::string(compiler::Signatures::CLASS_REF_BEGIN)
                    .append(name.Utf8())
                    .append(std::string(compiler::Signatures::MANGLE_SEPARATOR));
    std::replace(desc.begin(), desc.end(), *compiler::Signatures::METHOD_SEPARATOR.begin(),
                 *compiler::Signatures::NAMESPACE_SEPARATOR.begin());
    return desc;
}

std::uint32_t ObjectType::GetPrecedence(checker::Checker *checker, ObjectType const *type) noexcept
{
    ES2PANDA_ASSERT(type != nullptr);
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_BYTE)) {
        return 1U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_CHAR)) {
        return 2U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_SHORT)) {
        return 3U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_INT)) {
        return 4U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_LONG)) {
        return 5U;
    }
    if (checker->Relation()->IsIdenticalTo(const_cast<ObjectType *>(type),
                                           checker->GetGlobalTypesHolder()->GlobalIntegralBuiltinType())) {
        return 5U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_FLOAT)) {
        return 6U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_DOUBLE)) {
        return 7U;
    }
    if (checker->Relation()->IsIdenticalTo(const_cast<ObjectType *>(type),
                                           checker->GetGlobalTypesHolder()->GlobalFloatingBuiltinType())) {
        return 7U;
    }
    if (type->HasObjectFlag(ObjectFlags::BUILTIN_BIGINT)) {
        return 8U;
    }
    return 0U;
}
void ObjectType::AddReExports(ObjectType *reExport)
{
    EnsureReExportsInitialized();
    if (std::find(reExports_->begin(), reExports_->end(), reExport) == reExports_->end()) {
        reExports_->push_back(reExport);
    }
}

void ObjectType::AddReExportAlias(util::StringView const &value, util::StringView const &key)
{
    EnsureReExportAliasInitialized();
    reExportAlias_->insert({key, value});
}

util::StringView ObjectType::GetReExportAliasValue(util::StringView const &key) const
{
    EnsureReExportAliasInitialized();
    auto ret = reExportAlias_->find(key);
    if (reExportAlias_->end() == ret) {
        return key;
    }
    return ret->second;
}

bool ObjectType::IsReExportHaveAliasValue(util::StringView const &key) const
{
    EnsureReExportAliasInitialized();
    return std::any_of(reExportAlias_->begin(), reExportAlias_->end(),
                       [&](const auto &val) { return val.second == key; });
}

const ArenaVector<ObjectType *> &ObjectType::ReExports() const
{
    EnsureReExportsInitialized();
    return *reExports_;
}

util::StringView ObjectType::AssemblerName() const
{
    return internalName_;
}

void ObjectType::ToAssemblerType([[maybe_unused]] std::stringstream &ss) const
{
    ss << AssemblerName();
}

void ObjectType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << NameToDescriptor(AssemblerName());
}

void ObjectType::ToDebugInfoSignatureType(std::stringstream &ss) const
{
    ss << compiler::Signatures::GENERIC_BEGIN;
    ss << AssemblerName();
    ss << compiler::Signatures::GENERIC_END;
}

ir::TSTypeParameterDeclaration *ObjectType::GetTypeParams() const
{
    if (HasObjectFlag(ObjectFlags::ENUM) || !HasTypeFlag(TypeFlag::GENERIC)) {
        return nullptr;
    }

    if (HasObjectFlag(ObjectFlags::CLASS)) {
        ES2PANDA_ASSERT(declNode_->IsClassDefinition() && declNode_->AsClassDefinition()->TypeParams());
        return declNode_->AsClassDefinition()->TypeParams();
    }

    ES2PANDA_ASSERT(declNode_->IsTSInterfaceDeclaration() && declNode_->AsTSInterfaceDeclaration()->TypeParams());
    return declNode_->AsTSInterfaceDeclaration()->TypeParams();
}

bool ObjectType::IsSameBasedGeneric(TypeRelation *relation, Type const *other) const
{
    return const_cast<ObjectType *>(this)->IdenticalUptoTypeArguments(relation, const_cast<Type *>(other));
}

void ObjectType::Iterate(const TypeTraverser &func) const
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
