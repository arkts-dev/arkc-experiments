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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_OBJECT_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_OBJECT_TYPE_H

#include "checker/types/type.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/signature.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "varbinder/scope.h"
#include "ir/base/classDefinition.h"

namespace ark::es2panda::checker {
class Checker;
class DeclarationTypeContext;
class GlobalTypeContext;
using PropertyProcesser = std::function<varbinder::LocalVariable *(varbinder::LocalVariable *, Type *)>;

inline constexpr auto *PARTIAL_CLASS_PREFIX = "%%partial-";

class ObjectType : public Type {
public:
    using PropertyMap = ArenaUnorderedMap<util::StringView, EPtr<varbinder::LocalVariable>>;
    using InstantiationMap = ArenaUnorderedMap<util::StringView, EPtr<ObjectType>>;
    using PropertyTraverser = std::function<void(const varbinder::LocalVariable *)>;
    using PropertyHolder = std::array<EPtr<PropertyMap>, static_cast<size_t>(PropertyType::COUNT)>;

    explicit ObjectType(ArenaAllocator *allocator, util::StringView name, util::StringView internalName,
                        ir::AstNode *declNode, ObjectFlags flags)
        : ObjectType(allocator, name, internalName, std::make_tuple(declNode, flags, nullptr),
                     std::make_index_sequence<static_cast<size_t>(PropertyType::COUNT)> {})
    {
    }

    explicit ObjectType(ArenaAllocator *allocator, util::StringView name, util::StringView internalName,
                        std::tuple<ir::AstNode *, ObjectFlags, TypeRelation *> info)
        : ObjectType(allocator, name, internalName, info,
                     std::make_index_sequence<static_cast<size_t>(PropertyType::COUNT)> {})
    {
    }

    void AddConstructSignature(Signature *signature)
    {
        constructSignatures_.push_back(signature);
        propertiesInstantiated_ = true;
    }

    void AddConstructSignature(const ArenaVector<Signature *> &signatures) const
    {
        constructSignatures_.insert(constructSignatures_.end(), signatures.begin(), signatures.end());
        propertiesInstantiated_ = true;
    }

    void AddInterface(ObjectType *interfaceType);
    void SetSuperType(ObjectType *super);

    void SetTypeArguments(ArenaVector<Type *> &&typeArgs)
    {
#ifndef NDEBUG
        for (auto const &t : typeArgs) {
            ES2PANDA_ASSERT(t->IsReferenceType());
        }
#endif
        typeArguments_ = std::move(typeArgs);
    }

    void SetEnclosingType(ObjectType *enclosingType)
    {
        enclosingType_ = enclosingType;
    }

    PropertyMap &InstanceMethods(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::INSTANCE_METHOD);
        return *properties_[static_cast<size_t>(PropertyType::INSTANCE_METHOD)];
    }

