/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "ir/base/property.h"
#include "ir/ets/module.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/throwStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "checker/checker.h"

#include "generated/signatures.h"
#include "ir/expressions/identifier.h"
#include "ir/ets/nullishTypes.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "varbinder/binder.h"
#include "checker/types/ets/partialTypeParameter.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "compiler/lowering/util.h"
#include "checker/types/typeError.h"
#include "util/nameMangler.h"

namespace ark::es2panda::checker {

std::optional<ir::TypeNode *> Checker::GetUtilityTypeTypeParamNode(
    const ir::TSTypeParameterInstantiation *const typeParams, const std::string_view &utilityTypeName)
{
    if (typeParams->Params().size() != 1) {
        LogError(diagnostic::UTIL_TYPE_INVALID_TYPE_PARAM_COUNT, {utilityTypeName}, typeParams->Start());
        return std::nullopt;
    }
    return typeParams->Params().front();
}

static bool ValidBaseTypeOfRequiredAndPartial(Type *type)
{
    return type->IsObjectType() && type->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::CLASS);
}

static bool InvalidBaseTypeOfRequiredPartialAndReadonly(Type *type, const std::string_view &utilityType)
{
    if (utilityType == compiler::Signatures::PARTIAL_TYPE_NAME ||
        utilityType == compiler::Signatures::REQUIRED_TYPE_NAME ||
        utilityType == compiler::Signatures::READONLY_TYPE_NAME) {
        return !(type->IsObjectType() &&
                 type->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::CLASS));
    }
    return false;
}

static bool HasUnresolvedRecursiveAlias(const Type *type)
{
    bool hasUnresolvedRecursiveAlias = false;

    type->IterateRecursivelyPreorder([&hasUnresolvedRecursiveAlias](const Type *child) {
        if (hasUnresolvedRecursiveAlias || child == nullptr || !child->IsTypeAliasType()) {
            return;
        }

        auto *aliasType = const_cast<TypeAliasType *>(child->AsTypeAliasType());
        hasUnresolvedRecursiveAlias = aliasType->IsRecursive() && aliasType->GetTargetType() == nullptr;
    });

    return hasUnresolvedRecursiveAlias;
}

Type *Checker::HandleUtilityTypeParameterNode(const ir::TSTypeParameterInstantiation *const typeParams,
                                              const ir::Identifier *const ident)
{
    if (typeParams == nullptr) {
        LogError(diagnostic::USING_RESERVED_NAME_AS_VARIABLE_OR_TYPE_NAME, {ident->Name().Utf8()}, ident->Start());
        return GlobalTypeError();
    }
    const std::string_view &utilityType = ident->Name().Utf8();
    std::optional<ir::TypeNode *> possiblyTypeParam = GetUtilityTypeTypeParamNode(typeParams, utilityType);
    if (!possiblyTypeParam.has_value()) {
        return GlobalTypeError();
    }

    Type *baseType = possiblyTypeParam.value()->Check(this);

    if (baseType->IsTypeError()) {
        return baseType;
    }

    if (utilityType == compiler::Signatures::AWAITED_TYPE_NAME && HasUnresolvedRecursiveAlias(baseType)) {
        LogError(diagnostic::CYCLIC_ALIAS, {}, typeParams->Start());
        return GlobalTypeError();
    }

    if ((utilityType == compiler::Signatures::PARTIAL_TYPE_NAME ||
         utilityType == compiler::Signatures::REQUIRED_TYPE_NAME) &&
        !ValidBaseTypeOfRequiredAndPartial(baseType)) {
        LogError(diagnostic::MUST_BE_CLASS_INTERFACE_TYPE, {utilityType}, typeParams->Start());
        return GlobalTypeError();
    }

    if (InvalidBaseTypeOfRequiredPartialAndReadonly(baseType, utilityType)) {
        LogError(diagnostic::MUST_BE_CLASS_INTERFACE_TYPE, {utilityType}, typeParams->Start());
        return GlobalTypeError();
    }

    if (utilityType == compiler::Signatures::PARTIAL_TYPE_NAME) {
        return CreatePartialType(baseType);
    }

    if (utilityType == compiler::Signatures::READONLY_TYPE_NAME) {
        return GetReadonlyType(baseType);
    }

    if (utilityType == compiler::Signatures::REQUIRED_TYPE_NAME) {
        return HandleRequiredType(baseType);
    }

    if (utilityType == compiler::Signatures::AWAITED_TYPE_NAME) {
        return HandleAwaitedUtilityType(baseType);
    }

    if (utilityType == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        auto *returnType = HandleReturnTypeUtilityType(baseType);
        ValidateReturnTypeUtilityType(returnType, typeParams);
        return returnType;
    }

    LogError(diagnostic::UTILITY_TYPE_UNIMPLEMENTED, {}, typeParams->Start());
    return baseType;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Awaited utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
bool Checker::IsPromiseType(Type *type)
{
    ES2PANDA_ASSERT(type);

    return Relation()->IsSupertypeOf(CreatePromiseOf(GlobalAnyType()), type) &&
           !Relation()->IsIdenticalTo(GlobalNeverType(), type);
}

/**
 * NOTE(knazarov): Needed to cover cases when spec requires type to be Promise<T> or T,
 * Since UnwrapPromiseType implements Awaited semantics, which unwrap recursively;
 */
Type *Checker::PromiseTypeArg(checker::ObjectType *type)
{
    ES2PANDA_ASSERT(type);
    ES2PANDA_ASSERT(type->IsObjectType());
    ES2PANDA_ASSERT(IsPromiseType(type));
    ES2PANDA_ASSERT(type->AsObjectType()->TypeArguments().size() == 1);

    return type->AsObjectType()->TypeArguments()[0];
}

Type *Checker::UnwrapPromiseType(checker::Type *type)
{
    Type *promiseType = GlobalBuiltinPromiseType();
    while (type->IsObjectType() && (type->AsObjectType()->GetOriginalBaseType() == promiseType)) {
        type = type->AsObjectType()->TypeArguments().at(0);
    }

    if (!type->IsUnionType()) {
        return type;
    }
    const auto &ctypes = type->AsUnionType()->ConstituentTypes();
    auto it = std::find_if(ctypes.begin(), ctypes.end(), [promiseType](checker::Type *t) {
        return t == promiseType || (t->IsObjectType() && (t->AsObjectType()->GetBaseType() == promiseType));
    });
    if (it == ctypes.end()) {
        return type;
    }
    auto newCTypes = ArenaVectorToStdVector(ctypes);
    do {
        size_t index = it - ctypes.begin();
        newCTypes[index] = UnwrapPromiseType(ctypes[index]);
        ++it;
        it = std::find_if(it, ctypes.end(), [promiseType](checker::Type *t) {
            return t == promiseType || (t->IsObjectType() && (t->AsObjectType()->GetBaseType() == promiseType));
        });
    } while (it != ctypes.end());
    return CreateUnionType(std::move(newCTypes));
}

Type *Checker::HandleAwaitedUtilityType(Type *typeToBeAwaited)
{
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::AWAITED)>();
    if (const auto found = typeCache.find(typeToBeAwaited); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, typeToBeAwaited](Type *awaitedType) {
        typeCache.try_emplace(typeToBeAwaited, awaitedType);
        return awaitedType;
    };

    if (typeToBeAwaited->IsTypeParameter()) {
        return cacheType(Allocator()->New<AwaitedType>(typeToBeAwaited->AsTypeParameter()));
    }

    if (typeToBeAwaited->IsUnionType()) {
        std::vector<Type *> awaitedTypes;
        for (Type *type : typeToBeAwaited->AsUnionType()->ConstituentTypes()) {
            Type *unwrapped = IsPromiseType(type) ? type->AsObjectType()->TypeArguments().at(0) : type;
            if (unwrapped->IsTypeParameter()) {
                unwrapped = HandleAwaitedUtilityType(unwrapped);
            }
            awaitedTypes.push_back(UnwrapPromiseType(unwrapped));
        }
        return cacheType(CreateUnionType(Span<Type *const>(awaitedTypes)));
    }

    if (IsPromiseType(typeToBeAwaited)) {
        Type *typeArg = typeToBeAwaited->AsObjectType()->TypeArguments().at(0);
        auto unwrappedType = UnwrapPromiseType(typeArg);
        return cacheType(unwrappedType->IsTypeParameter() ? HandleAwaitedUtilityType(unwrappedType) : unwrappedType);
    }

    return typeToBeAwaited;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// ReturnType utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+

Type *Checker::HandleReturnTypeUtilityType(Type *baseType)
{
    if (baseType->IsFunctionType()) {
        auto *const funcTypeSig = baseType->AsFunctionType()->ArrowSignature();
        return funcTypeSig->ReturnType();
    }

    if (baseType->IsNeverType()) {
        return baseType;
    }

    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::RETURN_TYPE)>();
    if (const auto found = typeCache.find(baseType); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, baseType](Type *returnType) {
        typeCache.emplace(baseType, returnType);
        return returnType;
    };

    if (baseType->IsTypeParameter()) {
        if (!Relation()->IsSupertypeOf(GlobalBuiltinFunctionType(), baseType->AsTypeParameter()->GetConstraintType())) {
            return GlobalTypeError();
        }

        return cacheType(Allocator()->New<ReturnTypeUtilityType>(baseType->AsTypeParameter()));
    }

    if (baseType->IsUnionType()) {
        std::vector<Type *> returnTypes;
        for (Type *type : baseType->AsUnionType()->ConstituentTypes()) {
            auto *constituentRetType = HandleReturnTypeUtilityType(type);
            if (constituentRetType->IsTypeError()) {
                return constituentRetType;
            }
            returnTypes.push_back(constituentRetType);
        }
        return cacheType(CreateUnionType(std::move(returnTypes)));
    }

    if (Relation()->IsIdenticalTo(baseType, GlobalBuiltinFunctionType())) {
        return cacheType(GlobalAnyType());
    }

    return GlobalTypeError();
}

