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

class ObjectType : public Type {
public:
    using PropertyMap = ArenaUnorderedMap<util::StringView, EPtr<varbinder::LocalVariable>>;
    using PropertyTraverser = std::function<void(const varbinder::LocalVariable *)>;

    // The source of a utility projection is semantic, while baseType_ always
    // stays within the runtime declaration. Effects are applied in this order:
    // remove nullish values, then add optionality. Readonly is the type qualifier.
    struct UtilityProjection final {
        ObjectType *const source;
        bool const removeNullish;
        bool const optional;
    };

    bool IsHeaderComplete() const
    {
        return (headerState_ & ObjectFlags::RESOLVED_HEADER) == static_cast<uint64_t>(ObjectFlags::RESOLVED_HEADER);
    }

    bool IsRequired() const
    {
        return projection_ != nullptr && projection_->removeNullish && !projection_->optional;
    }

    UtilityProjection const *GetUtilityProjection() const
    {
        return projection_;
    }

    ir::AstNode *PartialSourceDeclaration() const
    {
        if (declNode_ == nullptr) {
            return nullptr;
        }
        return declNode_->IsClassDefinition()          ? declNode_->AsClassDefinition()->PartialSource()
               : declNode_->IsTSInterfaceDeclaration() ? declNode_->AsTSInterfaceDeclaration()->PartialSource()
                                                       : nullptr;
    }