    PropertyMap &InstanceFields(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::INSTANCE_FIELD);
        return *properties_[static_cast<size_t>(PropertyType::INSTANCE_FIELD)];
    }

    PropertyMap &InstanceDecls(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::INSTANCE_DECL);
        return *properties_[static_cast<size_t>(PropertyType::INSTANCE_DECL)];
    }

    PropertyMap &StaticMethods(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::STATIC_METHOD);
        return *properties_[static_cast<size_t>(PropertyType::STATIC_METHOD)];
    }

    PropertyMap &StaticFields(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::STATIC_FIELD);
        return *properties_[static_cast<size_t>(PropertyType::STATIC_FIELD)];
    }

    PropertyMap &StaticDecls(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(PropertyType::STATIC_DECL);
        return *properties_[static_cast<size_t>(PropertyType::STATIC_DECL)];
    }

    const ArenaVector<Type *> &TypeArguments() const
    {
        return typeArguments_;
    }

    const ArenaVector<Signature *> &ConstructSignatures(Checker *checker) const
    {
        EnsurePropertiesInstantiated(checker);
        return constructSignatures_;
    }

    ArenaVector<Signature *> &ConstructSignatures(Checker *checker)
    {
        EnsurePropertiesInstantiated(checker);
        return constructSignatures_;
    }

    const ArenaVector<ObjectType *> &Interfaces() const
    {
        EnsureInterfacesInitialized();
        return *interfaces_;
    }

    const ArenaVector<ObjectType *> &Interfaces()
    {
        EnsureInterfacesInitialized();
        return *interfaces_;
    }

    ir::AstNode *GetDeclNode() const
    {
        return declNode_;
    }

    const ObjectType *SuperType() const
    {
        return superType_;
    }

    ObjectType *SuperType()
    {
        return superType_;
    }

    const ObjectType *EnclosingType() const
    {
        return enclosingType_;
    }

    ObjectType *EnclosingType()
    {
        return enclosingType_;
    }

    ObjectType *OutermostClass()
    {
        auto *iter = &*enclosingType_;

        while (iter != nullptr && iter->EnclosingType() != nullptr) {
            iter = iter->EnclosingType();
        }

        return iter;
    }

    void SetBaseType(ObjectType *baseType)
    {
        baseType_ = baseType;
    }

    ObjectType *GetBaseType() noexcept
    {
        return baseType_;
    }

    const ObjectType *GetBaseType() const noexcept
    {
        return baseType_;
    }

    const ArenaSet<ObjectType *> &TransitiveSupertypes() const noexcept
    {
        return *transitiveSupertypes_;
    }

    ObjectType const *GetConstOriginalBaseType() const noexcept;

    ObjectType *GetOriginalBaseType() const noexcept
    {
        return const_cast<ObjectType *>(GetConstOriginalBaseType());
    }

    bool IsGlobalObjectType() const noexcept
    {
        return superType_ == nullptr && !IsNotBaseObject();
    }

    bool IsNotBaseObject() const noexcept
    {
        auto asmType = AssemblerName();
        return asmType == compiler::Signatures::NULL_ASSEMBLY_TYPE;
    }

    bool IsPropertyInherited(Checker *checker, const varbinder::Variable *var);

    bool IsPropertyOfAscendant(Checker *checker, const varbinder::Variable *var) const;

    bool IsSignatureInherited(Signature *signature);

    bool IsDescendantOf(const ObjectType *ascendant) const;

    util::StringView Name() const
    {
        return name_;
    }

    util::StringView AssemblerName() const;

    ObjectFlags GetObjectFlags() const
    {
        return flags_;
    }

    void AddObjectFlag(ObjectFlags flag)
    {
        flags_ |= flag;
    }

    void RemoveObjectFlag(ObjectFlags flag)
    {
        flags_ &= ~flag;
    }

    bool HasObjectFlag(ObjectFlags flag) const
    {
        return (flags_ & flag) != 0;
    }

    bool IsInterface() const
    {
        return HasObjectFlag(ObjectFlags::INTERFACE);
    }

    bool IsStringLiteralType() const
    {
        return superType_ != nullptr && superType_->IsObjectType() && superType_->HasObjectFlag(ObjectFlags::STRING);
    }

    FunctionType *GetFunctionalInterfaceInvokeType(Checker *checker) const;

    ObjectFlags BuiltInKind() const
    {
        return static_cast<checker::ObjectFlags>(flags_ & ObjectFlags::BUILTIN_TYPE);
    }

    ObjectFlags UnboxableKind() const
    {
        return static_cast<checker::ObjectFlags>(flags_ & ObjectFlags::UNBOXABLE_TYPE);
    }

    ObjectType *GetTypeInstantiation(Checker *checker, std::string const &hash);

    ir::TSTypeParameterDeclaration *GetTypeParams() const;

    varbinder::Scope *GetTypeArgumentScope() const
    {
        auto *typeParams = GetTypeParams();
        if (typeParams == nullptr) {
            return nullptr;
        }
        return typeParams->Scope();
    }

    void InsertTypeInstantiation(Checker *checker, std::string &hash, ObjectType *value);

    template <PropertyType TYPE>
    varbinder::LocalVariable *GetOwnProperty(Checker *checker, const util::StringView name) const
    {
        EnsurePropertiesInstantiated(checker);
        EnsurePropertyMapInitialized(TYPE);
        auto found = properties_[static_cast<size_t>(TYPE)]->find(name);
        if (found != properties_[static_cast<size_t>(TYPE)]->end()) {
            return found->second;
        }
        return nullptr;
    }

    template <PropertyType TYPE>
    void AddProperty(varbinder::LocalVariable *prop) const
    {
        EnsurePropertyMapInitialized(TYPE);
        properties_[static_cast<size_t>(TYPE)]->emplace(prop->Name(), prop);
        propertiesInstantiated_ = true;
    }

    template <PropertyType TYPE>
    void AddProperty(varbinder::LocalVariable *prop, util::StringView localName) const
    {
        util::StringView nameToAccess = prop->Name();

        if (!localName.Empty()) {
            nameToAccess = localName;
        }

        EnsurePropertyMapInitialized(TYPE);
        properties_[static_cast<size_t>(TYPE)]->emplace(nameToAccess, prop);
        propertiesInstantiated_ = true;
    }

    template <PropertyType TYPE>
    void RemoveProperty(varbinder::LocalVariable *prop)
    {
        EnsurePropertyMapInitialized(TYPE);
        properties_[static_cast<size_t>(TYPE)]->erase(prop->Name());
        propertiesInstantiated_ = true;
    }

    [[nodiscard]] bool IsGeneric() const noexcept
    {
        return !typeArguments_.empty();
    }

    [[nodiscard]] bool IsPartial() const noexcept
    {
        return name_.StartsWith(PARTIAL_CLASS_PREFIX);
    }
    std::vector<const varbinder::LocalVariable *> ForeignProperties(Checker *checker) const;
    varbinder::LocalVariable *GetProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    std::vector<varbinder::LocalVariable *> GetAllProperties(Checker *checker) const;
    void ForEachAllOwnProperties(Checker *checker, const PropertyTraverser &cb) const;
    void ForEachAllNonOwnProperties(Checker *checker, const PropertyTraverser &cb) const;
    varbinder::LocalVariable *CopyProperty(varbinder::LocalVariable *prop, ArenaAllocator *allocator,
                                           TypeRelation *relation, GlobalTypesHolder *globalTypes);
    std::vector<varbinder::LocalVariable *> Methods(Checker *checker) const;
    std::vector<varbinder::LocalVariable *> Fields(Checker *checker) const;
    std::vector<varbinder::LocalVariable *> Overloads(Checker *checker) const;
    varbinder::LocalVariable *CreateSyntheticVarFromEverySignature(Checker *checker, const util::StringView &name,
                                                                   PropertySearchFlags flags) const;
    varbinder::LocalVariable *CollectSignaturesForSyntheticType(Checker *checker, std::vector<Signature *> &signatures,
                                                                const util::StringView &name,
                                                                PropertySearchFlags flags) const;
    void AddSignatureFromFunction(std::vector<Signature *> &signatures, PropertySearchFlags flags, Checker *checker,
                                  varbinder::LocalVariable *found) const;
    void AddSignatureFromOverload(Checker *checker, std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                  varbinder::LocalVariable *found) const;
    void CollectSignaturesFromOverloadDeclaration(Checker *checker, std::vector<Signature *> &signatures, PropertySearchFlags flags,
                                                  varbinder::LocalVariable *overloadVar, bool skipSameNameItem) const;
    void CollectInheritedOverloadSignatures(Checker *checker, std::vector<Signature *> &signatures, const util::StringView &name,
                                            PropertySearchFlags flags,
                                            const std::vector<varbinder::LocalVariable *> &overloadVars) const;
    void AddSignatureFromConstructor(std::vector<Signature *> &signatures, varbinder::LocalVariable *found) const;
    bool ReplaceArgumentInSignature(std::vector<Signature *> &signatures, Signature *sigToInsert,
                                    TypeRelation *relation) const;
    bool CheckIdenticalFlags(ObjectType *other) const;
    void IterateProperties(Checker *checker, const PropertyTraverser &cb) const;
    void ToString(std::stringstream &ss, bool precise) const override;
    void Identical(TypeRelation *relation, Type *other) override;
    bool AssignmentSource(TypeRelation *relation, Type *target) override;
    void AssignmentTarget(TypeRelation *relation, Type *source) override;
    bool IsBoxedPrimitive() const;
    Type *Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes) override;
    ObjectType *Substitute(TypeRelation *relation, const Substitution *substitution) override;
    ObjectType *Substitute(TypeRelation *relation, const Substitution *substitution, bool cache,
                           bool isExtensionFunctionType = false);
    ObjectType *SubstituteArguments(TypeRelation *relation, ArenaVector<Type *> const &arguments);
    void Cast(TypeRelation *relation, Type *target) override;
    bool CastNumericObject(TypeRelation *relation, Type *target);
    void IsSupertypeOf(TypeRelation *relation, Type *source) override;
    void IsSubtypeOf(TypeRelation *relation, Type *target) override;
    ObjectType *ProcessInterfaceBaseType(std::unordered_set<Type *> *extendsSet);
    Type *AsSuper(Checker *checker, varbinder::Variable *sourceVar) override;
    void ToAssemblerType([[maybe_unused]] std::stringstream &ss) const override;
    static std::string NameToDescriptor(util::StringView name);
    void ToDebugInfoType(std::stringstream &ss) const override;
    void ToDebugInfoSignatureType(std::stringstream &ss) const;
    void CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag) override;

    void AddReExports(ObjectType *reExport);
    void AddReExportAlias(util::StringView const &value, util::StringView const &key);
    util::StringView GetReExportAliasValue(util::StringView const &key) const;
    bool IsReExportHaveAliasValue(util::StringView const &key) const;
    const ArenaVector<ObjectType *> &ReExports() const;
    bool IsSameBasedGeneric(TypeRelation *relation, Type const *other) const;

    void Iterate(const TypeTraverser &func) const override;

    ArenaAllocator *Allocator() const
    {
        return allocator_;
    }

    [[nodiscard]] static std::uint32_t GetPrecedence(checker::Checker *checker, ObjectType const *type) noexcept;

    bool IsPropertiesInstantiated() const
    {
        return propertiesInstantiated_;
    }

    void EnsureTransitiveSupertypesInitialized() const
    {
        if (transitiveSupertypes_ == nullptr) {
            transitiveSupertypes_ = allocator_->New<ArenaSet<ObjectType *>>(allocator_->Adapter());
        }
    }

