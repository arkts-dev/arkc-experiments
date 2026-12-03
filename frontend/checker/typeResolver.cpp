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
#include "checker/ets/typeRelationContext.h"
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
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/brokenTypeNode.h"
#include "ir/ets/functionType.h"
#include "ir/ets/keyofType.h"
#include "ir/ets/nonNullishTypeNode.h"
#include "ir/ets/nullishTypes.h"
#include "ir/ets/primitiveType.h"
#include "ir/ets/stringLiteralType.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsArrayType.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsQualifiedName.h"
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
        return checker->HandleUtilityTypeParameterNode(ref->TypeParams(), ident);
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
        auto *parameter = baseType->AsTypeParameter();
        return parameter->AllowsUnsafeVariance()
                   ? parameter
                   : checker->Allocator()->New<TypeParameter>(checker->Types(), parameter, true);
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

// Opaque annotations are semantic inputs supplied by lowerings and plugins. A
// rebind discards their cached result, just as it does for source type syntax.
// Resolve nominal identities again instead of copying old members/signatures.
static Type *ImportOpaqueType(Checker *checker, Type *input)
{
    if (input->IsTypeParameter()) {
        auto *parameter = input->AsTypeParameter();
        auto *decl = parameter->GetDeclNode();
        if (decl == nullptr) {
            return input;
        }
        auto *current = checker->SetUpParameterType(decl);
        if (current == parameter->GetOriginal()) {
            return input;
        }
        if (current->AllowsUnsafeVariance() != parameter->AllowsUnsafeVariance()) {
            current =
                checker->Allocator()->New<TypeParameter>(checker->Types(), current, parameter->AllowsUnsafeVariance());
        }
        return current;
    }
    if (input->IsIntersectionType()) {
        std::vector<Type *> members;
        for (auto *member : input->AsIntersectionType()->ConstituentTypes())
            members.push_back(ImportOpaqueType(checker, member));
        return CreateIntersectionType(checker, std::move(members));
    }
    if (input->IsDifferenceType()) {
        auto *difference = input->AsDifferenceType();
        return CreateDifferenceType(checker, ImportOpaqueType(checker, difference->Minuend()),
                                    ImportOpaqueType(checker, difference->Subtrahend()));
    }
    if (input->IsReadonlyType()) {
        return checker->GetReadonlyType(ImportOpaqueType(checker, input->AsReadonlyType()->GetUnderlying()));
    }
    if (input->IsAwaitedType()) {
        auto *operand = ImportOpaqueType(checker, input->AsAwaitedType()->GetUnderlying());
        return checker->HandleAwaitedUtilityType(operand);
    }
    if (input->IsReturnTypeUtilityType()) {
        return checker->HandleReturnTypeUtilityType(
            ImportOpaqueType(checker, input->AsReturnTypeUtilityType()->GetUnderlying()));
    }
    if (input->IsWildcardType()) {
        auto *parameter = ImportOpaqueType(checker, input->AsWildcardType()->GetUnderlying())->AsTypeParameter();
        return checker->Allocator()->New<WildcardType>(checker->Types(), parameter);
    }
    if (input->IsArrowType()) {
        auto *signature = input->AsArrowType()->ArrowSignature();
        auto *info = checker->Allocator()->New<SignatureInfo>(signature->GetSignatureInfo());
        bool changed = false;
        auto import = [&](Type *type) {
            auto *result = ImportOpaqueType(checker, type);
            changed = changed || result != type;
            return result;
        };
        for (auto *&parameter : info->typeParams) {
            parameter = import(parameter);
        }
        for (auto *&parameter : info->params) {
            parameter = checker->Allocator()->New<SignatureParameter>(*parameter, import(parameter->TsType()));
        }
        if (info->restVar != nullptr) {
            info->restVar = checker->Allocator()->New<SignatureParameter>(
                *info->restVar, import(info->restVar->TsType()));
        }
        auto *returnType = import(signature->ReturnType());
        if (!changed) {
            return input;
        }
        auto *result = checker->Allocator()->New<Signature>(info, returnType, nullptr, signature->Flags());
        return checker->CreateArrowType(result);
    }
    if (input->IsArrayType()) {
        auto *array = input->AsArrayType();
        auto *element = ImportOpaqueType(checker, array->ElementType());
        if (element == array->ElementType()) {
            return input;
        }
        auto *result = checker->CreateArrayType(element, array->IsValueArray());
        return input->HasTypeFlag(TypeFlag::READONLY) ? checker->GetReadonlyType(result) : result;
    }
    if (input->IsUnionType()) {
        std::vector<Type *> types;
        bool changed = false;
        for (auto *type : input->AsUnionType()->ConstituentTypes()) {
            types.push_back(ImportOpaqueType(checker, type));
            changed = changed || types.back() != type;
        }
        return changed ? CreateUnionType(checker, std::move(types)) : input;
    }
    if (input->IsTupleType()) {
        std::vector<Type *> types;
        bool changed = false;
        for (auto *type : input->AsTupleType()->GetTupleTypesList()) {
            types.push_back(ImportOpaqueType(checker, type));
            changed = changed || types.back() != type;
        }
        return changed ? checker->CreateTupleType(std::move(types), input->HasTypeFlag(TypeFlag::READONLY)) : input;
    }
    if (!input->IsObjectType()) {
        return input;
    }

    auto *object = input->AsObjectType();
    if (auto *projection = object->GetUtilityProjection(); projection != nullptr) {
        Type *result = ImportOpaqueType(checker, projection->source);
        if (projection->removeNullish)
            result = checker->HandleRequiredType(result);
        if (projection->optional)
            result = checker->CreatePartialType(result);
        if (input->HasTypeFlag(TypeFlag::READONLY))
            result = checker->GetReadonlyType(result);
        return result;
    }
    // Recheck regenerates utility declarations. Import the source declaration
    // and reconstruct its projection instead of retaining a detached symbol.
    bool const isPartial = object->IsPartial();
    auto *decl = isPartial ? object->PartialSourceDeclaration() : object->GetDeclNode();
    varbinder::Variable *binding = nullptr;
    if (decl != nullptr && decl->IsClassDefinition()) {
        binding = decl->AsClassDefinition()->Ident()->Variable();
    } else if (decl != nullptr && decl->IsTSInterfaceDeclaration()) {
        binding = decl->AsTSInterfaceDeclaration()->Id()->Variable();
    }
    if (binding == nullptr) {
        return input;
    }
    auto *current = checker->GetTypeOfVariable(binding);
    if (current->IsTypeError()) {
        return current;
    }
    ES2PANDA_ASSERT(current->IsObjectType());
    bool changed = current != object->GetOriginalBaseType();
    ArenaVector<Type *> arguments {checker->Allocator()->Adapter()};
    for (auto *argument : object->TypeArguments()) {
        auto *imported = ImportOpaqueType(checker, argument);
        changed = changed || imported != argument;
        arguments.push_back(imported);
    }
    if (!changed) {
        return input;
    }
    if (current->AsObjectType()->TypeArguments().size() != arguments.size()) {
        checker->LogError(diagnostic::GENERIC_TYPE_PARAM_COUNT_MISMATCH,
                          {current, current->AsObjectType()->TypeArguments().size(), arguments.size()}, decl->Start());
        return checker->GlobalTypeError();
    }
    auto *result =
        arguments.empty() ? current : current->AsObjectType()->SubstituteArguments(checker->Relation(), arguments);
    if (isPartial) {
        result = checker->CreatePartialType(result);
    }
    if (object->IsRequired()) {
        result = checker->HandleRequiredType(result);
    }
    if (input->HasTypeFlag(TypeFlag::READONLY)) {
        result = checker->GetReadonlyType(result);
    }
    return result;
}