void Checker::ValidateReturnTypeUtilityType(const Type *typeToValidate,
                                            const ir::TSTypeParameterInstantiation *const typeParams)
{
    if (typeToValidate->IsTypeError()) {
        LogError(diagnostic::RETURN_TYPE_UTILITY_INCORRECT_PARAM, {typeParams->DumpEtsSrc()}, typeParams->Start());
    }
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Partial utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+

static std::pair<util::StringView, util::StringView> GetPartialClassName(Checker *checker, ir::AstNode *typeNode)
{
    // Partial class name for class 'T' will be '%%partial-T'
    auto const addSuffix = [checker](util::StringView name) {
        std::string newName =
            util::NameMangler::CreateMangledNameByTypeAndName(util::NameMangler::PARTIAL, name);
        return util::UString(newName, checker->Allocator()).View();
    };

    auto declIdent = typeNode->IsClassDefinition() ? typeNode->AsClassDefinition()->Ident()
                                                   : typeNode->AsTSInterfaceDeclaration()->Id();
    auto internalName = typeNode->IsClassDefinition() ? typeNode->AsClassDefinition()->InternalName()
                                                      : typeNode->AsTSInterfaceDeclaration()->InternalName();
    return {addSuffix(declIdent->Name()), addSuffix(internalName)};
}

static bool HasInterfaceInHierarchy(const ObjectType *type, const ObjectType *interfaceType)
{
    if (type == nullptr || interfaceType == nullptr) {
        return false;
    }

    for (auto *existingInterface : type->Interfaces()) {
        if (existingInterface->GetOriginalBaseType() == interfaceType->GetOriginalBaseType()) {
            return true;
        }
    }

    return HasInterfaceInHierarchy(type->SuperType(), interfaceType);
}

static std::pair<parser::Program *, varbinder::RecordTable *> GetPartialClassProgram(
    // CC-OFFNXT(G.FMT.06-CPP) project code style
    [[maybe_unused]] Checker *checker, ir::AstNode *typeNode)
{
    auto classDefProgram = typeNode->GetTopStatement()->AsModule()->Program();
    ES2PANDA_ASSERT(checker->Binder()->CheckRecordTablesConsistency(classDefProgram));
    return {classDefProgram, classDefProgram->GetRecordTable()};
}

template <typename T>
static T *CloneNodeIfNotNullptr(T *node, ArenaAllocator *allocator)
{
    return node != nullptr ? node->Clone(allocator, nullptr) : nullptr;
}

Type *Checker::CreatePartialType(Type *const typeToBePartial)
{
    ES2PANDA_ASSERT(typeToBePartial->IsReferenceType());
    if (typeToBePartial->IsTypeError() || typeToBePartial->IsNeverType() || typeToBePartial->IsAnyType()) {
        return typeToBePartial;
    }

    if (typeToBePartial->IsTypeParameter()) {
        return CreatePartialTypeParameter(typeToBePartial->AsTypeParameter());
    }

    if (typeToBePartial->IsUnionType()) {
        return HandleUnionForPartialType(typeToBePartial->AsUnionType());
    }

    return CreatePartialTypeClass(typeToBePartial->AsObjectType(), typeToBePartial->Variable()->Declaration()->Node());
}

Type *Checker::CreatePartialTypeParameter(TypeParameter *typeToBePartial)
{
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::PARTIAL)>();
    if (const auto found = typeCache.find(typeToBePartial); found != typeCache.end()) {
        return found->second;
    }

    auto *partialType = Allocator()->New<PartialTypeParameter>(typeToBePartial, this);
    typeCache.emplace(typeToBePartial, partialType);
    return partialType;
}

Type *Checker::CreatePartialTypeClass(ObjectType *typeToBePartial, ir::AstNode *typeDeclNode)
{
    auto const [partialName, partialQualifiedName] = GetPartialClassName(this, typeDeclNode);

    auto const [partialProgram, recordTable] = GetPartialClassProgram(this, typeDeclNode);

    // Check if we've already generated the partial class, then don't do it again
    bool nonQualifiedName =
        partialProgram == Binder()->Program() || Binder()->IsGenStdLib() || partialProgram->IsBuiltSimultaneously();
    const auto &classNameToFind = nonQualifiedName ? partialName : partialQualifiedName;
    if (auto *var =
            SearchNamesInMultiplePrograms({partialProgram, Binder()->Program()}, {classNameToFind, partialName});
        var != nullptr) {
        return var->TsType();
    }

    if (typeDeclNode->IsTSInterfaceDeclaration()) {
        return HandlePartialInterface(typeDeclNode->AsTSInterfaceDeclaration(), typeToBePartial);
    }

    ir::ClassDefinition *partialClassDef = CreateClassPrototype(partialName, partialProgram);
    partialClassDef->SetInternalName(partialQualifiedName);

    // Create only class 'header' (no properties and methods, but base type created)
    BuildBasicClassProperties(partialClassDef);

    compiler::SetSourceRangesRecursively(partialClassDef, typeDeclNode->Range());

    const varbinder::BoundContext boundCtx(recordTable, partialClassDef);

    // If class is external, put partial of it in global scope for the varbinder
    if (partialProgram != Binder()->Program()) {
        Binder()->Program()->GlobalScope()->InsertBinding(partialClassDef->Ident()->Name(),
                                                          partialClassDef->Variable());
    }

    return CreatePartialTypeClassDef(partialClassDef, typeDeclNode->AsClassDefinition(), typeToBePartial, recordTable);
}

