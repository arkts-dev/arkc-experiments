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

#include "checker/typeCreation.h"
#include "checker/typeResolver.h"
#include "checker/declarations.h"
#include "checker/types/ets/tupleType.h"

#include <vector>
#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/statements/annotationUsage.h"
#include "ir/opaqueTypeNode.h"
#include "ir/ets/unionType.h"
#include "ir/ets/functionType.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/stringLiteralType.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ets/nonNullishTypeNode.h"
#include "ir/ets/keyofType.h"
#include "ir/ts/tsThisType.h"
#include "ir/brokenTypeNode.h"

namespace ark::es2panda::checker {

static bool CheckConstituentTypesValid(std::vector<checker::Type *> const &constituentTypes)
{
    for (auto &it : constituentTypes) {
        if (it->IsTypeError()) {
            return false;
        }
    }
    return true;
}

static checker::Type *HandleArrayType(checker::Checker *checker, ir::TypeReferencePart *ref, bool isValueArray)
{
    auto typeParams = ref->TypeParams();
    if (typeParams == nullptr || typeParams->Params().size() != 1) {
        checker->LogError(diagnostic::FIXED_ARRAY_PARAM_ERROR, {}, ref->Start());
        return checker->GlobalTypeError();
    }

    checker::Type *elementType = checker::TypeResolver(checker).Resolve(typeParams->Params()[0]);
    if (!isValueArray) {
        elementType = checker->MaybeBoxType(elementType);
    }

    if (isValueArray && !checker->MaybeUnboxType(elementType)->IsPrimitiveType()) {
        checker->LogError(diagnostic::VALUE_ARRAY_PRIMITIVE_REQUIRED, {}, ref->Start());
        return checker->GlobalTypeError();
    }

    return checker->CreateArrayType(elementType, isValueArray);
}

static checker::Type *HandlePartialType(checker::Checker *const checker, ir::TypeReferencePart *ref)
{
    auto *baseType = checker->HandleUtilityTypeParameterNode(ref->TypeParams(), ref->GetIdent());
    if (baseType != nullptr && baseType->IsObjectType() && !baseType->AsObjectType()->TypeArguments().empty()) {
        // we treat Partial<A<T,D>> class as a different copy from A<T,D> now,
        // but not a generic type param for Partial<>
        ArenaVector<checker::Type *> typeArgTypes(baseType->AsObjectType()->TypeArguments());
        baseType = checker::InstantiateType(checker, baseType->AsObjectType(), std::move(typeArgTypes), ref->Start());
    }
    return baseType;
}

static checker::Type *CheckPredefinedBuiltinTypes(checker::Checker *const checker, ir::TypeReferencePart *ref)
{
    auto const ident = ref->GetIdent();
    if (ident->Name() == compiler::Signatures::ANY_TYPE_NAME) {
        return checker->GlobalAnyType();
    }
    if (ident->Name() == compiler::Signatures::ANY) {
        checker->LogError(diagnostic::ANY_TYPE_ANNOTATION_FORBIDDEN, {}, ident->Start());
        return checker->GlobalTypeError();
    }
    if (ident->Name() == compiler::Signatures::UNDEFINED) {
        return checker->GlobalUndefinedType();
    }
    if (ident->Name() == compiler::Signatures::NULL_LITERAL) {
        return checker->GlobalNullType();
    }
    if (ident->Name() == compiler::Signatures::NEVER_TYPE_NAME) {
        return checker->GlobalNeverType();
    }

    if (ident->Name() == compiler::Signatures::READONLY_TYPE_NAME ||
        ident->Name() == compiler::Signatures::REQUIRED_TYPE_NAME ||
        ident->Name() == compiler::Signatures::AWAITED_TYPE_NAME ||
        ident->Name() == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        return checker->HandleUtilityTypeParameterNode(ref->TypeParams(), ident);
    }
    if (ident->Name() == compiler::Signatures::PARTIAL_TYPE_NAME) {
        return HandlePartialType(checker, ref);
    }
    if (ident->Name() == compiler::Signatures::FIXED_ARRAY_TYPE_NAME) {
        return HandleArrayType(checker, ref, false);
    }
    if (ident->Name() == compiler::Signatures::VALUE_ARRAY_TYPE_NAME) {
        return HandleArrayType(checker, ref, true);
    }
    return nullptr;
}

[[maybe_unused]] static bool CheckTypeAliaLoop(ir::TypeReferencePart *ref, varbinder::Variable *variable)
{
    auto typeAliasDecl = variable->Declaration()->Node()->AsTSTypeAliasDeclaration();
    auto typeDeclaration = typeAliasDecl->TypeParams();
    if (typeDeclaration == nullptr) {
        return false;
    }

    for (auto *param : typeDeclaration->Params()) {
        auto constraint = param->Constraint();
        if (constraint == nullptr || !constraint->IsTypeReference()) {
            continue;
        }

        auto part = constraint->AsTypeReference()->Part();
        if (part == ref) {
            return true;
        }
    }

    return false;
}

static Type *ResolveInternalType(Checker *checker, ir::TypeReferencePart *node)
{
    auto const name = node->Name();
    ES2PANDA_ASSERT(name->IsIdentifier() || name->IsTSQualifiedName());

    ir::Identifier *const ident = node->GetIdent();
    varbinder::Variable *variable = nullptr;

    if (name->IsIdentifier()) {
        variable = ident->Variable();
    } else {
        if (name->AsTSQualifiedName()->Left()->Variable() != nullptr &&
            name->AsTSQualifiedName()->Left()->Variable()->TsType() != nullptr &&
            name->AsTSQualifiedName()->Left()->Variable()->TsType()->IsObjectType()) {
            variable = name->AsTSQualifiedName()->Left()->Variable()->TsType()->AsObjectType()->GetProperty(
                checker, ident->Name(), checker::PropertySearchFlags::SEARCH_DECL);
        }
    }

    if (variable != nullptr && variable->Declaration()->IsTypeAliasDecl()) {
        if (CheckTypeAliaLoop(node, variable)) {
            checker->LogError(diagnostic::CYCLIC_ALIAS, {}, node->Start());
            return checker->GlobalTypeError();
        }
        return checker->HandleTypeAlias(name, node->TypeParams(),
                                        variable->Declaration()->AsTypeAliasDecl()->Node()->AsTSTypeAliasDeclaration());
    }

    if (auto res = CheckPredefinedBuiltinTypes(checker, node); res != nullptr) {
        return res;
    }

    if (ident->IsErrorPlaceHolder()) {
        return checker->GlobalTypeError();
    }

    return nullptr;
}

static checker::Type *HandleUnsafeVarianceModifier(checker::Checker *checker, checker::Type *baseType,
                                                   const ir::AnnotationUsage *annotation)
{
    if (baseType->IsTypeParameter() &&
        annotation->GetBaseName()->Name().Is(compiler::Signatures::ANNO_UNSAFE_VARIANCE)) {
        auto *const annotatedType =
            baseType->Instantiate(checker->Allocator(), checker->Relation(), checker->GetGlobalTypesHolder())
                ->AsTypeParameter();
        annotatedType->SetAllowUnsafeVariance(true);
        return annotatedType;
    }

    return baseType;
}

static Type *ApplyTypeAnnotations(Checker *checker, ir::TypeReference *node, Type *originalType)
{
    if (!node->HasAnnotations()) {
        return originalType;
    }

    auto *annotatedType = originalType;

    for (auto *anno : node->Annotations()) {
        annotatedType = HandleUnsafeVarianceModifier(checker, originalType, anno);
    }

    return annotatedType;
}

static Type *ResolveNode([[maybe_unused]] Checker *checker, ir::OpaqueTypeNode *node)
{
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::UnionType *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    checker->CheckAnnotations(node);

    std::vector<checker::Type *> types;

    for (auto *it : node->Types()) {
        types.push_back(TypeResolver(checker).Resolve(it));
    }

    checker->Relation()->SetNode(node);
    if (!CheckConstituentTypesValid(types)) {
        node->SetTsType(checker->GlobalTypeError());
    } else {
        node->SetTsType(checker::CreateUnionType(checker, std::move(types)));
    }
    checker->Relation()->SetNode(nullptr);
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::FunctionType *node)
{
    return checker->Analyzer().CheckNode(node);
}

static Type *ResolveNode(Checker *checker, ir::TypeReferencePart *node)
{
    if (node->TypeParams() != nullptr) {
        for (auto *param : node->TypeParams()->Params()) {
            checker->CheckAnnotations(param);
            if (param->IsTypeReference()) {
                checker->Analyzer().CheckNode(param);
            }
        }
    }

    auto const name = node->Name();
    if (node->Previous() != nullptr) {
        checker::Type *baseType = TypeResolver(checker).Resolve(node->Previous());
        return node->SetTsType(checker->GetReferencedTypeFromBase(baseType, name));
    }

    if (name->IsIdentifier() || name->IsTSQualifiedName()) {
        node->SetTsType(ResolveInternalType(checker, node));
    }

    if (node->TsType() != nullptr) {
        return node->TsType();
    }

    checker::Type *baseType = checker->GetReferencedTypeBase(name);
    ES2PANDA_ASSERT(baseType != nullptr);

    if (baseType->IsObjectType()) {
        return node->SetTsType(
            checker::InstantiateType(checker, baseType->AsObjectType(), node->TypeParams(), node->Start()));
    }

    if (node->TypeParams() != nullptr) {
        checker->LogError(diagnostic::NOT_GENERIC, {baseType}, node->Start());
        return node->SetTsType(checker->GlobalTypeError());
    }

    return node->SetTsType(baseType);
}

static Type *ResolveNode(Checker *checker, ir::PrimitiveType *node)
{
    switch (node->GetPrimitiveType()) {
        case ir::PrimitiveKind::BYTE: {
            node->SetTsType(checker->GlobalByteBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::SHORT: {
            node->SetTsType(checker->GlobalShortBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::INT: {
            node->SetTsType(checker->GlobalIntBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::LONG: {
            node->SetTsType(checker->GlobalLongBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::FLOAT: {
            node->SetTsType(checker->GlobalFloatBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::DOUBLE: {
            node->SetTsType(checker->GlobalDoubleBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::BOOLEAN: {
            node->SetTsType(checker->GlobalBooleanBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::CHAR: {
            node->SetTsType(checker->GlobalCharBuiltinType());
            return node->TsType();
        }
        case ir::PrimitiveKind::VOID: {
            node->SetTsType(checker->GlobalUndefinedType());
            return node->TsType();
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

static Type *ResolveNode(Checker *checker, ir::UndefinedType *node)
{
    node->SetTsType(checker->GlobalUndefinedType());
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::NullType *node)
{
    node->SetTsType(checker->GlobalNullType());
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::StringLiteralType *node)
{
    node->SetTsType(checker->CreateStringLiteralType(node->Value()));
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::Tuple *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    checker->CheckAnnotations(node);

    std::vector<checker::Type *> typeList {};

    bool isTypeError = false;
    for (auto *const typeAnnotation : node->GetTupleTypeAnnotationsList()) {
        auto checkedType = checker->Analyzer().CheckNode(typeAnnotation);
        if (!isTypeError && checkedType->IsTypeError()) {
            isTypeError = true;
        }
        typeList.emplace_back(checkedType);
    }

    if (isTypeError) {
        return node->SetTsType(checker->GlobalTypeError());
    }

    return node->SetTsType(checker->CreateTupleType(std::move(typeList), node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER)));
}

static Type *ResolveNode(Checker *checker, ir::TypeReference *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    auto *type = TypeResolver(checker).Resolve(node->Part());
    if (node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER)) {
        type = checker->GetReadonlyType(type);
    }

    type = ApplyTypeAnnotations(checker, node, type);

    return node->SetTsType(type);
}

static Type *ResolveNode(Checker *checker, ir::TSArrayType *node)
{
    checker::Type *type = checker->CreateArrayType(TypeResolver(checker).Resolve(node->ElementType()), false);
    if (node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER)) {
        type = checker->GetReadonlyType(type);
    }
    node->SetTsType(type);
    return type;
}

static Type *ResolveNode(Checker *checker, ir::NonNullishTypeNode *node)
{
    return node->TsType() != nullptr ? node->TsType() : checker->Analyzer().CheckNode(node);
}

static Type *ResolveNode(Checker *checker, ir::KeyofType *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }

    auto *typeReference = TypeResolver(checker).Resolve(node->GetTypeRef());
    ES2PANDA_ASSERT(typeReference);

    if (typeReference->IsPrimitiveType()) {
        typeReference = checker->MaybeBoxType(typeReference);
    }

    if (!typeReference->IsObjectType()) {
        checker->LogError(diagnostic::KEYOF_REFERENCE_TYPE, {}, node->Start());
        node->SetTsType(checker->GlobalTypeError());
        return checker->GlobalTypeError();
    }

    checker::TypeStackElement tse(checker, node, {{diagnostic::CYCLIC_TYPE_OF, {}}}, node->Start());
    if (tse.HasTypeError()) {
        return checker->GlobalTypeError();
    }

    node->SetTsType(checker->CreateUnionFromKeyofType(typeReference->AsObjectType()));
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, [[maybe_unused]] ir::TSThisType *node)
{
    auto *containingClass = checker->Analyzer().State().ContainingClass();
    if (containingClass == nullptr) {
        return checker->GlobalTypeError();
    }
    return containingClass;
}

static Type *ResolveNode(Checker *checker, [[maybe_unused]] ir::BrokenTypeNode *node)
{
    return checker->GlobalTypeError();
}

Type *TypeResolver::Resolve(ir::TypeNode *node)
{
    auto *checker = checker_;
    switch (node->Type()) {
        case ir::AstNodeType::OPAQUE_TYPE_NODE:
            return ResolveNode(checker, node->AsOpaqueTypeNode());
        case ir::AstNodeType::UNION_TYPE:
            return ResolveNode(checker, node->AsUnionType());
        case ir::AstNodeType::FUNCTION_TYPE:
            return ResolveNode(checker, node->AsFunctionType());
        case ir::AstNodeType::TYPE_REFERENCE_PART:
            return ResolveNode(checker, node->AsTypeReferencePart());
        case ir::AstNodeType::PRIMITIVE_TYPE:
            return ResolveNode(checker, node->AsPrimitiveType());
        case ir::AstNodeType::UNDEFINED_TYPE:
            return ResolveNode(checker, node->AsUndefinedType());
        case ir::AstNodeType::NULL_TYPE:
            return ResolveNode(checker, node->AsNullType());
        case ir::AstNodeType::STRING_LITERAL_TYPE:
            return ResolveNode(checker, node->AsStringLiteralType());
        case ir::AstNodeType::TUPLE:
            return ResolveNode(checker, node->AsTuple());
        case ir::AstNodeType::TYPE_REFERENCE:
            return ResolveNode(checker, node->AsTypeReference());
        case ir::AstNodeType::TS_ARRAY_TYPE:
            return ResolveNode(checker, node->AsTSArrayType());
        case ir::AstNodeType::NON_NULLISH_TYPE:
            return ResolveNode(checker, node->AsNonNullishTypeNode());
        case ir::AstNodeType::KEYOF_TYPE:
            return ResolveNode(checker, node->AsKeyofType());
        case ir::AstNodeType::TS_THIS_TYPE:
            return ResolveNode(checker, node->AsTSThisType());
        case ir::AstNodeType::BROKEN_TYPE_NODE:
            return ResolveNode(checker, node->AsBrokenTypeNode());
        default:
            // Retain the former TypeNode default for nodes without a type annotation rule.
            return nullptr;
    }
}

}  // namespace ark::es2panda::checker