protected:
    virtual FunctionType *CreateMethodTypeForProp(Checker *checker, util::StringView name) const;

private:
    template <size_t... IS>
    explicit ObjectType(ArenaAllocator *allocator, util::StringView name, util::StringView assemblerName,
                        std::tuple<ir::AstNode *, ObjectFlags, TypeRelation *> info,
                        [[maybe_unused]] std::index_sequence<IS...> s)
        : Type(TypeFlag::OBJECT),
          allocator_(allocator),
          name_(name),
          internalName_(assemblerName),
          declNode_(std::get<ir::AstNode *>(info)),
          interfaces_(nullptr),
          reExports_(nullptr),
          reExportAlias_(nullptr),
          flags_(std::get<ObjectFlags>(info)),
          typeArguments_(allocator->Adapter()),
          transitiveSupertypes_(nullptr),
          types_(TypeContextForRelation(std::get<TypeRelation *>(info))),
          constructSignatures_(allocator->Adapter()),
          properties_ {}  // NOLINT(modernize-use-default-member-init)
    {
    }

    friend class DeclarationTypeContext;
    static GlobalTypeContext *TypeContextForRelation(TypeRelation *relation);
    Checker *DeclarationChecker(Checker *request) const;
    void SetTypeContext(TypeRelation *relation);


    /* Properties and construct signatures are instantiated lazily. */
    void EnsurePropertiesInstantiated(Checker *checker) const;
    void EnsurePropertyMapInitialized(PropertyType type) const
    {
        auto index = static_cast<size_t>(type);
        if (properties_[index] == nullptr) {
            properties_[index] = allocator_->New<PropertyMap>(allocator_->Adapter());
        }
    }

    void EnsureInterfacesInitialized() const
    {
        if (interfaces_ == nullptr) {
            interfaces_ = allocator_->New<ArenaVector<ObjectType *>>(allocator_->Adapter());
        }
    }

    void EnsureReExportsInitialized() const
    {
        if (reExports_ == nullptr) {
            reExports_ = allocator_->New<ArenaVector<ObjectType *>>(allocator_->Adapter());
        }
    }

    void EnsureReExportAliasInitialized() const
    {
        if (reExportAlias_ == nullptr) {
            reExportAlias_ = allocator_->New<ArenaMap<util::StringView, util::StringView>>(allocator_->Adapter());
        }
    }

    bool CastWidening(TypeRelation *relation, Type *target, TypeFlag unboxFlags, TypeFlag wideningFlags);
    void IdenticalUptoTypeArguments(TypeRelation *relation, Type *other);
    void SubstitutePartialTypes(TypeRelation *relation, Type *other);
    void IsGenericSupertypeOf(TypeRelation *relation, ObjectType *source);

    varbinder::LocalVariable *SearchFieldsDecls(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    void CollectInheritedOverloadDecls(Checker *checker, std::vector<varbinder::LocalVariable *> &overloadVars, util::StringView name,
                                       PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchInterfacesProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchMethods(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchOwnMethod(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    void CollectPrecedingMethodsBeforeOverloadDecl(Checker *checker, std::vector<Signature *> &signatures, util::StringView name,
                                                   PropertySearchFlags methodFlags,
                                                   PropertySearchFlags declFlags) const;

    void SetCopiedTypeProperties(TypeRelation *const relation, ObjectType *const copiedType,
                                 std::vector<Type *> &&newTypeArgs, ObjectType *base);
    bool SubstituteTypeArgs(TypeRelation *relation, std::vector<Type *> &newTypeArgs, const Substitution *substitution);

    bool TryCastByte(TypeRelation *const relation, Type *const target);
    bool TryCastIntegral(TypeRelation *const relation, Type *const target);
    bool TryCastFloating(TypeRelation *const relation, Type *const target);
    bool TryCastUnboxable(TypeRelation *const relation, Type *const target);

    void CacheSupertypeTransitive(ObjectType *type);

    ArenaAllocator *const allocator_;
    util::StringView const name_;
    util::StringView const internalName_;
    EPtr<ir::AstNode> const declNode_;
    mutable EPtr<ArenaVector<ObjectType *>> interfaces_;
    mutable EPtr<ArenaVector<ObjectType *>> reExports_;
    mutable EPtr<ArenaMap<util::StringView, util::StringView>> reExportAlias_;
    ObjectFlags flags_;
    ArenaVector<Type *> typeArguments_;
    EPtr<ObjectType> superType_ {};
    EPtr<ObjectType> enclosingType_ {};
    EPtr<ObjectType> baseType_ {};

    // optimized subtyping
    mutable EPtr<ArenaSet<ObjectType *>> transitiveSupertypes_;

    // for lazy properties instantiation
    GlobalTypeContext *types_ = nullptr;
    EPtr<const ArenaSubstitution> effectiveSubstitution_ = nullptr;
    mutable bool propertiesInstantiated_ = false;
    mutable ArenaVector<Signature *> constructSignatures_;
    mutable PropertyHolder properties_ {};
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_FUNCTION_TYPE_H */