Type *Checker::HandlePartialInterface(ir::TSInterfaceDeclaration *interfaceDecl, ObjectType *typeToBePartial)
{
    auto const [partialName, partialQualifiedName] = GetPartialClassName(this, interfaceDecl);

    auto const [partialProgram, recordTable] = GetPartialClassProgram(this, interfaceDecl);

    auto *const partialInterDecl =

        CreateInterfaceProto(partialName, partialProgram, interfaceDecl);
    partialInterDecl->SetInternalName(partialQualifiedName);

    const varbinder::BoundContext boundCtx(recordTable, partialInterDecl);
    varbinder::RecordTableContext recordTableCtx {Binder(), partialProgram};
    // If class is external, put partial of it in global scope for the varbinder
    if (partialProgram != Binder()->Program()) {
        Binder()->Program()->GlobalScope()->InsertBinding(partialInterDecl->Id()->Name(), partialInterDecl->Variable());
    }

    auto savedScope = Binder()->TopScope();
    Binder()->ResetTopScope(partialProgram->GlobalScope());

    auto *partialType = CreatePartialTypeInterfaceDecl(interfaceDecl, typeToBePartial, partialInterDecl);
    Binder()->ResetTopScope(savedScope);
    ES2PANDA_ASSERT(partialType != nullptr);

    return partialType;
}

ir::ClassProperty *Checker::CreateNullishPropertyFromAccessor(ir::MethodDefinition *const accessor,
                                                              ir::ClassDefinition *const newClassDefinition)
{
    auto *id = accessor->Id();
    ES2PANDA_ASSERT(id != nullptr);

    auto *ident = id->Clone(Allocator(), nullptr);
    ES2PANDA_ASSERT(accessor->Function() != nullptr);
    auto modifierFlag = ir::ModifierFlags::NONE;

    auto *prop =

        Allocator()->New<ir::ClassProperty>(ident, nullptr, nullptr, modifierFlag, Allocator(), false);
    ES2PANDA_ASSERT(prop != nullptr);
    prop->SetParent(newClassDefinition);
    ident->SetParent(prop);

    ES2PANDA_ASSERT(accessor->Function() != nullptr);
    prop->SetTypeAnnotation(accessor->Function()->IsGetter()
                                ? accessor->Function()->ReturnTypeAnnotation()
                                : accessor->Function()->Params()[0]->AsParameterExpression()->TypeAnnotation());

    if (prop->TypeAnnotation() != nullptr) {
        return CreateNullishProperty(prop, newClassDefinition);
    }

    ES2PANDA_ASSERT(accessor->TsType()->IsFunctionType());
    auto callSign = accessor->TsType()->AsFunctionType()->CallSignatures()[0];

    ES2PANDA_ASSERT(accessor->Function() != nullptr);
    auto tsType = accessor->Function()->IsGetter() ? callSign->ReturnType() : callSign->Params()[0]->TsType();

    prop->SetTypeAnnotation(Allocator()->New<ir::OpaqueTypeNode>(tsType, Allocator()));

    return CreateNullishProperty(prop, newClassDefinition);
}

ir::ClassProperty *Checker::CreateNullishProperty(ir::ClassProperty *const prop,
                                                  ir::TSInterfaceDeclaration *const newTSInterfaceDefinition)
{
    auto *const propSavedValue = prop->Value();

    // Set value to nullptr to prevent cloning it (as for arrow functions that is not possible yet), we set it
    // to 'undefined' anyway
    prop->SetValue(nullptr);

    auto *const propClone = prop->Clone(Allocator(), newTSInterfaceDefinition->Body())->AsClassProperty();

    // Revert original property value
    prop->SetValue(propSavedValue);

    propClone->SetValue(Allocator()->New<ir::UndefinedLiteral>());

    auto *propTypeAnn = propClone->TypeAnnotation();
    ArenaVector<ir::TypeNode *> types(Allocator()->Adapter());

    // Handle implicit type annotation
    if (propTypeAnn == nullptr) {
        propTypeAnn = Allocator()->New<ir::OpaqueTypeNode>(prop->TsType(), Allocator());
    }

    // Create new nullish type
    types.push_back(propTypeAnn);

    types.push_back(ProgramAllocNode<ir::UndefinedType>(Allocator()));

    auto *const unionType = ProgramAllocNode<ir::UnionType>(std::move(types), Allocator());
    propClone->SetTypeAnnotation(unionType);

    // Set new parents
    unionType->SetParent(propClone);
    propClone->SetParent(newTSInterfaceDefinition->Body());

    return propClone;
}

ir::ClassProperty *Checker::CreateNullishProperty(ir::ClassProperty *const prop,
                                                  ir::ClassDefinition *const newClassDefinition)
{
    auto *const propSavedValue = prop->Value();

    // Set value to nullptr to prevent cloning it (as for arrow functions that is not possible yet), we set it
    // to 'undefined' anyway
    prop->SetValue(nullptr);

    auto *const propClone = prop->Clone(Allocator(), newClassDefinition)->AsClassProperty();
    std::function<void(ir::AstNode *)> cleanNode = [&](ir::AstNode *node) {
        if (node->IsOpaqueTypeNode()) {
            return;
        }
        if (node->IsTyped() && !(node->IsExpression() && node->AsExpression()->IsTypeNode())) {
            node->AsTyped()->SetTsType(nullptr);
        }
        node->Iterate([&](auto *childNode) { cleanNode(childNode); });
    };
    cleanNode(propClone);

    // Revert original property value
    prop->SetValue(propSavedValue);

    propClone->SetValue(Allocator()->New<ir::UndefinedLiteral>());
    propClone->AsClassProperty()->Value()->Check(this);

    ir::TypeNode *propertyTypeAnnotation = propClone->TypeAnnotation();
    if (propertyTypeAnnotation == nullptr) {
        propertyTypeAnnotation = Allocator()->New<ir::OpaqueTypeNode>(prop->Check(this), Allocator());
    }

    // Create new nullish type annotation
    ArenaVector<ir::TypeNode *> types(Allocator()->Adapter());
    types.push_back(propertyTypeAnnotation);

    types.push_back(ProgramAllocNode<ir::UndefinedType>(Allocator()));

    propertyTypeAnnotation = ProgramAllocNode<ir::UnionType>(std::move(types), Allocator());
    propClone->SetTypeAnnotation(propertyTypeAnnotation);
    propClone->SetTsType(nullptr);

    // Set new parents
    propertyTypeAnnotation->SetParent(propClone);
    propClone->SetParent(newClassDefinition);

    return propClone;
}

ir::TSTypeParameterDeclaration *Checker::ProcessTypeParamAndGenSubstitution(
    ir::TSTypeParameterDeclaration const *const thisTypeParams,
    ArenaMap<ir::TSTypeParameter *, ir::TSTypeParameter *> *likeSubstitution,
    ir::TSTypeParameterDeclaration *newTypeParams = nullptr)
{
    ArenaVector<ir::TSTypeParameter *> typeParams(Allocator()->Adapter());
    if (newTypeParams == nullptr) {
        newTypeParams = ProgramAllocNode<ir::TSTypeParameterDeclaration>(std::move(typeParams), typeParams.size());
    }
    for (auto *const classOrInterfaceDefTypeParam : thisTypeParams->Params()) {
        auto *newTypeParam = ProgramAllocNode<ir::TSTypeParameter>(

            CloneNodeIfNotNullptr(classOrInterfaceDefTypeParam->Name(), Allocator()),

            CloneNodeIfNotNullptr(classOrInterfaceDefTypeParam->Constraint(), Allocator()),

            CloneNodeIfNotNullptr(classOrInterfaceDefTypeParam->DefaultType(), Allocator()), Allocator());
        ES2PANDA_ASSERT(newTypeParam != nullptr);
        newTypeParam->AddModifier(classOrInterfaceDefTypeParam->Modifiers());
        newTypeParams->AddParam(newTypeParam);
        newTypeParam->SetParent(newTypeParams);
        ES2PANDA_ASSERT(likeSubstitution != nullptr);
        (*likeSubstitution)[classOrInterfaceDefTypeParam] = newTypeParam;
    }
    return newTypeParams;
}

