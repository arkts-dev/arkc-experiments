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
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "ir/base/classDefinition.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "objectType.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {

bool ObjectType::IsLiteralClass() const
{
    return declNode_ != nullptr && declNode_->IsClassDefinition() && declNode_->AsClassDefinition()->IsLiteralClass();
}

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

struct ObjectType::Lookup {
    Checker *checker;
    util::StringView name;
    PropertySearchFlags flags;
    ir::AstNode const *use;

    bool CanSeePrivate(ObjectType const *owner) const
    {
        return use != nullptr && util::Helpers::GetContainingTypeDeclaration(use) == owner->GetDeclNode();
    }

    varbinder::LocalVariable *Own(ObjectType const *owner, PropertyType kind) const
    {
        auto *member = owner->GetOwnProperty(checker, kind, name);
        if (member == nullptr) {
            return nullptr;
        }
        // Overloads can have different visibility even when they share one binding.
        auto *type = member->TsType();
        if (type != nullptr && type->IsMethodType()) {
            auto const &signatures = type->AsMethodType()->CallSignatures();
            if (!signatures.empty() && std::all_of(signatures.begin(), signatures.end(), [](auto *sig) {
                    return sig->HasSignatureFlag(SignatureFlags::PRIVATE);
                }) && !CanSeePrivate(owner)) {
                return nullptr;
            }
        } else if (member->HasFlag(varbinder::VariableFlags::PRIVATE) && !CanSeePrivate(owner)) {
            return nullptr;
        }
        return member;
    }

    varbinder::LocalVariable *OwnMethod(ObjectType const *owner) const
    {
        if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
            if (auto *method = Own(owner, PropertyType::INSTANCE_METHOD); method != nullptr) {
                return method;
            }
        }
        return (flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0 ? Own(owner, PropertyType::STATIC_METHOD) : nullptr;
    }

    void Collect(ObjectType const *owner, std::vector<Signature const *> &signatures) const;
    varbinder::LocalVariable *Methods(ObjectType const *owner) const;
};

varbinder::LocalVariable *ObjectType::GetProperty(Checker *checker, util::StringView name, PropertySearchFlags flags,
                                                  ir::AstNode const *use) const
{
    Lookup lookup {checker, name, flags, use};
    constexpr std::pair<PropertySearchFlags, PropertyType> fields[] = {
        {PropertySearchFlags::SEARCH_INSTANCE_FIELD, PropertyType::INSTANCE_FIELD},
        {PropertySearchFlags::SEARCH_STATIC_FIELD, PropertyType::STATIC_FIELD},
        {PropertySearchFlags::SEARCH_INSTANCE_DECL, PropertyType::INSTANCE_DECL},
        {PropertySearchFlags::SEARCH_STATIC_DECL, PropertyType::STATIC_DECL},
    };
    for (auto [flag, kind] : fields) {
        if ((flags & flag) != 0) {
            if (auto *field = lookup.Own(this, kind); field != nullptr) {
                return field;
            }
        }
    }

    // Public inherited storage takes precedence over an interface default.
    if ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0 &&
        (flags & PropertySearchFlags::SEARCH_INSTANCE_FIELD) != 0 &&
        (flags & (PropertySearchFlags::IS_GETTER | PropertySearchFlags::IS_SETTER)) != 0) {
        for (auto *owner = this; owner->superType_ != nullptr; owner = owner->superType_) {
            if (lookup.OwnMethod(owner) != nullptr) {
                break;
            }
            auto *field = lookup.Own(owner->superType_, PropertyType::INSTANCE_FIELD);
            if (field != nullptr) {
                if (field->HasFlag(varbinder::VariableFlags::PUBLIC)) {
                    return field;
                }
                break;
            }
        }
    }
    if ((flags & PropertySearchFlags::SEARCH_METHOD) != 0) {
        if (auto *method = lookup.Methods(this); method != nullptr) {
            return method;
        }
    }
    if ((flags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0 &&
        ((flags & PropertySearchFlags::SEARCH_INSTANCE) != 0 || (flags & PropertySearchFlags::SEARCH_STATIC) == 0)) {
        for (auto *interface : Interfaces()) {
            if (auto *member = interface->GetProperty(checker, name, flags, use); member != nullptr) {
                return member;
            }
        }
    }
    if ((flags & PropertySearchFlags::SEARCH_IN_BASE) != 0 && superType_ != nullptr) {
        return superType_->GetProperty(checker, name, flags, use);
    }
    return nullptr;
}

bool ObjectType::IsPropertyInherited(Checker *checker, const varbinder::Variable *var)
{
    if (var->HasFlag(varbinder::VariableFlags::PRIVATE)) {
        return GetProperty(checker, var->Name(), PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL,
                           GetDeclNode()) == var;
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

bool ObjectType::IsSignatureInherited(Signature const *signature) const
{
    if (!signature->HasSignatureFlag(SignatureFlags::PRIVATE | SignatureFlags::PROTECTED)) {
        return true;
    }
    // Access belongs to the declaring class, independent of its type arguments.
    auto *owner = signature->Owner();
    return GetDeclNode() == owner->GetDeclNode() ||
           (signature->HasSignatureFlag(SignatureFlags::PROTECTED) && IsDescendantOf(owner));
}

bool ObjectType::IsDescendantOf(const ObjectType *ascendant) const
{
    for (auto *base = SuperType(); base != nullptr; base = base->SuperType()) {
        if (base->GetDeclNode() == ascendant->GetDeclNode()) {
            return true;
        }
    }
    return false;
}

varbinder::LocalVariable *ObjectType::Lookup::Methods(ObjectType const *owner) const
{
    if ((flags & PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION) != 0) {
        return OwnMethod(owner);
    }
    std::vector<Signature const *> signatures;
    Collect(owner, signatures);
    if (signatures.empty()) {
        // Keep a rejected header's error binding to avoid a second diagnostic.
        auto *declared = OwnMethod(owner);
        return declared != nullptr && declared->TsType()->IsTypeError() ? declared : nullptr;
    }

    auto *allocator = owner->Allocator();
    auto *res = allocator->New<varbinder::LocalVariable>(
        varbinder::VariableFlags::SYNTHETIC | varbinder::VariableFlags::METHOD);
    ES2PANDA_ASSERT(checker != nullptr);
    auto *funcType = allocator->New<MethodType>(
        checker->Types(), name, ArenaVector<Signature const *>(signatures.begin(), signatures.end(), allocator->Adapter()));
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

void ObjectType::Lookup::Collect(ObjectType const *owner, std::vector<Signature const *> &signatures) const
{
    auto add = [&](PropertyType kind) {
        auto *found = owner->GetOwnProperty(checker, kind, name);
        if (found == nullptr || !found->TsType()->IsMethodType()) {
            return;
        }
        for (auto *sig : found->TsType()->AsMethodType()->CallSignatures()) {
            // A private signature must never suppress an inherited overload.
            if (sig->HasSignatureFlag(SignatureFlags::PRIVATE) && !CanSeePrivate(owner)) {
                continue;
            }
            if ((flags & PropertySearchFlags::IGNORE_ABSTRACT) != 0 && sig->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
                continue;
            }
            if (std::find(signatures.begin(), signatures.end(), sig) == signatures.end() &&
                !MergeOverriddenSignature(signatures, sig, checker->Relation())) {
                signatures.emplace_back(sig);
            }
        }
    };

    if ((flags & PropertySearchFlags::SEARCH_STATIC_METHOD) != 0) {
        add(PropertyType::STATIC_METHOD);
    }
    if ((flags & PropertySearchFlags::SEARCH_INSTANCE_METHOD) != 0) {
        add(PropertyType::INSTANCE_METHOD);
    }
    if (owner->superType_ != nullptr && (flags & PropertySearchFlags::SEARCH_IN_BASE) != 0) {
        Collect(owner->superType_, signatures);
    }
    if ((flags & PropertySearchFlags::SEARCH_IN_INTERFACES) != 0) {
        for (auto *interface : owner->Interfaces()) {
            Collect(interface, signatures);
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

varbinder::LocalVariable *ObjectType::GetOwnProperty(Checker *checker, PropertyType kind, util::StringView name) const
{
    ObjectMemberQuery members(checker);
    auto const &bindings = members.Bindings(this, kind);
    auto found = bindings.find(name);
    if (found == bindings.end()) {
        return nullptr;
    }
    members.ResolveBinding(this, found->second);
    return found->second;
}

ObjectType::PropertyMap const &ObjectType::Properties(Checker *checker, PropertyType kind) const
{
    ObjectMemberQuery members(checker);
    auto const &bindings = members.Bindings(this, kind);
    for (auto const &[_, binding] : bindings) {
        members.ResolveBinding(this, binding);
    }
    return bindings;
}

ArenaVector<Signature const *> const &ObjectType::ConstructSignatures(Checker *checker) const
{
    return ObjectMemberQuery(checker).Constructors(this);
}

Span<Signature const *const> ObjectType::LookupConstructors(Checker *checker, ir::AstNode const *use) const
{
    auto const &all = ConstructSignatures(checker);
    // Only the empty entry, when present, is a positional constructor.
    if (IsLiteralClass()) {
        return !all.empty() && all.front()->ArgCount() == 0 ? Span<Signature const *const>(all.data(), 1U)
                                                            : Span<Signature const *const>();
    }
    auto isPrivate = [](Signature const *sig) { return sig->HasSignatureFlag(SignatureFlags::PRIVATE); };
    auto const hidden = std::count_if(all.begin(), all.end(), isPrivate);
    if (hidden == 0 || util::Helpers::GetContainingTypeDeclaration(use) == GetDeclNode()) {
        return {all.data(), all.size()};
    }
    if (static_cast<size_t>(hidden) == all.size()) {
        return {};
    }
    auto const count = all.size() - hidden;
    auto *visible = allocator_->New<Signature const *[]>(count);
    std::remove_copy_if(all.begin(), all.end(), visible, isPrivate);
    return {visible, count};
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
