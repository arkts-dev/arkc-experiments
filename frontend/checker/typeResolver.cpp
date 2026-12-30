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
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/functionType.h"
#include "ir/ets/nonNullishTypeNode.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsThisType.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "util/helpers.h"

#include <vector>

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

static checker::Type *HandleArrayType(checker::Checker *checker, ir::TypeReference *ref, bool isValueArray)
{
    auto *elementType = checker::TypeResolver(checker).Resolve(ref->TypeArguments()->Params()[0]);
    if (ContainsTypeError(elementType)) {
        return checker->GlobalTypeError();
    }
    if (!isValueArray) {
        elementType = checker->MaybeBoxType(elementType);
    }

    if (isValueArray && !checker->MaybeUnboxType(elementType)->IsPrimitiveType()) {
        checker->LogError(diagnostic::INVALID_VALUE_ARRAY_ELEMENT_TYPE, {}, ref->Start());
        return checker->GlobalTypeError();
    }

    return checker->CreateArrayType(elementType, isValueArray);
}

static Type *NonGenericBuiltin(Checker *checker, util::StringView name)
{
    if (name == compiler::Signatures::ANY_TYPE_NAME) {
        return checker->GlobalAnyType();
    }
    if (name == compiler::Signatures::UNDEFINED) {
        return checker->GlobalUndefinedType();
    }
    if (name == compiler::Signatures::NULL_LITERAL) {
        return checker->GlobalNullType();
    }
    if (name == compiler::Signatures::NEVER_TYPE_NAME) {
        return checker->GlobalNeverType();
    }
    return nullptr;
}

static Type *CheckPredefinedBuiltinTypes(Checker *checker, ir::TypeReference *ref)
{
    auto *ident = ref->TargetName();
    auto const name = ident->Name();
    if (auto *type = NonGenericBuiltin(checker, name); type != nullptr) {
        if (ref->TypeArguments() != nullptr) {
            checker->LogError(diagnostic::NON_GENERIC_TYPE, {name}, ident->Start());
            return checker->GlobalTypeError();
        }
        return type;
    }
    bool const isArray = name == compiler::Signatures::FIXED_ARRAY_TYPE_NAME ||
                         name == compiler::Signatures::VALUE_ARRAY_TYPE_NAME;
    if (!isArray && name != compiler::Signatures::AWAITED_TYPE_NAME &&
        name != compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        return nullptr;
    }
    if (ref->TypeArguments() == nullptr || ref->TypeArguments()->Params().size() != 1) {
        checker->LogError(diagnostic::BUILTIN_TYPE_ARGUMENT_COUNT, {name}, ident->Start());
        return checker->GlobalTypeError();
    }
    if (isArray) {
        return HandleArrayType(checker, ref, name == compiler::Signatures::VALUE_ARRAY_TYPE_NAME);
    }
    return checker->HandleUtilityTypeParameterNode(ref->TypeArguments(), ident);
}

static bool IsOwnAliasConstraint(ir::TypeReference *ref, ir::TSTypeAliasDeclaration *typeAliasDecl)
{
    auto *parameters = typeAliasDecl->TypeParams();
    if (parameters == nullptr) {
        return false;
    }
    for (auto *parameter : parameters->Params()) {
        if (parameter->Constraint() == ref) {
            return true;
        }
    }
    return false;
}

static checker::Type *HandleUnsafeVarianceModifier(checker::Checker *checker, checker::Type *baseType,
                                                   const ir::AnnotationUsage *annotation)
{
    if (baseType->IsTypeParameter() &&
        annotation->GetBaseName()->Name().Is(compiler::Signatures::ANNO_UNSAFE_VARIANCE)) {
        auto *parameter = baseType->AsTypeParameter();
        return parameter->AllowsUnsafeVariance()
                   ? parameter
                   : checker->Allocator()->New<TypeParameter>(checker->Types(), parameter, true);
    }

    return baseType;
}