ir::TSTypeParameterInstantiation *Checker::CreateNewSuperPartialRefTypeParamsDecl(
    ArenaMap<ir::TSTypeParameter *, ir::TSTypeParameter *> *likeSubstitution, const Type *const superPartialType,
    ir::Expression *superRef)
{
    ir::TSTypeParameterInstantiation *superPartialRefTypeParams = nullptr;
    if (superPartialType == nullptr || superRef == nullptr ||
        superRef->AsTypeReference()->Part()->TypeParams() == nullptr) {
        return superPartialRefTypeParams;
    }
    superPartialRefTypeParams =

        superRef->AsTypeReference()->Part()->TypeParams()->Clone(Allocator(), nullptr);
    superPartialRefTypeParams->SetTsType(nullptr);
    auto superRefParams = superPartialRefTypeParams->Params();
    auto originRefParams = superRef->AsTypeReference()->Part()->TypeParams()->Params();
    for (size_t ix = 0; ix < superRefParams.size(); ++ix) {
        if (!originRefParams[ix]->IsTypeReference() ||
            !originRefParams[ix]->AsTypeReference()->Part()->TsType()->IsTypeParameter()) {
            continue;
        }
        auto type = originRefParams[ix]->AsTypeReference()->Part()->TsType();
        auto it = likeSubstitution->find(type->AsTypeParameter()->GetDeclNode());
        if (it != likeSubstitution->end()) {
            auto *typeParamRefPart =

                ProgramAllocNode<ir::TypeReferencePart>(it->second->Name()->Clone(Allocator(), nullptr), Allocator());
            ES2PANDA_ASSERT(typeParamRefPart != nullptr);
            typeParamRefPart->Name()->SetParent(typeParamRefPart);

            auto *typeParamRef = ProgramAllocNode<ir::TypeReference>(typeParamRefPart, Allocator());
            ES2PANDA_ASSERT(typeParamRef != nullptr);
            typeParamRefPart->SetParent(typeParamRef);

            typeParamRef->SetParent(superPartialRefTypeParams);
            superRefParams[ix] = typeParamRef;
        }
    }
    return superPartialRefTypeParams;
}

ir::TypeReference *Checker::BuildSuperPartialTypeReference(Type *superPartialType,
                                                           ir::TSTypeParameterInstantiation *superPartialRefTypeParams)
{
    ir::TypeReference *superPartialRef = nullptr;
    if (superPartialType != nullptr) {
        auto *superPartialDeclNode = superPartialType->AsObjectType()->GetDeclNode();
        auto *clonedId = superPartialDeclNode->IsClassDefinition()

                             ? superPartialDeclNode->AsClassDefinition()->Ident()->Clone(Allocator(), nullptr)

                             : superPartialDeclNode->AsTSInterfaceDeclaration()->Id()->Clone(Allocator(), nullptr);
        auto *superPartialRefPart =

            ProgramAllocNode<ir::TypeReferencePart>(clonedId, superPartialRefTypeParams, nullptr, Allocator());
        ES2PANDA_ASSERT(superPartialRefPart != nullptr);
        superPartialRefPart->Name()->SetParent(superPartialRefPart);
        if (superPartialRefTypeParams != nullptr) {
            superPartialRefTypeParams->SetParent(superPartialRefPart);
        }

        superPartialRef = ProgramAllocNode<ir::TypeReference>(superPartialRefPart, Allocator());
        superPartialRefPart->SetParent(superPartialRef);
    }
    return superPartialRef;
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP, G.FUD.05) solid logic
void Checker::CreatePartialClassDeclaration(ir::ClassDefinition *const newClassDefinition,
                                            ir::ClassDefinition *classDef)
{
    if (classDef->TypeParams() != nullptr) {
        ArenaVector<ir::TSTypeParameter *> typeParams(Allocator()->Adapter());
        for (auto *const classDefTypeParam : classDef->TypeParams()->Params()) {
            auto *const newTypeParam = ProgramAllocNode<ir::TSTypeParameter>(

                CloneNodeIfNotNullptr(classDefTypeParam->Name(), Allocator()),

                CloneNodeIfNotNullptr(classDefTypeParam->Constraint(), Allocator()),

                CloneNodeIfNotNullptr(classDefTypeParam->DefaultType(), Allocator()), Allocator());
            newTypeParam->AddModifier(classDefTypeParam->Modifiers());
            typeParams.emplace_back(newTypeParam);
        }

        auto *const newTypeParams =

            ProgramAllocNode<ir::TSTypeParameterDeclaration>(std::move(typeParams),
                                                             classDef->TypeParams()->RequiredParams());
        ES2PANDA_ASSERT(newTypeParams != nullptr);
        newClassDefinition->SetTypeParams(newTypeParams);
        newTypeParams->SetParent(newClassDefinition);
    }

    newClassDefinition->SetVariable(newClassDefinition->Ident()->Variable());
    newClassDefinition->AddModifier(static_cast<const ir::AstNode *>(classDef)->Modifiers());

    for (auto *const prop : classDef->Body()) {
        // Only handle class properties (members)
        // Method calls on partial classes will make the class not type safe, so we don't copy any methods
        if (prop->IsClassProperty()) {
            if (prop->AsClassProperty()->Id() == nullptr ||
                (prop->Modifiers() & ir::ModifierFlags::GETTER_SETTER) != 0U) {
                continue;
            }

            auto *const newProp = CreateNullishProperty(prop->AsClassProperty(), newClassDefinition);

            // Put the new property into the class declaration
            newClassDefinition->EmplaceBody(newProp);
        }
        if (classDef->Implements().empty() || !prop->IsMethodDefinition() ||
            prop->AsMethodDefinition()->Function() == nullptr ||
            (!prop->AsMethodDefinition()->Function()->IsGetter() &&
             !prop->AsMethodDefinition()->Function()->IsSetter())) {
            continue;
        }

        auto *method = prop->AsMethodDefinition();
        ES2PANDA_ASSERT(method->Id() != nullptr);
        auto isBrokenSetter = method->Function()->IsSetter() && method->Function()->Params().size() != 1;
        auto isBrokenGetter = method->Function()->IsGetter() && !method->Function()->Params().empty();
        if (newClassDefinition->Scope()->FindLocal(method->Id()->Name(), varbinder::ResolveBindingOptions::VARIABLES) !=
                nullptr ||
            isBrokenSetter || isBrokenGetter) {
            ES2PANDA_ASSERT(IsAnyError());
            continue;
        }

        if (method->TsType() == nullptr) {
            method->Parent()->Check(this);
        }

        if (method->TsType() != nullptr && !method->TsType()->IsTypeError()) {
            newClassDefinition->EmplaceBody(CreateNullishPropertyFromAccessor(method, newClassDefinition));
        }
    }
    if (classDef->IsDeclare()) {
        newClassDefinition->AddModifier(ir::ModifierFlags::DECLARE);
    }

    // The logic of IsExport() and IsDefaultExported() ASTNode methods binds them to the ClassDeclaration
    newClassDefinition->Parent()->AddModifier(static_cast<ir::ModifierFlags>(
        classDef->Parent()->Modifiers() & (ir::ModifierFlags::EXPORT | ir::ModifierFlags::DEFAULT_EXPORT)));

    // Run varbinder for new partial class to set scopes
    compiler::ScopesInitPhase::RunExternalNode(newClassDefinition, Binder());

    newClassDefinition->SetTsType(nullptr);
    newClassDefinition->Variable()->SetTsType(nullptr);
}

