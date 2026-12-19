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
#include "checker/declarations.h"
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "ir/base/methodDefinition.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "objectType.h"

namespace ark::es2panda::checker {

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
        res = GetOwnProperty(checker, PropertyType::INSTANCE_FIELD, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_FIELD) != 0)) {
        res = GetOwnProperty(checker, PropertyType::STATIC_FIELD, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_INSTANCE_DECL) != 0)) {
        res = GetOwnProperty(checker, PropertyType::INSTANCE_DECL, name);
    }

    if (res == nullptr && ((flags & PropertySearchFlags::SEARCH_STATIC_DECL) != 0)) {
        res = GetOwnProperty(checker, PropertyType::STATIC_DECL, name);
    }

    return res;
}

varbinder::LocalVariable *ObjectType::SearchOwnMethod(Checker *checker, util::StringView name, PropertySearchFlags flags) const
{
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        if (auto *res = GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, name); res != nullptr) {
            return res;
        }
    }

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        if (auto *res = GetOwnProperty(checker, PropertyType::STATIC_METHOD, name); res != nullptr) {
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

varbinder::LocalVariable *ObjectType::CreateSyntheticVarFromEverySignature(Checker *checker, const util::StringView &name,
                                                                           PropertySearchFlags flags) const
{
    std::vector<Signature const *> signatures;
    CollectSignaturesForSyntheticType(checker, signatures, name, flags);
    if (signatures.empty()) {
        // A rejected header still declares this member. Preserve its error
        // binding instead of reporting that the declared method does not exist.
        auto *declared = SearchOwnMethod(checker, name, flags);
        return declared != nullptr && declared->TsType()->IsTypeError() ? declared : nullptr;
    }

    auto *res = allocator_->New<varbinder::LocalVariable>(
        varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::METHOD);
    ES2PANDA_ASSERT(checker != nullptr);
    auto *funcType = Allocator()->New<MethodType>(
        checker->Types(), name, ArenaVector<Signature const *>(signatures.begin(), signatures.end(), Allocator()->Adapter()));
    ES2PANDA_ASSERT(funcType != nullptr);
    ES2PANDA_ASSERT(res != nullptr);
    res->SetTsType(funcType);
    funcType->SetVariable(res);

    return res;
}

// Only matching parameter lists can override an inherited method.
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
            checker::MethodCanOverride(relation->GetChecker(), sigToInsert, sigToReplace)) {
            // Already overridden by a subtype's signature
            return true;
        }
        if (IsDerivedFromDeclaration(sigToInsert->Owner(), sigToReplace->Owner()->GetDeclNode()) &&
            checker::MethodCanOverride(relation->GetChecker(), sigToReplace, sigToInsert)) {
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

void ObjectType::CollectSignaturesForSyntheticType(Checker *checker, std::vector<Signature const *> &signatures,
                                                                        const util::StringView &name,
                                                                        PropertySearchFlags flags) const
{

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        auto *found = GetOwnProperty(checker, PropertyType::STATIC_METHOD, name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        auto *found = GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, name);
        AddSignatureFromFunction(signatures, flags, checker, found);
    }

    if (superType_ != nullptr && ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0)) {
        superType_->CollectSignaturesForSyntheticType(checker, signatures, name, flags);
    }

    if ((flags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        for (auto *interface : Interfaces()) {
            interface->CollectSignaturesForSyntheticType(checker, signatures, name, flags);
        }
    }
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

std::vector<varbinder::LocalVariable *> ObjectType::Methods(Checker *checker) const
{
    std::vector<varbinder::LocalVariable *> methods;
    for (const auto &[_, prop] : InstanceMethods(checker)) {
        (void)_;
        methods.push_back(prop);
    }

    for (const auto &[_, prop] : StaticMethods(checker)) {
        (void)_;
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

void ObjectType::InitializeApplication(TypeRelation *const relation, ObjectType *const copiedType,
                                       std::vector<Type *> &&newTypeArgs)
{
    ES2PANDA_ASSERT(copiedType != nullptr);
    copiedType->SetVariable(variable_);

    auto typeArgs = ArenaVector<Type *>(relation->GetChecker()->Allocator()->Adapter());
    for (auto *const type : newTypeArgs) {
        typeArgs.emplace_back(type);
    }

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

    std::vector<Type *> newTypeArgs {};
    const bool anyChange = SubstituteTypeArgs(relation, newTypeArgs, substitution);
    if (!anyChange) {
        return this;
    }

    return ApplyTypeArguments(relation, std::move(newTypeArgs), *substitution,
                              IsResizableArrayType() && HasTypeFlag(TypeFlag::READONLY));
}

ObjectType *ObjectType::ApplyTypeArguments(TypeRelation *relation, std::vector<Type *> &&arguments,
                                          Substitution const &substitution, bool readonlyArray)
{
    auto *checker = relation->GetChecker();
    auto *base = GetOriginalBaseType();
    auto hash = TypeArgumentKey(arguments);
    if (readonlyArray) {
        hash += ":readonly";
    }
    if (auto *instance = checker->Types().FindObjectInstantiation(base, hash); instance != nullptr) {
        return instance;
    }

    auto flags = static_cast<ObjectFlags>(flags_ & ~ObjectFlags::RESOLVED_HEADER);
    auto const copiedType = checker->CreateObjectType(declNode_, flags, base, readonlyArray);
    InitializeApplication(relation, copiedType, std::move(arguments));

    checker->Types().CacheObjectInstantiation(base, hash, copiedType);

    auto *declaration = copiedType->GetBaseType();
    auto headerSubstitution = substitution;
    for (auto const &[parameter, argument] : BuildApplicationSubstitution(copiedType)) {
        headerSubstitution.insert_or_assign(parameter, argument);
    }
    ConstructObjectHeader(checker, declaration, copiedType, headerSubstitution);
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

static void ResolveMethod(Checker *checker, ObjectType const *object, varbinder::LocalVariable *binding)
{
    if (binding->TsType() != nullptr) {
        return;
    }
    auto *method = binding->Declaration()->Node()->AsMethodDefinition();
    ScopeContext scope(checker, method->Id()->Variable()->GetScope());
    auto *type = BuildMethodSignature(checker, method);
    method->SetTsType(type);
    if (object->GetBaseType() != nullptr && object->GetBaseType() != object) {
        auto substitution = BuildApplicationSubstitution(object);
        type = type->Substitute(checker->Relation(), &substitution);
    }
    binding->SetTsType(type);
}

varbinder::LocalVariable *ObjectType::GetOwnProperty(Checker *checker, PropertyType kind, util::StringView name) const
{
    auto const &bindings = ObjectMemberQuery(checker).Bindings(this, kind);
    auto found = bindings.find(name);
    if (found == bindings.end()) {
        return nullptr;
    }
    if (kind == PropertyType::INSTANCE_METHOD || kind == PropertyType::STATIC_METHOD) {
        ResolveMethod(checker, this, found->second);
    }
    return found->second;
}

ObjectType::PropertyMap const &ObjectType::Properties(Checker *checker, PropertyType kind) const
{
    auto const &bindings = ObjectMemberQuery(checker).Bindings(this, kind);
    if (kind == PropertyType::INSTANCE_METHOD || kind == PropertyType::STATIC_METHOD) {
        for (auto const &[_, binding] : bindings) {
            ResolveMethod(checker, this, binding);
        }
    }
    return bindings;
}

ArenaVector<Signature const *> const &ObjectType::ConstructSignatures(Checker *checker) const
{
    return ObjectMemberQuery(checker).Constructors(this);
}

void ObjectType::AddReExport(ObjectType *target)
{
    if (reExports_ == nullptr) {
        reExports_ = allocator_->New<ArenaVector<ObjectType *>>(allocator_->Adapter());
    }
    if (std::find(reExports_->begin(), reExports_->end(), target) == reExports_->end()) {
        reExports_->push_back(target);
    }
}

Span<ObjectType *const> ObjectType::ReExports() const
{
    return reExports_ == nullptr ? Span<ObjectType *const> {} : Span<ObjectType *const> {*reExports_};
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