static Type *ApplyTypeAnnotations(Checker *checker, ir::TypeNode *node, Type *originalType)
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

    if (!CheckConstituentTypesValid(types)) {
        node->SetTsType(checker->GlobalTypeError());
    } else {
        node->SetTsType(checker::CreateUnionType(checker, std::move(types)));
    }
    return node->TsType();
}

static Type *ResolveNode(Checker *checker, ir::FunctionType *node)
{
    return checker->Analyzer().CheckNode(node);
}

static bool IsInstanceofTarget(const ir::AstNode *node)
{
    // Only the type syntax tested by instanceof allows omitted arguments.
    // Generic arguments and declarations reached during resolution keep their
    // own rules even if resolving this reference brought them into scope.
    auto *parent = node->Parent();
    while (parent != nullptr && (parent->IsUnionType() || parent->IsTuple() || parent->IsTSArrayType())) {
        node = parent;
        parent = node->Parent();
    }
    return parent != nullptr && parent->IsBinaryExpression() && parent->AsBinaryExpression()->Right() == node &&
           parent->AsBinaryExpression()->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF;
}

static Type *ResolveNamedType(Checker *checker, ir::TypeReference *reference)
{
    // Select the declaration before visiting its arguments. A recursive
    // argument needs to know whether its owner is a class or a type alias.
    auto *name = reference->TargetName();
    if (name->IsErrorPlaceHolder() ||
        (reference->IsQualified() && checker->ResolveQualifiedTypeName(reference) == nullptr)) {
        return checker->GlobalTypeError();
    }
    auto *arguments = reference->TypeArguments();
    if (arguments != nullptr) {
        for (auto *param : arguments->Params()) {
            checker->CheckAnnotations(param);
            if (param->IsTypeReference()) {
                checker->Analyzer().CheckNode(param);
            }
        }
    }

    if (!reference->IsQualified()) {
        if (auto *builtin = CheckPredefinedBuiltinTypes(checker, reference); builtin != nullptr) {
            return builtin;
        }
    }

    auto *variable = name->Variable();
    if (variable != nullptr && variable->Declaration()->IsTypeAliasDecl()) {
        auto *alias = variable->Declaration()->Node()->AsTSTypeAliasDeclaration();
        if (IsOwnAliasConstraint(reference, alias)) {
            checker->LogError(diagnostic::CYCLIC_TYPE_ALIAS, {}, reference->Start());
            return checker->GlobalTypeError();
        }
        return checker->HandleTypeAlias(name, arguments, alias);
    }

    auto *base = checker->GetReferencedTypeBase(name);
    ES2PANDA_ASSERT(base != nullptr);
    if (base->IsObjectType()) {
        if (arguments == nullptr && IsInstanceofTarget(reference)) {
            return checker->RemoveUndefinedType(EffectiveTypeQuery(checker).GetInstanceofUpperBound(base));
        }
        return checker::InstantiateType(checker, base->AsObjectType(), arguments, reference->Start());
    }
    if (arguments != nullptr && !base->IsTypeError()) {
        checker->LogError(diagnostic::NON_GENERIC_TYPE, {base}, reference->Start());
        return checker->GlobalTypeError();
    }
    return base;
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

    bool readonly = node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER);
    return node->SetTsType(checker->CreateTupleType(std::move(typeList), readonly, node->Start()));
}

// An annotation on a use of an alias qualifies only the outer callable.
// Preserve the shared alias target, including the kinds of nested callbacks.
static Type *QualifyCallable(Checker *checker, Type *type, plugin::CallableKind const *kind)
{
    if (type->IsUnionType()) {
        std::vector<Type *> members;
        bool changed = false;
        for (auto *member : type->AsUnionType()->ConstituentTypes()) {
            auto *qualified = QualifyCallable(checker, member, kind);
            changed |= qualified != member;
            members.push_back(qualified);
        }
        return changed ? CreateUnionType(checker, std::move(members)) : type;
    }
    if (!type->IsArrowType()) {
        return type;
    }
    auto *signature = type->AsArrowType()->ArrowSignature();
    if (signature->Kind() == kind) {
        return type;
    }
    auto *info = checker->Allocator()->New<SignatureInfo>(signature->GetSignatureInfo());
    info->kind = kind;
    Signature qualified(info, signature->ReturnType(), nullptr, signature->Flags(), signature->Owner(),
                        signature->OwnerVar());
    return checker->CreateArrowType(&qualified);
}