static void SetupFunctionParams(ir::ScriptFunction *function, checker::Checker *checker)
{
    for (auto *params : function->Params()) {
        auto *paramExpr = params->AsParameterExpression();
        if (paramExpr->Ident()->TypeAnnotation() == nullptr) {
            paramExpr->Ident()->SetTsTypeAnnotation(nullptr);
        } else {
            auto *unionType =

                checker->ProgramAllocNode<ir::UnionType>(
                    ArenaVector<ir::TypeNode *>({paramExpr->Ident()->TypeAnnotation(),

                                                 checker->ProgramAllocNode<ir::UndefinedType>(checker->Allocator())},
                                                checker->Allocator()->Adapter()),
                    checker->Allocator());
            ES2PANDA_ASSERT(unionType != nullptr);
            paramExpr->Ident()->SetTypeAnnotation(unionType);
        }
    }
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
ir::MethodDefinition *Checker::CreateNullishAccessor(ir::MethodDefinition *const accessor,
                                                     ir::TSInterfaceDeclaration *interface)
{
    const auto interfaceCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), interface->Scope());

    ir::MethodDefinition *nullishAccessor = accessor->Clone(Allocator(), interface->Body());
    auto *function = nullishAccessor->Function();
    nullishAccessor->SetRange(accessor->Range());
    function->SetRange(accessor->Function()->Range());

    if (!accessor->IsDeclare()) {
        ir::AstNode *newBody = CreateGetterOrSetterBodyForOptional(function->IsSetter(), true);
        function->ClearModifier(ir::ModifierFlags::ABSTRACT);
        nullishAccessor->ClearModifier(ir::ModifierFlags::ABSTRACT);
        function->SetBody(newBody);
        newBody->SetParent(function);
    } else {
        function->AddModifier(ir::ModifierFlags::DEFAULT);
        nullishAccessor->AddModifier(ir::ModifierFlags::DEFAULT);
    }

    auto *decl = Allocator()->New<varbinder::FunctionDecl>(Allocator(), nullishAccessor->Id()->Name(), nullishAccessor);
    auto *var = Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::VAR);
    var->AddFlag(varbinder::VariableFlags::METHOD);
    nullishAccessor->Id()->SetVariable(var);
    nullishAccessor->SetVariable(var);

    function->SetVariable(var);

    function->SetIdent(nullishAccessor->Id()->Clone(Allocator(), function));

    if (function->IsGetter()) {
        auto *propTypeAnn = function->ReturnTypeAnnotation();

        function->SetReturnTypeAnnotation(ProgramAllocNode<ir::UnionType>(

            ArenaVector<ir::TypeNode *>({propTypeAnn, ProgramAllocNode<ir::UndefinedType>(Allocator())},
                                        Allocator()->Adapter()),
            Allocator()));
    } else {
        SetupFunctionParams(function, this);
    }
    nullishAccessor->SetOverloads(ArenaVector<ir::MethodDefinition *>(Allocator()->Adapter()));
    nullishAccessor->AddModifier(ir::ModifierFlags::OPTIONAL);

    compiler::ScopesInitPhase::RunExternalNode(nullishAccessor, Binder());
    Binder()->ResolveReferencesForScopeWithContext(nullishAccessor, compiler::NearestScope(nullishAccessor));
    if (!function->IsAbstract()) {
        Binder()->AddCompilableFunction(function);
    }
    return nullishAccessor;
}

ir::TSInterfaceDeclaration *Checker::CreateInterfaceProto(util::StringView name,
                                                          parser::Program *const interfaceDeclProgram,
                                                          const ir::TSInterfaceDeclaration *interfaceDecl)
{
    const bool isStatic = interfaceDecl->IsStatic();
    const ir::ModifierFlags flags = interfaceDecl->Modifiers();
    const auto globalCtx =
        varbinder::LexicalScope<varbinder::GlobalScope>::Enter(Binder(), interfaceDeclProgram->GlobalScope());

    auto *const interfaceId = ProgramAllocNode<ir::Identifier>(name, Allocator());
    ES2PANDA_ASSERT(interfaceId);
    const auto [decl, var] =
        Binder()->NewVarDecl<varbinder::InterfaceDecl>(interfaceId->Start(), Allocator(), interfaceId->Name());
    ES2PANDA_ASSERT(interfaceId != nullptr);
    interfaceId->SetVariable(var);

    auto *body = ProgramAllocNode<ir::TSInterfaceBody>(ArenaVector<ir::AstNode *>(Allocator()->Adapter()));
    ArenaVector<ir::TSInterfaceHeritage *> extends(Allocator()->Adapter());

    ArenaVector<ir::TSTypeParameter *> typeParams(Allocator()->Adapter());

    auto *newTypeParams = ProgramAllocNode<ir::TSTypeParameterDeclaration>(std::move(typeParams), typeParams.size());

    auto partialInterface = ProgramAllocNode<ir::TSInterfaceDeclaration>(
        Allocator(), std::move(extends),
        ir::TSInterfaceDeclaration::ConstructorData {interfaceId, newTypeParams, body, isStatic,
                                                     interfaceDeclProgram != Binder()->Program()});

    const auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>(Binder());
    ES2PANDA_ASSERT(partialInterface != nullptr);
    partialInterface->TypeParams()->SetParent(partialInterface);
    classCtx.GetScope()->SetParent(interfaceDecl->Scope()->Parent());
    partialInterface->SetScope(classCtx.GetScope());
    partialInterface->SetVariable(var);
    decl->BindNode(partialInterface);

    // Put class declaration in global scope, and in program AST
    partialInterface->SetParent(interfaceDeclProgram->Ast());
    interfaceDeclProgram->Ast()->AddStatement(partialInterface);
    interfaceDeclProgram->GlobalScope()->InsertBinding(name, var);

    partialInterface->AddModifier(flags);
    return partialInterface;
}