    explicit ObjectType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                        util::StringView internalName, ir::AstNode *declNode, ObjectFlags flags,
                        UtilityProjection const *projection = nullptr, bool readonly = false,
                        TypeFlag variant = TypeFlag::NONE, ObjectType *base = nullptr)
        : Type(types, static_cast<TypeFlag>(TypeFlag::OBJECT | variant |
                                            ((readonly || (flags & ObjectFlags::BUILTIN_READONLY_ARRAY) != 0)
                                                 ? TypeFlag::READONLY
                                                 : TypeFlag::NONE))),
          allocator_(allocator),
          name_(name),
          internalName_(internalName),
          declNode_(declNode),
          interfaces_(nullptr),
          reExports_(nullptr),
          reExportAlias_(nullptr),
          flags_(static_cast<ObjectFlags>(flags & ~ObjectFlags::RESOLVED_HEADER)),
          headerState_(static_cast<ObjectFlags>(flags & ObjectFlags::RESOLVED_HEADER)),
          projection_(projection),
          typeArguments_(allocator->Adapter()),
          baseType_(base)
    {
        CheckDomain(base);
        ES2PANDA_ASSERT(base == nullptr || base->GetDeclNode() == declNode);
    }

    void AddInterface(ObjectType *interfaceType);
    void SetSuperType(ObjectType *super);

    void SetTypeArguments(ArenaVector<Type *> &&typeArgs)
    {
        ES2PANDA_ASSERT(!HasObjectFlag(ObjectFlags::RESOLVED_TYPE_PARAMS) && typeArguments_.empty());
        for (auto const &t : typeArgs) {
            CheckDomain(t);
            ES2PANDA_ASSERT(t->IsReferenceType());
        }
        typeArguments_ = std::move(typeArgs);
    }

    void SetEnclosingType(ObjectType *enclosingType)
    {
        CheckDomain(enclosingType);
        ES2PANDA_ASSERT(!IsHeaderComplete() || enclosingType_ == enclosingType);
        ES2PANDA_ASSERT(enclosingType_ == nullptr || enclosingType_ == enclosingType);
        enclosingType_ = enclosingType;
    }

    const PropertyMap &InstanceMethods(Checker *checker) const
    {
        return Properties(checker, PropertyType::INSTANCE_METHOD);
    }

    const PropertyMap &InstanceFields(Checker *checker) const
    {
        return Properties(checker, PropertyType::INSTANCE_FIELD);
    }

    const PropertyMap &InstanceDecls(Checker *checker) const
    {
        return Properties(checker, PropertyType::INSTANCE_DECL);
    }

    const PropertyMap &StaticMethods(Checker *checker) const
    {
        return Properties(checker, PropertyType::STATIC_METHOD);
    }

    const PropertyMap &StaticFields(Checker *checker) const
    {
        return Properties(checker, PropertyType::STATIC_FIELD);
    }

    const PropertyMap &StaticDecls(Checker *checker) const
    {
        return Properties(checker, PropertyType::STATIC_DECL);
    }

    const ArenaVector<Type *> &TypeArguments() const
    {
        return typeArguments_;
    }

    const ArenaVector<Signature const *> &ConstructSignatures(Checker *checker) const;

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
        ObjectType *iter = enclosingType_;

        while (iter != nullptr && iter->EnclosingType() != nullptr) {
            iter = iter->EnclosingType();
        }

        return iter;
    }

    ObjectType *GetBaseType() noexcept
    {
        return baseType_;
    }

    const ObjectType *GetBaseType() const noexcept
    {
        return baseType_;
    }

    ObjectType const *GetConstOriginalBaseType() const noexcept;

    ObjectType *GetOriginalBaseType() const noexcept
    {
        return const_cast<ObjectType *>(GetConstOriginalBaseType());
    }

    bool IsGlobalObjectType() const noexcept;

    bool IsNotBaseObject() const noexcept
    {
        auto asmType = internalName_;
        return asmType == compiler::Signatures::NULL_ASSEMBLY_TYPE;
    }

    bool IsPropertyInherited(Checker *checker, const varbinder::Variable *var);

    bool IsPropertyOfAscendant(Checker *checker, const varbinder::Variable *var) const;

    bool IsSignatureInherited(Signature const *signature);

    bool IsDescendantOf(const ObjectType *ascendant) const;

    util::StringView Name() const
    {
        return name_;
    }

    ObjectFlags GetObjectFlags() const
    {
        return static_cast<ObjectFlags>(flags_ | headerState_);
    }

    void MarkHeaderResolved(ObjectFlags facts)
    {
        ES2PANDA_ASSERT((facts & ~ObjectFlags::RESOLVED_HEADER) == 0U);
        headerState_ |= facts;
    }

    bool HasObjectFlag(ObjectFlags flag) const
    {
        return ((flags_ | headerState_) & flag) != 0;
    }

    bool IsInterface() const
    {
        return HasObjectFlag(ObjectFlags::INTERFACE);
    }

    Signature const *GetFunctionalInterfaceInvokeSignature(Checker *checker) const;

    ObjectFlags BuiltInKind() const
    {
        return static_cast<checker::ObjectFlags>(flags_ & ObjectFlags::BUILTIN_TYPE);
    }

    ObjectFlags UnboxableKind() const
    {
        return static_cast<checker::ObjectFlags>(flags_ & ObjectFlags::UNBOXABLE_TYPE);
    }

    ir::TSTypeParameterDeclaration *GetTypeParams() const;

    varbinder::Scope *GetTypeArgumentScope() const
    {
        auto *typeParams = GetTypeParams();
        if (typeParams == nullptr) {
            return nullptr;
        }
        return typeParams->Scope();
    }

    template <PropertyType TYPE>
    varbinder::LocalVariable *GetOwnProperty(Checker *checker, const util::StringView name) const
    {
        auto const &properties = Properties(checker, TYPE);
        auto found = properties.find(name);
        if (found != properties.end()) {
            return found->second;
        }
        return nullptr;
    }

    [[nodiscard]] bool IsGeneric() const noexcept
    {
        return !typeArguments_.empty();
    }

    [[nodiscard]] bool IsPartial() const noexcept
    {
        return declNode_ != nullptr &&
               ((declNode_->IsClassDefinition() && declNode_->AsClassDefinition()->PartialSource() != nullptr) ||
                (declNode_->IsTSInterfaceDeclaration() &&
                 declNode_->AsTSInterfaceDeclaration()->PartialSource() != nullptr));
    }
    std::vector<const varbinder::LocalVariable *> ForeignProperties(Checker *checker) const;
    varbinder::LocalVariable *GetProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    std::vector<varbinder::LocalVariable *> GetAllProperties(Checker *checker) const;
    void ForEachAllOwnProperties(Checker *checker, const PropertyTraverser &cb) const;
    void ForEachAllNonOwnProperties(Checker *checker, const PropertyTraverser &cb) const;
    std::vector<varbinder::LocalVariable *> Methods(Checker *checker) const;
    std::vector<varbinder::LocalVariable *> Fields(Checker *checker) const;
    std::vector<varbinder::LocalVariable *> Overloads(Checker *checker) const;
    varbinder::LocalVariable *CreateSyntheticVarFromEverySignature(Checker *checker, const util::StringView &name,
                                                                   PropertySearchFlags flags) const;
    varbinder::LocalVariable *CollectSignaturesForSyntheticType(Checker *checker, std::vector<Signature const *> &signatures,
                                                                const util::StringView &name,
                                                                PropertySearchFlags flags) const;
    void AddSignatureFromFunction(std::vector<Signature const *> &signatures, PropertySearchFlags flags, Checker *checker,
                                  varbinder::LocalVariable *found) const;
    void AddSignatureFromOverload(Checker *checker, std::vector<Signature const *> &signatures, PropertySearchFlags flags,
                                  varbinder::LocalVariable *found) const;
    void CollectSignaturesFromOverloadDeclaration(Checker *checker, std::vector<Signature const *> &signatures, PropertySearchFlags flags,
                                                  varbinder::LocalVariable *overloadVar, bool skipSameNameItem) const;
    void CollectInheritedOverloadSignatures(Checker *checker, std::vector<Signature const *> &signatures, const util::StringView &name,
                                            PropertySearchFlags flags,
                                            const std::vector<varbinder::LocalVariable *> &overloadVars) const;
    void AddSignatureFromConstructor(Checker *checker, std::vector<Signature const *> &signatures,
                                     varbinder::LocalVariable *found) const;
    void IterateProperties(Checker *checker, const PropertyTraverser &cb) const;
    bool IsBoxedPrimitive() const;
    ObjectType *Substitute(TypeRelation *relation, const Substitution *substitution) override;
    ObjectType *SubstituteArguments(TypeRelation *relation, ArenaVector<Type *> const &arguments);
    ObjectType *ProcessInterfaceBaseType(std::unordered_set<Type *> *extendsSet);
    Type *AsSuper(Checker *checker, varbinder::Variable *sourceVar) override;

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