static Type *ResolveNode(Checker *checker, ir::TypeReference *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    auto *type = ResolveNamedType(checker, node);
    if (node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER) && !type->IsTypeError()) {
        if (!type->IsResizableArrayType() && !type->IsTupleType()) {
            checker->LogError(diagnostic::INVALID_READONLY_TARGET, {type}, node->Start());
            return node->SetTsType(checker->GlobalTypeError());
        }
        type = checker->GetReadonlyCollectionType(type);
    }

    type = ApplyTypeAnnotations(checker, node, type);
    if (type->IsArrowType() || type->IsUnionType()) {
        if (auto *kind = DeclaredCallableKind(checker, node)) {
            type = QualifyCallable(checker, type, kind);
        }
    }
    return node->SetTsType(type);
}

static Type *ResolveNode(Checker *checker, ir::TSArrayType *node)
{
    if (node->TsType() != nullptr) {
        return node->TsType();
    }
    checker->CheckAnnotations(node);
    Type *element = checker->Analyzer().CheckNode(node->ElementType());
    bool readonly = node->HasAnyModifier(ir::ModifierFlags::READONLY_PARAMETER);
    if (!node->IsAnnotationField()) {
        if (element->IsTypeError()) {
            return node->SetTsType(element);
        }
        auto *type = readonly ? checker->CreateReadonlyArrayType(element) : checker->CreateResizableArrayType(element);
        return node->SetTsType(ApplyTypeAnnotations(checker, node, type));
    }

    // Annotation fields store primitive constants in value arrays. Reference slots admit undefined.
    bool valueArray = checker->MaybeUnboxType(element)->IsPrimitiveType();
    if (!valueArray && (element->IsStringType() || element->IsEnumType())) {
        element = CreateUnionType(checker, {element, checker->GlobalUndefinedType()});
    }
    return node->SetTsType(checker->CreateArrayType(element, valueArray, readonly));
}

static Type *ResolveNode(Checker *checker, ir::NonNullishTypeNode *node)
{
    return node->TsType() != nullptr ? node->TsType() : checker->Analyzer().CheckNode(node);
}

static Type *ResolveNode(Checker *checker, ir::TSThisType *node)
{
    auto *containingClass = util::Helpers::GetContainingObjectType(node);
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
            checker->Types().CheckType(node->TsType());
            ES2PANDA_ASSERT(node->TsType() != nullptr);
            return node->TsType();
        case ir::AstNodeType::UNION_TYPE:
            return ResolveNode(checker, node->AsUnionType());
        case ir::AstNodeType::FUNCTION_TYPE:
            return ResolveNode(checker, node->AsFunctionType());
        case ir::AstNodeType::PRIMITIVE_TYPE:
            return ResolveNode(checker, node->AsPrimitiveType());
        case ir::AstNodeType::UNDEFINED_TYPE:
            return ResolveNode(checker, node->AsUndefinedType());
        case ir::AstNodeType::NULL_TYPE:
            return ResolveNode(checker, node->AsNullType());
        case ir::AstNodeType::TUPLE:
            return ResolveNode(checker, node->AsTuple());
        case ir::AstNodeType::TYPE_REFERENCE:
            return ResolveNode(checker, node->AsTypeReference());
        case ir::AstNodeType::TS_ARRAY_TYPE:
            return ResolveNode(checker, node->AsTSArrayType());
        case ir::AstNodeType::NON_NULLISH_TYPE:
            return ResolveNode(checker, node->AsNonNullishTypeNode());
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