void Checker::CreatePartialTypeInterfaceMethods(ir::TSInterfaceDeclaration *const interfaceDecl,
                                                ir::TSInterfaceDeclaration *partialInterface)
{
    auto &partialInterfaceMethods = partialInterface->Body()->Body();

    auto const addNullishAccessor = [this, &partialInterfaceMethods](ir::MethodDefinition *accessor) -> void {
        (void)this;
        auto const it = std::find_if(partialInterfaceMethods.begin(), partialInterfaceMethods.end(),
                                     [accessor](ir::AstNode const *node) -> bool {
                                         return node->AsMethodDefinition()->Id()->Name() == accessor->Id()->Name();
                                     });
        if (it == partialInterfaceMethods.end()) {
            accessor->Function()->ClearFlag(ir::ScriptFunctionFlags::OVERLOAD);
            partialInterfaceMethods.emplace_back(accessor);
        } else if (accessor->Function()->IsSetter()) {
            ES2PANDA_ASSERT_POS((*it)->AsMethodDefinition()->Function()->IsGetter(), (*it)->Start());
            (*it)->AsMethodDefinition()->AddOverload(accessor);
            accessor->SetParent(*it);
            accessor->Function()->AddFlag(ir::ScriptFunctionFlags::OVERLOAD);
        } else {
            ERROR_SANITY_CHECK(this, (*it)->AsMethodDefinition()->Function()->IsSetter(), return void());
            auto setter = (*it)->AsMethodDefinition();
            accessor->AddOverload(setter);
            setter->SetParent(accessor);
            setter->Function()->AddFlag(ir::ScriptFunctionFlags::OVERLOAD);
            accessor->Function()->ClearFlag(ir::ScriptFunctionFlags::OVERLOAD);
            partialInterfaceMethods.erase(it);
            partialInterfaceMethods.emplace_back(accessor);
        }
    };

    for (auto *const prop : interfaceDecl->Body()->Body()) {
        if (!prop->IsMethodDefinition()) {
            continue;
        }

        auto *const method = prop->AsMethodDefinition();
        auto *func = method->Function();
        ES2PANDA_ASSERT(func != nullptr);
        ES2PANDA_ASSERT((func->Flags() & ir::ScriptFunctionFlags::OVERLOAD) == 0U);

        if (func->IsGetter() || func->IsSetter()) {
            addNullishAccessor(CreateNullishAccessor(method, partialInterface));
        }

        for (auto *overload : method->Overloads()) {
            ES2PANDA_ASSERT(overload->Function() != nullptr);
            if (overload->Function()->IsGetter() || overload->Function()->IsSetter()) {
                addNullishAccessor(CreateNullishAccessor(overload, partialInterface));
            }
        }
    }
}

ir::AstNode *Checker::CreateGetterOrSetterBodyForOptional(bool isSetter, bool isOptional)
{
    if (!isOptional) {
        return nullptr;
    }

    ArenaVector<ir::Statement *> returnStatement(Allocator()->Adapter());
    if (isSetter) {
        auto errorIdent =

            ProgramAllocNode<ir::Identifier>(compiler::Signatures::INVALID_STOREACCESS_ERROR, Allocator());
        ArenaVector<ir::Expression *> arguments(Allocator()->Adapter());

        auto newExpr = ProgramAllocNode<ir::NewClassInstanceExpression>(errorIdent, std::move(arguments));

        auto throwStmt = ProgramAllocNode<ir::ThrowStatement>(newExpr);
        returnStatement.emplace_back(throwStmt);
    } else {
        auto *undef = ProgramAllocNode<ir::UndefinedLiteral>();

        auto *rtStmt = ProgramAllocNode<ir::ReturnStatement>(undef);
        returnStatement.emplace_back(rtStmt);
    }

    return ProgramAllocNode<ir::BlockStatement>(Allocator(), std::move(returnStatement));
}

Type *Checker::CreatePartialTypeInterfaceDecl(ir::TSInterfaceDeclaration *const interfaceDecl,
                                              ObjectType *const typeToBePartial,
                                              ir::TSInterfaceDeclaration *partialInterface)
{
    CreatePartialTypeInterfaceMethods(interfaceDecl, partialInterface);
    // Create nullish properties of the partial class
    // Build the new Partial class based on the 'T' type parameter of 'Partial<T>'
    auto *likeSubstitution =
        Allocator()->New<ArenaMap<ir::TSTypeParameter *, ir::TSTypeParameter *>>(Allocator()->Adapter());

    if (interfaceDecl->TypeParams() != nullptr) {
        ProcessTypeParamAndGenSubstitution(interfaceDecl->TypeParams(), likeSubstitution,
                                           partialInterface->TypeParams());
    }

    compiler::ScopesInitPhase::RunExternalNode(partialInterface, Binder());

    auto methodscope = partialInterface->Scope()->AsClassScope()->InstanceMethodScope();
    // Add getter methods to instancemethodscope.
    for (auto *const prop : partialInterface->Body()->Body()) {
        auto *func = prop->AsMethodDefinition()->Function();
        ES2PANDA_ASSERT(func != nullptr);
        if (prop->IsMethodDefinition() && func->IsGetter()) {
            auto *decl = Allocator()->New<varbinder::FunctionDecl>(
                Allocator(), prop->AsMethodDefinition()->Key()->AsIdentifier()->Name(), prop);
            methodscope->AddDecl(Allocator(), decl);
        }
    }

    // Create partial type for super type
    for (auto *extend : interfaceDecl->Extends()) {
        auto *t = extend->Expr()->AsTypeReference()->Part()->GetType(this);
        if (t->IsTypeError()) {
            continue;
        }

        if (auto *superPartialType = CreatePartialType(t); superPartialType != nullptr) {
            ir::TSTypeParameterInstantiation *superPartialRefTypeParams =

                CreateNewSuperPartialRefTypeParamsDecl(likeSubstitution, superPartialType, extend->Expr());

            ir::TypeReference *superPartialRef =

                BuildSuperPartialTypeReference(superPartialType, superPartialRefTypeParams);

            partialInterface->EmplaceExtends(ProgramAllocNode<ir::TSInterfaceHeritage>(superPartialRef));
            partialInterface->Extends().back()->SetParent(partialInterface);
        }
    }

    compiler::SetSourceRangesRecursively(partialInterface, interfaceDecl->Range());

    auto *const partialType = partialInterface->Check(this)->AsObjectType();
    partialType->SetBaseType(typeToBePartial);

    return partialType;
}

void Checker::CreateConstructorForPartialType(ir::ClassDefinition *const partialClassDef,
                                              checker::ObjectType *const partialType,
                                              varbinder::RecordTable *const recordTable)
{
    // Create scopes
    auto *const scope = partialClassDef->Scope()->AsClassScope();
    const auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>::Enter(Binder(), scope);

    // Create ctor

    auto *const ctor = CreateNonStaticClassInitializer(classCtx.GetScope(), recordTable);
    auto *const ctorFunc = ctor->Function();
    if (partialClassDef->IsDeclare()) {
        ctorFunc->AddFlag(ir::ScriptFunctionFlags::EXTERNAL);
    }
    auto *const ctorId = ctor->Function()->Id();

    // Handle bindings, create method decl for ctor
    ctorFunc->Scope()->Find(varbinder::Binder::MANDATORY_PARAM_THIS).variable->SetTsType(partialType);
    partialType->AddConstructSignature(ctorFunc->Signature());
    ctorFunc->Signature()->SetOwner(partialType);
    ctor->SetParent(partialClassDef);
    ctorId->SetVariable(Allocator()->New<varbinder::LocalVariable>(
        Allocator()->New<varbinder::MethodDecl>(ctorId->Name()), varbinder::VariableFlags::METHOD));
    ctor->Id()->SetVariable(ctorId->Variable());

    // Put ctor in partial class body
    partialClassDef->EmplaceBody(ctor);
}

ir::ClassDefinition *Checker::CreateClassPrototype(util::StringView name, parser::Program *const classDeclProgram)
{
    const auto globalCtx =
        varbinder::LexicalScope<varbinder::GlobalScope>::Enter(Binder(), classDeclProgram->GlobalScope());

    // Create class name, and declaration variable

    auto *const classId = ProgramAllocNode<ir::Identifier>(name, Allocator());
    ES2PANDA_ASSERT(classId != nullptr);
    const auto [decl, var] = Binder()->NewVarDecl<varbinder::ClassDecl>(classId->Start(), classId->Name());
    classId->SetVariable(var);

    // Create class definition node
    const auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>(Binder());
    auto *const classDef =

        ProgramAllocNode<ir::ClassDefinition>(Allocator(), classId, ir::ClassDefinitionModifiers::DECLARATION,
                                              ir::ModifierFlags::NONE);
    ES2PANDA_ASSERT(classDef != nullptr);
    classDef->SetScope(classCtx.GetScope());
    classDef->SetVariable(var);

    // Create class declaration node

    auto *const classDecl = ProgramAllocNode<ir::ClassDeclaration>(classDef, Allocator());
    ES2PANDA_ASSERT(classDecl != nullptr);

    // Class definition is scope bearer, not class declaration
    classDef->Scope()->BindNode(classDecl->Definition());
    decl->BindNode(classDef);

    // Put class declaration in global scope, and in program AST
    classDeclProgram->Ast()->AddStatement(classDecl);
    classDeclProgram->GlobalScope()->InsertBinding(name, var);
    classDef->SetRange(classDecl->Range());

    return classDef;
}