static Type *ResolveNode(Checker *checker, ir::OpaqueTypeNode *node, Type *input)
{
    checker->Types().CheckType(node->TsType() != nullptr ? node->TsType() : input);
    return node->TsType() != nullptr ? node->TsType() : node->SetTsType(ImportOpaqueType(checker, input));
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

static bool IsInstanceofTarget(ir::TypeReferencePart const *part)
{
    auto *node = part->Parent();
    if (node == nullptr || !node->IsTypeReference()) {
        return false;
    }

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
        if (node->TypeParams() == nullptr && IsInstanceofTarget(node)) {
            return node->SetTsType(
                checker->RemoveUndefinedType(EffectiveTypeQuery(checker).GetInstanceofUpperBound(baseType)));
        }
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
    auto *element = TypeResolver(checker).Resolve(node->ElementType());
    bool valueArray = false;
    if (node->IsAnnotationField()) {
        // Annotation fields store integer and other primitive constants in value arrays.
        // String and enum fields use reference arrays, whose slots admit undefined.
        valueArray = checker->MaybeUnboxType(element)->IsPrimitiveType();
        if (!valueArray && (element->IsStringType() || element->IsEnumType())) {
            element = CreateUnionType(checker, {element, checker->GlobalUndefinedType()});
        }
    }
    Type *type = checker->CreateArrayType(element, valueArray);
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
            return ResolveNode(checker, node->AsOpaqueTypeNode(), node->AsOpaqueTypeNode()->InputType());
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
