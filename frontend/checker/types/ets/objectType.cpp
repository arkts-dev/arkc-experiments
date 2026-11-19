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
#include "checker/objectMembers.h"
#include "checker/types/ets/methodType.h"

namespace ark::es2panda::checker {

static PropertySearchFlags UpdateMethodSearchFlags(const PropertySearchFlags &flags);

bool ObjectType::IsGlobalObjectType() const noexcept
{
    // An unfinished class or parentless interface is not the root Object.
    // Its header can still gain a parent, so using absence of a parent here
    // would make readonly subtype answers depend on construction order.
    auto *root = Domain().GlobalTypes()->GlobalObjectType();
    return root != nullptr && GetConstOriginalBaseType() == root->AsObjectType()->GetConstOriginalBaseType();
}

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
        ES2PANDA_ASSERT(!HasObjectFlag(ObjectFlags::RESOLVED_INTERFACES));
        auto *updated = allocator_->New<ArenaVector<ObjectType *>>(*interfaces_);
        updated->push_back(interfaceType);
        interfaces_ = updated;
    }
}

void ObjectType::SetSuperType(ObjectType *super)
{
    CheckDomain(super);
    ES2PANDA_ASSERT(!IsHeaderComplete() || superType_ == super);
    ES2PANDA_ASSERT(superType_ == nullptr || superType_ == super);
    superType_ = super;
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

void ObjectType::CollectPrecedingMethodsBeforeOverloadDecl(Checker *checker, std::vector<Signature const *> &signatures, util::StringView name,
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

bool ObjectType::IsSignatureInherited(Signature const *signature)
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

void ObjectType::CollectInheritedOverloadSignatures(Checker *checker, std::vector<Signature const *> &signatures, const util::StringView &name,
                                                    PropertySearchFlags flags,
                                                    const std::vector<varbinder::LocalVariable *> &overloadVars) const
{
    auto methodFlags = ComputeOverloadMethodFlags(flags);
    auto declFlags = UpdateOverloadDeclarationSearchFlags(flags);

    std::vector<Signature const *> sameNameSignatures;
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
    std::vector<Signature const *> signatures;
    auto *overloadDeclaration = SearchFieldsDecls(checker, name, UpdateOverloadDeclarationSearchFlags(flags));
    std::vector<varbinder::LocalVariable *> inheritedOverloadVars;
    if (overloadDeclaration == nullptr) {
        CollectInheritedOverloadDecls(checker, inheritedOverloadVars, name, UpdateOverloadDeclarationSearchFlags(flags));
    }
    auto *inheritedDecl = inheritedOverloadVars.empty() ? nullptr : inheritedOverloadVars.front();
    auto *effectiveDecl = (overloadDeclaration != nullptr) ? overloadDeclaration : inheritedDecl;

    if (Checker::IsVariableOverloadDeclaration(overloadDeclaration)) {
        CollectSignaturesFromOverloadDeclaration(checker, signatures, flags, overloadDeclaration, false);
    } else if (inheritedDecl != nullptr) {
        CollectInheritedOverloadSignatures(checker, signatures, name, flags, inheritedOverloadVars);
    } else {
        auto syntheticFlags = effectiveDecl != nullptr ? UpdateOverloadDeclarationSearchFlags(flags) : flags;
        CollectSignaturesForSyntheticType(checker, signatures, name, syntheticFlags);
    }

    if (signatures.empty()) {
        return nullptr;
    }

    auto variableFlags = varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::METHOD;
    if (effectiveDecl != nullptr) {
        variableFlags |= varbinder::VariableFlags::OVERLOAD;
    }
    auto *res = allocator_->New<varbinder::LocalVariable>(variableFlags);
    if (effectiveDecl != nullptr) {
        res->Reset(effectiveDecl->Declaration(), res->Flags());
    }
    ES2PANDA_ASSERT(checker != nullptr);
    auto *funcType = Allocator()->New<MethodType>(
        checker->Types(), name, ArenaVector<Signature const *>(signatures.begin(), signatures.end(), Allocator()->Adapter()));
    ES2PANDA_ASSERT(funcType != nullptr);
    ES2PANDA_ASSERT(res != nullptr);
    res->SetTsType(funcType);
    funcType->SetVariable(res);


    return res;
}

// Override selection follows declaration ancestry and Ark parameter/result variance.
// Covariant results do not introduce another source overload of the same method.
static bool MergeOverriddenSignature(std::vector<Signature const *> &signatures, Signature const *sigToInsert,
                                     TypeRelation *relation)
{
    for (auto *&sigToReplace : signatures) {
        // Distinct overloads declared by the same owner never override each other.
        if (sigToReplace->Owner()->GetDeclNode() == sigToInsert->Owner()->GetDeclNode() ||
            sigToReplace->ArgCount() != sigToInsert->ArgCount()) {
            continue;
        }
        if (IsDerivedFromDeclaration(sigToReplace->Owner(), sigToInsert->Owner()->GetDeclNode()) &&
            checker::SignatureCanOverride(relation, sigToInsert, sigToReplace)) {
            // Already overridden by a subtype's signature
            return true;
        }
        if (IsDerivedFromDeclaration(sigToInsert->Owner(), sigToReplace->Owner()->GetDeclNode()) &&
            checker::SignatureCanOverride(relation, sigToReplace, sigToInsert)) {
            sigToReplace = sigToInsert;
            return true;
        }
    }

    return false;
}

void ObjectType::AddSignatureFromFunction(std::vector<Signature const *> &signatures, PropertySearchFlags flags,
                                          Checker *checker, varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->TsType()->IsMethodType()) {
        return;
    }

    for (auto *it : found->TsType()->AsMethodType()->CallSignatures()) {
        if (std::find(signatures.begin(), signatures.end(), it) != signatures.end()) {
            continue;
        }
        if (((flags & PropertySearchFlags::IGNORE_ABSTRACT) != 0) && it->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
            continue;
        }
        if (MergeOverriddenSignature(signatures, it, checker->Relation())) {
            continue;
        }
        signatures.emplace_back(it);
    }
}

void ObjectType::AddSignatureFromOverload(Checker *checker, std::vector<Signature const *> &signatures, PropertySearchFlags flags,
                                          varbinder::LocalVariable *found) const
{
    if (found == nullptr || !found->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
        return;
    }

    CollectSignaturesFromOverloadDeclaration(checker, signatures, flags, found, false);
}

void ObjectType::CollectSignaturesFromOverloadDeclaration(Checker *checker, std::vector<Signature const *> &signatures,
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
        AddSignatureFromConstructor(checker, signatures, overloadVar);
        return;
    }

    auto methodFlags = ComputeOverloadMethodFlags(flags);
    std::vector<Signature const *> methodSignatures;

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

void ObjectType::AddSignatureFromConstructor(Checker *checker, std::vector<Signature const *> &signatures,
                                             varbinder::LocalVariable *found) const
{
    auto *overloadDeclaration = found->Declaration()->Node()->AsOverloadDeclaration();
    for (auto *method : overloadDeclaration->OverloadedList()) {
        util::StringView orderConstructorName = method->AsIdentifier()->Name();

        // Constructor will lowering to multiple Constructor if have rest parameters or optional parameters.
        // Need to modify RestTupleConstructionPhase.
        std::vector<Signature const *> matches;
        std::copy_if(ConstructSignatures(checker).begin(), ConstructSignatures(checker).end(),
                     std::back_inserter(matches), [orderConstructorName](Signature const *sig) {
                         return sig->Function()->Id()->Name() == orderConstructorName;
                     });

        if (!matches.empty()) {
            std::copy(matches.begin(), matches.end(), std::back_inserter(signatures));
        }
    }
}

varbinder::LocalVariable *ObjectType::CollectSignaturesForSyntheticType(Checker *checker, std::vector<Signature const *> &signatures,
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
    for (size_t i = 0; i < static_cast<size_t>(PropertyType::COUNT); ++i) {
        for (const auto &[name, property] : Properties(checker, static_cast<PropertyType>(i))) {
            (void)name;
            cb(property);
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

bool ObjectType::IsBoxedPrimitive() const
{
    if (this->IsEnumType()) {
        return false;
    }

    return this->IsUnboxableObject();
}

Signature const *ObjectType::GetFunctionalInterfaceInvokeSignature(Checker *checker) const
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
    ES2PANDA_ASSERT(invoke != nullptr && invoke->TsType() != nullptr && invoke->TsType()->IsMethodType());
    auto const &signatures = invoke->TsType()->AsMethodType()->CallSignatures();
    // The selected builtin invoke operation has one declared shape. There is no
    // overload selection here: each arity/rest form has its own operation name.
    ES2PANDA_ASSERT(signatures.size() == 1U);
    return signatures.front();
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

void ObjectType::InitializeApplication(TypeRelation *const relation, ObjectType *const copiedType,
                                       std::vector<Type *> &&newTypeArgs)
{
    ES2PANDA_ASSERT(copiedType != nullptr);
    copiedType->SetVariable(variable_);

    auto *memberBase = copiedType->GetBaseType();

    auto typeArgs = ArenaVector<Type *>(relation->GetChecker()->Allocator()->Adapter());
    for (auto *const type : newTypeArgs) {
        typeArgs.emplace_back(type);
    }

    auto const &baseTypeParams = memberBase->TypeArguments();
    copiedType->effectiveSubstitution_ = ComputeEffectiveSubstitution(relation, baseTypeParams, typeArgs);

    copiedType->SetTypeArguments(std::move(typeArgs));
}

static std::string TypeArgumentKey(std::vector<Type *> const &arguments)
{
    std::stringstream key;
    for (auto *argument : arguments)
        key << ':' << argument;
    return key.str();
}

ObjectType *ObjectType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    if (projection_ != nullptr) {
        auto *checker = relation->GetChecker();
        auto *source = projection_->source->Substitute(relation, substitution);
        if (source == projection_->source) {
            return this;
        }
        Type *result = source;
        if (projection_->removeNullish) {
            result = checker->HandleRequiredType(result);
        }
        if (IsPartial()) {
            result = checker->CreatePartialType(result);
            if (projection_->removeNullish && !projection_->optional) {
                result = checker->HandleRequiredType(result);
            }
        }
        if (HasTypeFlag(TypeFlag::READONLY)) {
            result = checker->GetReadonlyType(result);
        }
        return result->AsObjectType();
    }
    auto *const base = GetOriginalBaseType();

    std::vector<Type *> newTypeArgs {};
    const bool anyChange = SubstituteTypeArgs(relation, newTypeArgs, substitution);
    if (!anyChange) {
        return this;
    }

    auto checker = relation->GetChecker();

    auto *cacheSource = base;
    auto hash = TypeArgumentKey(newTypeArgs);
    if (auto *instance = checker->Types().FindObjectInstantiation(cacheSource, hash); instance != nullptr) {
        return instance;
    }

    if (!relation->GetChecker()->ExpansionContext()->CanExpand(base)) {
        return this;
    }
    TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), base};

    auto flags = static_cast<ObjectFlags>(flags_ & ~ObjectFlags::RESOLVED_HEADER);
    auto const copiedType = checker->CreateObjectType(declNode_, flags, nullptr, false, base);
    InitializeApplication(relation, copiedType, std::move(newTypeArgs));

    checker->Types().CacheObjectInstantiation(cacheSource, hash, copiedType);

    auto *declaration = copiedType->GetBaseType();
    if (declaration == this) {
        ConstructObjectHeader(checker, declaration, copiedType, *substitution);
    } else {
        auto headerSubstitution = *substitution;
        for (auto const &[parameter, argument] :
             Checker::ArenaSubstitutionToSubstitution(copiedType->effectiveSubstitution_)) {
            headerSubstitution.insert_or_assign(parameter, argument);
        }
        ConstructObjectHeader(checker, declaration, copiedType, headerSubstitution);
    }
    return copiedType;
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

ObjectType::PropertyMap const &ObjectType::Properties(Checker *checker, PropertyType kind) const
{
    return ObjectMemberQuery(checker).Properties(this, kind);
}

ArenaVector<Signature const *> const &ObjectType::ConstructSignatures(Checker *checker) const
{
    return ObjectMemberQuery(checker).Constructors(this);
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

ir::TSTypeParameterDeclaration *ObjectType::GetTypeParams() const
{
    if (HasObjectFlag(ObjectFlags::ENUM) || declNode_ == nullptr) {
        return nullptr;
    }

    if (HasObjectFlag(ObjectFlags::CLASS)) {
        ES2PANDA_ASSERT(declNode_->IsClassDefinition());
        return declNode_->AsClassDefinition()->TypeParams();
    }

    ES2PANDA_ASSERT(declNode_->IsTSInterfaceDeclaration());
    return declNode_->AsTSInterfaceDeclaration()->TypeParams();
}

bool ObjectType::IsSameBasedGeneric([[maybe_unused]] TypeRelation *relation, Type const *other) const
{
    return other->IsObjectType() && GetDeclNode() == other->AsObjectType()->GetDeclNode();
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