varbinder::Variable *Checker::SearchNamesInMultiplePrograms(const std::set<const parser::Program *> &programs,
                                                            const std::set<util::StringView> &classNamesToFind)
{
    for (const auto *const program : programs) {
        for (const auto &className : classNamesToFind) {
            auto *const var = program->GlobalScope()->Find(className, varbinder::ResolveBindingOptions::ALL).variable;
            if (var == nullptr) {
                continue;
            }

            if (var->TsType() == nullptr) {
                var->Declaration()->Node()->Check(this);
            }

            return var;
        }
    }

    return nullptr;
}

Type *Checker::HandleUnionForPartialType(UnionType *const typeToBePartial)
{
    // Convert a union type to partial, by converting all types in it to partial, and making a new union
    // type out of them
    const auto *const unionTypeNode = typeToBePartial->AsUnionType();
    std::vector<Type *> newTypesForUnion;

    for (auto *const typeFromUnion : unionTypeNode->ConstituentTypes()) {
        if ((typeFromUnion->Variable() != nullptr) && (typeFromUnion->Variable()->Declaration() != nullptr)) {
            newTypesForUnion.emplace_back(CreatePartialType(typeFromUnion));
        } else {
            newTypesForUnion.emplace_back(typeFromUnion);
        }
    }

    return CreateUnionType(std::move(newTypesForUnion));
}

Type *Checker::CreatePartialTypeClassDef(ir::ClassDefinition *const partialClassDef,
                                         ir::ClassDefinition *const classDef, ObjectType *const typeToBePartial,
                                         varbinder::RecordTable *const recordTableToUse)
{
    CreatePartialClassDeclaration(partialClassDef, classDef);

    // Create partial type for super type
    if (typeToBePartial == GlobalObjectType()) {
        // Run checker
        auto *const partialType = partialClassDef->Check(this)->AsObjectType();

        partialType->SetBaseType(typeToBePartial);

        CreateConstructorForPartialType(partialClassDef, partialType, recordTableToUse);
        return partialType;
    }

    auto *const partialSuper = CreatePartialType((classDef->Super() == nullptr || !classDef->Super()->IsTypeNode())
                                                     ? GlobalObjectType()
                                                     : classDef->Super()->TsType());
    if (partialSuper->IsTypeError()) {
        return GlobalTypeError();
    }

    partialClassDef->SetSuper(Allocator()->New<ir::OpaqueTypeNode>(partialSuper, Allocator()));

    // Run checker
    auto *const partialType = partialClassDef->Check(this)->AsObjectType();
    partialType->SetBaseType(typeToBePartial);
    auto *partialSuperType = partialSuper->AsObjectType();
    for (auto *interface : typeToBePartial->Interfaces()) {
        auto *partialInterface = CreatePartialType(interface)->AsObjectType();
        if (HasInterfaceInHierarchy(partialSuperType, partialInterface)) {
            continue;
        }
        partialType->AddInterface(partialInterface);
    }

    if (IsTypeIdenticalTo(partialSuper, partialType)) {
        LogError(diagnostic::CYCLIC_CLASS_SUPER_TYPE, {}, classDef->Start());
        return GlobalTypeError();
    }

    CreateConstructorForPartialType(partialClassDef, partialType, recordTableToUse);
    return partialType;
}

std::pair<ir::ScriptFunction *, ir::Identifier *> Checker::CreateScriptFunctionForConstructor(
    varbinder::FunctionScope *const scope)
{
    ArenaVector<ir::Statement *> statements(Allocator()->Adapter());
    ArenaVector<ir::Expression *> params(Allocator()->Adapter());

    ir::ScriptFunction *func {};
    ir::Identifier *id {};

    auto *const body = ProgramAllocNode<ir::BlockStatement>(Allocator(), std::move(statements));
    ES2PANDA_ASSERT(body != nullptr);
    body->SetScope(scope);

    id = ProgramAllocNode<ir::Identifier>(util::UString(std::string("constructor"), Allocator()).View(), Allocator());
    auto funcSignature = ir::FunctionSignature(nullptr, std::move(params), nullptr);

    func = ProgramAllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {body, std::move(funcSignature),
                                                             ir::ScriptFunctionFlags::CONSTRUCTOR |
                                                                 ir::ScriptFunctionFlags::EXPRESSION,
                                                             ir::ModifierFlags::PUBLIC});
    ES2PANDA_ASSERT(func != nullptr);
    func->SetScope(scope);
    scope->BindNode(func);
    func->SetIdent(id);
    Binder()->AddFunctionThisParam(func);

    return std::make_pair(func, id);
}

ir::MethodDefinition *Checker::CreateNonStaticClassInitializer(varbinder::ClassScope *classScope,
                                                               varbinder::RecordTable *const recordTable)
{
    const auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>::Enter(Binder(), classScope);

    auto *paramScope = Allocator()->New<varbinder::FunctionParamScope>(Allocator(), classScope);
    auto *const functionScope = Allocator()->New<varbinder::FunctionScope>(Allocator(), paramScope);
    functionScope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(functionScope);

    const auto funcParamCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(Binder(), paramScope);

    auto [func, id] = CreateScriptFunctionForConstructor(functionScope);

    paramScope->BindNode(func);
    functionScope->BindNode(func);

    auto *const signatureInfo = CreateSignatureInfo();
    auto *const signature = CreateSignature(signatureInfo, GlobalUndefinedType(), func);
    func->SetSignature(signature);

    Binder()->BuildInternalNameWithCustomRecordTable(func, recordTable);
    Binder()->BuildFunctionName(func);
    if (!recordTable->IsExternal()) {
        Binder()->FunctionScopes().push_back(functionScope);
    }

    auto *funcExpr = ProgramAllocNode<ir::FunctionExpression>(func);
    auto *const ctor =

        ProgramAllocNode<ir::MethodDefinition>(ir::MethodDefinitionKind::CONSTRUCTOR,

                                               id->Clone(Allocator(), classScope->Node()), funcExpr,
                                               ir::ModifierFlags::NONE, Allocator(), false);

    auto *const funcType = CreateMethodType(id->Name(), {{signature}, Allocator()->Adapter()});
    ctor->SetTsType(funcType);

    return ctor;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Readonly utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
Type *Checker::GetReadonlyType(Type *type)
{
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::READONLY)>();
    if (const auto found = typeCache.find(type); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, type](Type *readonlyType) {
        typeCache.emplace(type, readonlyType);
        return readonlyType;
    };

    ES2PANDA_ASSERT(type != nullptr);
    if (type->IsArrayType()) {
        auto *arrType = type->AsArrayType();
        ArrayType *const clonedArrayType = Allocator()->New<ArrayType>(arrType->ElementType(), arrType->IsValueArray(),
                                                                        arrType->AssemblyElementType());
        ES2PANDA_ASSERT(clonedArrayType != nullptr);
        clonedArrayType->AddTypeFlag(TypeFlag::READONLY);
        return cacheType(clonedArrayType);
    }
    if (type->IsTupleType()) {
        Type *const clonedType = type->Clone(this);
        clonedType->AddTypeFlag(TypeFlag::READONLY);
        return cacheType(clonedType);
    }

    if (type->IsObjectType()) {
        type->AsObjectType()->InstanceFields(this);
        auto *clonedType = type->Clone(this)->AsObjectType();
        MakePropertiesReadonly(clonedType);
        return cacheType(clonedType);
    }

    if (type->IsTypeParameter()) {
        return cacheType(Allocator()->New<ReadonlyType>(type->AsTypeParameter()));
    }

    if (type->IsUnionType()) {
        std::vector<Type *> unionTypes;
        for (auto *t : type->AsUnionType()->ConstituentTypes()) {
            unionTypes.emplace_back(t->IsObjectType() ? GetReadonlyType(t) : t->Clone(this));
        }
        return cacheType(CreateUnionType(std::move(unionTypes)));
    }

    return type;
}