private:
    friend class Checker;
    friend class RuntimeTypeQuery;
    friend class TypeRelation;
    friend void ResolveMembers(Checker *checker, ObjectType const *object);

    const PropertyMap &Properties(Checker *checker, PropertyType kind) const;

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

    varbinder::LocalVariable *SearchFieldsDecls(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    void CollectInheritedOverloadDecls(Checker *checker, std::vector<varbinder::LocalVariable *> &overloadVars, util::StringView name,
                                       PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchInterfacesProperty(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchMethods(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    varbinder::LocalVariable *SearchOwnMethod(Checker *checker, util::StringView name, PropertySearchFlags flags) const;
    void CollectPrecedingMethodsBeforeOverloadDecl(Checker *checker, std::vector<Signature const *> &signatures, util::StringView name,
                                                   PropertySearchFlags methodFlags,
                                                   PropertySearchFlags declFlags) const;

    void InitializeApplication(TypeRelation *const relation, ObjectType *const copiedType,
                               std::vector<Type *> &&newTypeArgs);
    bool SubstituteTypeArgs(TypeRelation *relation, std::vector<Type *> &newTypeArgs, const Substitution *substitution);


    ArenaAllocator *const allocator_;
    util::StringView const name_;
    util::StringView const internalName_;
    EPtr<ir::AstNode> const declNode_;
    mutable EPtr<const ArenaVector<ObjectType *>> interfaces_;
    mutable EPtr<ArenaVector<ObjectType *>> reExports_;
    mutable EPtr<ArenaMap<util::StringView, util::StringView>> reExportAlias_;
    ObjectFlags const flags_;
    ObjectFlags headerState_;
    UtilityProjection const *const projection_;
    ArenaVector<Type *> typeArguments_;
    EPtr<ObjectType> superType_ {};
    EPtr<ObjectType> enclosingType_ {};
    EPtr<ObjectType> const baseType_;

    // for lazy properties instantiation
    EPtr<const ArenaSubstitution> effectiveSubstitution_ = nullptr;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_FUNCTION_TYPE_H */