template <PropertyType PROP_TYPE>
void Checker::MakePropertyReadonly(ObjectType *const classType, varbinder::LocalVariable *const prop)
{
    auto const propType = prop->Declaration()->Node()->Check(this);

    auto *newDecl = Allocator()->New<varbinder::ReadonlyDecl>(prop->Name(), prop->Declaration()->Node());
    auto *const propCopy = prop->Copy(Allocator(), newDecl);
    propCopy->AddFlag(varbinder::VariableFlags::READONLY);
    propCopy->SetTsType(propType);

    classType->RemoveProperty<PROP_TYPE>(prop);
    classType->AddProperty<PROP_TYPE>(propCopy);
}

void Checker::MakePropertiesReadonly(ObjectType *const classType)
{
    classType->AddTypeFlag(TypeFlag::READONLY);

    for (auto const &prop : classType->InstanceFields(this)) {
        MakePropertyReadonly<PropertyType::INSTANCE_FIELD>(classType, prop.second);
    }

    for (auto const &prop : classType->StaticFields(this)) {
        MakePropertyReadonly<PropertyType::STATIC_FIELD>(classType, prop.second);
    }

    if (classType->SuperType() != nullptr) {
        auto *const superProp = classType->SuperType()->Clone(this)->AsObjectType();
        MakePropertiesReadonly(superProp);
        if (classType->SuperType() == GlobalObjectType()) {
            superProp->SetSuperType(GlobalObjectType());
        }

        classType->SetSuperType(superProp);
    }
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Required utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
Type *Checker::HandleRequiredType(Type *typeToBeRequired)
{
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::REQUIRED)>();
    if (const auto found = typeCache.find(typeToBeRequired); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, typeToBeRequired](Type *requiredType) {
        typeCache.emplace(typeToBeRequired, requiredType);
        return requiredType;
    };

    if (typeToBeRequired->IsTypeParameter()) {
        auto *const requiredClone = typeToBeRequired->Clone(this);
        requiredClone->AddTypeFlag(TypeFlag::REQUIRED_TYPE_PARAMETER);
        return cacheType(requiredClone);
    }

    if (typeToBeRequired->IsUnionType()) {
        std::vector<Type *> unionTypes;
        for (auto *type : typeToBeRequired->AsUnionType()->ConstituentTypes()) {
            if (type->IsObjectType()) {
                type = type->Clone(this);
                ES2PANDA_ASSERT(type != nullptr);
                MakePropertiesNonNullish(type->AsObjectType());
            }

            if (type->IsNullType() || type->IsUndefinedType()) {
                continue;
            }

            unionTypes.emplace_back(type);
        }

        return cacheType(CreateUnionType(std::move(unionTypes)));
    }

    if (typeToBeRequired->IsObjectType()) {
        typeToBeRequired->AsObjectType()->InstanceFields(this);  // call to instantiate properties
    }

    typeToBeRequired = typeToBeRequired->Clone(this);

    MakePropertiesNonNullish(typeToBeRequired->AsObjectType());

    return cacheType(typeToBeRequired);
}

void Checker::MakePropertiesNonNullish(ObjectType *const classType)
{
    classType->AddObjectFlag(ObjectFlags::REQUIRED);
    classType->InstanceFields(this);

    for (const auto &[_, propVar] : classType->InstanceFields(this)) {
        MakePropertyNonNullish<PropertyType::INSTANCE_FIELD>(classType, propVar);
    }

    for (const auto &[_, propVar] : classType->StaticFields(this)) {
        MakePropertyNonNullish<PropertyType::STATIC_FIELD>(classType, propVar);
    }

    if (classType->SuperType() != nullptr) {
        auto *const superRequired = classType->SuperType()->Clone(this)->AsObjectType();
        MakePropertiesNonNullish(superRequired);
        if (classType->SuperType() == GlobalObjectType()) {
            superRequired->SetSuperType(GlobalObjectType());
        }

        classType->SetSuperType(superRequired);
    }
}

template <PropertyType PROP_TYPE>
void Checker::MakePropertyNonNullish(ObjectType *const classType, varbinder::LocalVariable *const prop)
{
    auto *const propType = prop->TsType();
    auto *const nonNullishPropType = GetNonNullishType(propType);

    auto *const propCopy = prop->Copy(Allocator(), prop->Declaration());
    ES2PANDA_ASSERT(propCopy != nullptr);
    propCopy->SetTsType(nonNullishPropType);
    classType->RemoveProperty<PROP_TYPE>(prop);
    classType->AddProperty<PROP_TYPE>(propCopy);
}

static bool StringEqualsPropertyName(const util::StringView pname1, const ir::Expression *const prop2Key)
{
    util::StringView pname2;
    if (prop2Key->IsStringLiteral()) {
        pname2 = prop2Key->AsStringLiteral()->Str();
    } else if (prop2Key->IsIdentifier()) {
        pname2 = prop2Key->AsIdentifier()->Name();
    }

    return pname1 == pname2;
}

void Checker::ValidateObjectLiteralForRequiredType(const ObjectType *const requiredType,
                                                   const ir::ObjectExpression *const initObjExpr)
{
    auto initObjExprContainsField = [&initObjExpr](const util::StringView pname1) {
        return std::find_if(initObjExpr->Properties().begin(), initObjExpr->Properties().end(),
                            [&pname1](const ir::Expression *const initProp) {
                                return StringEqualsPropertyName(pname1, initProp->AsProperty()->Key());
                            }) != initObjExpr->Properties().end();
    };

    if (requiredType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        for (const auto *method : requiredType->GetDeclNode()->AsTSInterfaceDeclaration()->Body()->Body()) {
            if (!method->IsMethodDefinition()) {
                continue;
            }
            auto *func = method->AsMethodDefinition()->Function();
            ES2PANDA_ASSERT(func != nullptr);
            if (!func->IsGetter()) {
                continue;
            }

            auto fieldname = method->AsMethodDefinition()->Key()->AsIdentifier()->Name();
            if (!initObjExprContainsField(fieldname)) {
                LogError(diagnostic::REQUIRED_PROP_MISSING_INIT, {fieldname, requiredType->Name()},
                         initObjExpr->Start());
            }
        }

        return;
    }

    for (const auto &[propName, _] : requiredType->InstanceFields(this)) {
        if (!initObjExprContainsField(propName)) {
            LogError(diagnostic::REQUIRED_PROP_MISSING_INIT, {propName, requiredType->Name()}, initObjExpr->Start());
        }
    }
}

}  // namespace ark::es2panda::checker
