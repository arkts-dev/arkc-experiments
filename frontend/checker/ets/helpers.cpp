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
#include "checker/typeCreation.h"
#include "checker/declarations.h"
#include "checker/typeResolver.h"
#include "ir/astNodeHelpers.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/statements/tryStatement.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/base/property.h"
#include "ir/astDump.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/superExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include <functional>
#include <type_traits>
#include <utility>
#include "checker/checker.h"

#include "checker/types/globalTypesHolder.h"
#include "checker/checkerContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/types/type.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/statements/forOfStatement.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/nameMangler.h"

namespace ark::es2panda::checker {

varbinder::Variable *Checker::FindVariableInFunctionScope(const util::StringView name,
                                                          const varbinder::ResolveBindingOptions options)
{
    return Scope() != nullptr ? Scope()->FindInFunctionScope(name, options).variable : nullptr;
}

std::pair<varbinder::Variable *, const ObjectType *> Checker::FindVariableInClassOrEnclosing(
    const util::StringView name, const ObjectType *classType)
{
    // For Annotation, it doesnot have containing class, so classType will be nullptr.
    if (classType == nullptr) {
        return {nullptr, nullptr};
    }
    const auto searchFlags = PropertySearchFlags::SEARCH_ALL | PropertySearchFlags::SEARCH_IN_BASE |
                             PropertySearchFlags::SEARCH_IN_INTERFACES |
                             PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *resolved = classType->GetProperty(this, name, searchFlags);
    while (classType->EnclosingType() != nullptr && resolved == nullptr) {
        classType = classType->EnclosingType();
        resolved = classType->GetProperty(this, name, searchFlags);
    }

    return {resolved, classType};
}

static const ObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property)
{
    if (!Checker::IsVariableStatic(property)) {
        return nullptr;
    }

    if (property->TsType() != nullptr && property->TsType()->IsMethodType()) {
        auto *funcType = property->TsType()->AsFunctionType();
        if (funcType->CallSignatures().empty()) {
            return nullptr;
        }

        auto *owner = funcType->CallSignatures()[0]->Owner();
        if (owner == nullptr || owner->GetDeclNode() == nullptr || !owner->GetDeclNode()->IsClassDefinition()) {
            return nullptr;
        }

        return owner;
    }

    if (property->Declaration() == nullptr || property->Declaration()->Node() == nullptr) {
        return nullptr;
    }

    auto *owner = property->Declaration()->Node()->Parent();
    if (owner == nullptr || !owner->IsClassDefinition() || owner->AsClassDefinition()->TsType() == nullptr) {
        return nullptr;
    }

    auto *ownerTsType = owner->AsClassDefinition()->TsType();
    if (ownerTsType == nullptr || !ownerTsType->IsObjectType()) {
        return nullptr;
    }

    return ownerTsType->AsObjectType();
}

varbinder::Variable *Checker::FindVariableInGlobal(const ir::Identifier *const identifier,
                                                   const varbinder::ResolveBindingOptions options)
{
    return Scope() != nullptr ? Scope()->FindInGlobal(identifier->Name(), options).variable : nullptr;
}

bool Checker::IsVariableStatic(const varbinder::Variable *var)
{
    CHECK_NOT_NULL(var);
    if (var->HasFlag(varbinder::VariableFlags::METHOD)) {
        return var->TsType()->IsFunctionType() &&
               var->TsType()->AsFunctionType()->CallSignatures()[0]->HasSignatureFlag(SignatureFlags::STATIC);
    }
    return var->HasFlag(varbinder::VariableFlags::STATIC);
}

bool Checker::IsVariableGetterSetter(const varbinder::Variable *var)
{
    return var != nullptr && var->TsType() != nullptr && var->TsType()->HasTypeFlag(TypeFlag::GETTER_SETTER);
}

bool Checker::IsVariableGetterSetterClassProperty(const varbinder::Variable *var)
{
    if (var == nullptr || var->Declaration() == nullptr) {
        return false;
    }
    auto *node = var->Declaration()->Node();
    return node != nullptr && node->IsClassProperty() &&
           (node->AsClassProperty()->Modifiers() & ir::ModifierFlags::GETTER_SETTER) != 0U;
}

bool Checker::IsVariableOverloadDeclaration(const varbinder::Variable *var)
{
    return var != nullptr && var->Declaration() != nullptr && var->Declaration()->Node() != nullptr &&
           var->Declaration()->Node()->IsOverloadDeclaration();
}

bool Checker::IsVariableExtensionAccessor(const varbinder::Variable *var)
{
    return var != nullptr && var->TsType() != nullptr && var->TsType()->IsFunctionType() &&
           var->TsType()->AsFunctionType()->IsExtensionAccessorType();
}

void Checker::LogUnresolvedReferenceError(ir::Identifier *const ident)
{
    if (!ident->IsErrorPlaceHolder()) {
        LogError(diagnostic::UNRESOLVED_REF, {ident->Name()}, ident->Start());
    }
}

void ThrowErrorWithSpecificCategoryName(Checker *checker, const diagnostic::DiagnosticKind &errMsg,
                                        std::string identCategoryName, ir::Identifier *ident)
{
    checker->LogError(errMsg, {identCategoryName}, ident->Start());
    ident->SetTsType(checker->GlobalTypeError());
}

void Checker::WrongContextErrorClassifyByType(ir::Identifier *ident)
{
    if (ident->IsErrorPlaceHolder()) {
        return;
    }

    std::string identCategoryName {};
    switch (static_cast<varbinder::VariableFlags>(
        ident->Variable()->Flags() &
        (varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM | varbinder::VariableFlags::METHOD |
         varbinder::VariableFlags::NAMESPACE | varbinder::VariableFlags::ANNOTATIONDECL |
         varbinder::VariableFlags::ANNOTATIONUSAGE | varbinder::VariableFlags::TYPE_ALIAS |
         varbinder::VariableFlags::TYPE))) {
        case varbinder::VariableFlags::CLASS:
            ThrowErrorWithSpecificCategoryName(this, diagnostic::NOT_AS_OBJECT, "Class", ident);
            return;

        case varbinder::VariableFlags::NAMESPACE:
            ThrowErrorWithSpecificCategoryName(this, diagnostic::NOT_AS_OBJECT, "Namespace", ident);
            return;

        case varbinder::VariableFlags::METHOD:
            identCategoryName = "Function";
            break;

        case varbinder::VariableFlags::INTERFACE:
            identCategoryName = "Interface";
            break;

        case varbinder::VariableFlags::ENUM_LITERAL:
            identCategoryName = "Enum";
            break;

        case varbinder::VariableFlags::ANNOTATIONDECL:
            [[fallthrough]];
        case varbinder::VariableFlags::ANNOTATIONUSAGE:
            identCategoryName = "Annotation";
            break;

        case varbinder::VariableFlags::TYPE:
            [[fallthrough]];
        case varbinder::VariableFlags::TYPE_ALIAS:
            identCategoryName = "Type";
            break;

        default:
            ThrowErrorWithSpecificCategoryName(this, diagnostic::ID_WRONG_CTX, ident->Name().Mutf8(), ident);
            return;
    }
    ident->SetTsType(GlobalTypeError());
    LogError(diagnostic::ID_IN_WRONG_CTX, {identCategoryName.c_str(), ident->Name()}, ident->Start());
}

void Checker::NotResolvedError(ir::Identifier *const ident, const varbinder::Variable *classVar,
                               const ObjectType *classType)
{
    if (classVar == nullptr || (classVar->TsType() != nullptr && classVar->TsType()->IsTypeError())) {
        if (ident->Name() == compiler::Signatures::DELETE) {
            LogError(diagnostic::TYPES_CANNOT_BE_MODIFIED_AT_RUNTIME, {ident->Name()}, ident->Start());
            return;
        }

        LogUnresolvedReferenceError(ident);
        return;
    }

    if (IsVariableStatic(classVar)) {
        const auto *declaringType =
            classVar->IsLocalVariable() ? GetStaticPropertyDeclType(classVar->AsLocalVariable()) : nullptr;
        LogError(diagnostic::STATIC_PROP_INVALID_CTX,
                 {ident->Name(), declaringType != nullptr ? declaringType : classType}, ident->Start());
    } else {
        if (Analyzer().HasStatus(CheckerStatus::IN_STATIC_CONTEXT)) {
            LogUnresolvedReferenceError(ident);
            return;
        }
        LogError(diagnostic::PROP_ACCESS_WITHOUT_THIS, {ident->Name()}, ident->Start());
    }
}

std::pair<const ir::Identifier *, ir::TypeNode *> Checker::GetTargetIdentifierAndType(ir::Identifier *const ident)
{
    if (ident->Parent()->IsClassProperty()) {
        const auto *const classProp = ident->Parent()->AsClassProperty();
        ES2PANDA_ASSERT(classProp->Value() && classProp->Value() == ident);
        return std::make_pair(classProp->Key()->AsIdentifier(), classProp->TypeAnnotation());
    }
    const auto *const variableDecl = ident->Parent()->AsVariableDeclarator();
    ES2PANDA_ASSERT(variableDecl->Init() && variableDecl->Init() == ident);
    return std::make_pair(variableDecl->Id()->AsIdentifier(), variableDecl->Id()->AsIdentifier()->TypeAnnotation());
}

varbinder::Variable *Checker::ExtraCheckForResolvedError(ir::Identifier *const ident)
{
    const auto [class_var, class_type] = FindVariableInClassOrEnclosing(ident->Name(), Analyzer().State().ContainingClass());
    auto *parentClass = FindAncestorGivenByType(ident, ir::AstNodeType::CLASS_DEFINITION);
    if (parentClass != nullptr && parentClass->AsClassDefinition()->IsLocal()) {
        if (parentClass != class_type->GetDeclNode()) {
            LogError(diagnostic::PROPERTY_CAPTURE,
                     {ident->Name(), class_type->Name(), parentClass->AsClassDefinition()->Ident()->Name()},
                     ident->Start());
        }
    }
    NotResolvedError(ident, class_var, class_type);
    return nullptr;
}

void Checker::SaveCapturedVariable(varbinder::Variable *const var, ir::Identifier *ident)
{
    const auto &pos = ident->Start();

    if (!Analyzer().HasStatus(CheckerStatus::IN_LAMBDA)) {
        return;
    }

    if (var->HasFlag(varbinder::VariableFlags::PROPERTY)) {
        Analyzer().State().AddCapturedVar(var, pos);
        return;
    }

    if ((!var->HasFlag(varbinder::VariableFlags::LOCAL) && !var->HasFlag(varbinder::VariableFlags::METHOD)) ||
        Analyzer().State().ContainingLambda()->IsVarFromSubscope(var)) {
        return;
    }

    const auto *scopeIter = Scope();
    while (scopeIter != var->GetScope()) {
        if (scopeIter->IsFunctionScope()) {
            Analyzer().State().AddCapturedVar(var, pos);
            return;
        }
        scopeIter = scopeIter->Parent();
    }
}

PropertySearchFlags GetInitialSearchFlags(const ir::Expression *const expr)
{
    constexpr auto FUNCTIONAL_FLAGS = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::SEARCH_FIELD;
    constexpr auto GETTER_FLAGS = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::IS_GETTER;
    constexpr auto SETTER_FLAGS = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::IS_SETTER;

    switch (expr->Parent()->Type()) {
        case ir::AstNodeType::CALL_EXPRESSION: {
            if (expr->Parent()->AsCallExpression()->Callee() == expr) {
                return PropertySearchFlags::SEARCH_ALL;
            }
            break;
        }
        case ir::AstNodeType::OVERLOAD_DECLARATION: {
            return FUNCTIONAL_FLAGS | GETTER_FLAGS;
            break;
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            if (expr->Parent()->AsNewClassInstanceExpression()->GetTypeRef() == expr) {
                return PropertySearchFlags::SEARCH_DECL;
            }
            break;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            return PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL | GETTER_FLAGS;
        }
        case ir::AstNodeType::UPDATE_EXPRESSION:
        case ir::AstNodeType::UNARY_EXPRESSION:
        case ir::AstNodeType::BINARY_EXPRESSION: {
            return PropertySearchFlags::SEARCH_FIELD | GETTER_FLAGS;
        }
        case ir::AstNodeType::ASSIGNMENT_EXPRESSION: {
            const auto *const assignmentExpr = expr->Parent()->AsAssignmentExpression();

            if (assignmentExpr->Left() == expr) {
                if (assignmentExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
                    return PropertySearchFlags::SEARCH_FIELD | SETTER_FLAGS;
                }
                return PropertySearchFlags::SEARCH_FIELD | GETTER_FLAGS | SETTER_FLAGS;
            }

            return PropertySearchFlags::SEARCH_FIELD | GETTER_FLAGS;
        }
        default: {
            break;
        }
    }

    return PropertySearchFlags::SEARCH_FIELD | FUNCTIONAL_FLAGS | GETTER_FLAGS;
}

void Checker::ValidateAccessorIdentifier(ir::Identifier *ident)
{
    if (!IsVariableGetterSetter(ident->Variable())) {
        return;
    }

    auto searchFlag = GetInitialSearchFlags(ident);
    auto propType = ident->Variable()->TsType()->AsFunctionType();
    if ((searchFlag & PropertySearchFlags::IS_GETTER) != 0) {
        if (propType->FindGetter() == nullptr) {
            LogError(diagnostic::READ_FROM_WRITEONLY_PROP, {}, ident->Start());
            return;
        }
    }

    if ((searchFlag & PropertySearchFlags::IS_SETTER) != 0) {
        if (propType->FindSetter() == nullptr) {
            LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, ident->Start());
            return;
        }
    }
}

Type *Checker::ResolveIdentifier(ir::Identifier *ident)
{
    auto *resolved = ident->Variable();
    if (resolved != nullptr && !resolved->HasFlag(varbinder::VariableFlags::LOCAL)) {
        SaveCapturedVariable(resolved, ident);
        return GetTypeOfVariable(resolved);
    }

    const auto options = varbinder::ResolveBindingOptions::ALL_VARIABLES |
                         varbinder::ResolveBindingOptions::ALL_METHOD |
                         varbinder::ResolveBindingOptions::ALL_DECLARATION;
    if (resolved == nullptr) {
        resolved = FindVariableInFunctionScope(ident->Name(), options);
    }
    if (resolved == nullptr) {
        // If the reference is not found already in the current class, then it is not bound to the class, so we have to
        // find the reference in the global class first, then in the global scope
        resolved = FindVariableInGlobal(ident, options);
    }

    if (resolved == nullptr) {
        resolved = ExtraCheckForResolvedError(ident);
        if (resolved == nullptr) {
            return ident->SetTsType(GlobalTypeError());
        }
        ident->SetVariable(resolved);
        return GetTypeOfVariable(resolved);
    }

    ident->SetVariable(resolved);

    ValidateResolvedIdentifier(ident);

    ValidateAccessorIdentifier(ident);
    ValidatePropertyAccess(resolved, Analyzer().State().ContainingClass(), ident);
    SaveCapturedVariable(resolved, ident);

    return GetTypeOfVariable(resolved);
}

Type *Checker::GetUnaryOperatorPromotedType(Type *type, const bool doPromotion)
{
    auto globalTypesHolder = GetGlobalTypesHolder();

    if (doPromotion) {
        if (type == globalTypesHolder->GlobalByteBuiltinType() || type == globalTypesHolder->GlobalShortBuiltinType() ||
            type == globalTypesHolder->GlobalIntegerBuiltinType()) {
            return GlobalIntBuiltinType();
        }

        if (type->IsIntType() || type->IsByteType() || type->IsShortType()) {
            return GlobalIntBuiltinType();
        }
    }

    return type;
}

Type *Checker::ApplyUnaryOperatorPromotion(ir::Expression *expr, Type *type, const bool isCondExpr)
{
    Type *unboxedType = isCondExpr ? MaybeUnboxConditionalInRelation(type) : MaybeUnboxInRelation(type);

    if (type != nullptr && type->IsNumericEnumType()) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        unboxedType = MaybeUnboxType(type->AsEnumType()->Underlying());
    }

    if (unboxedType == nullptr) {
        return nullptr;
    }

    switch (TypeKind(unboxedType)) {
        case TypeFlag::BYTE:
            [[fallthrough]];
        case TypeFlag::SHORT:
            [[fallthrough]];
        case TypeFlag::CHAR:
            [[fallthrough]];
        case TypeFlag::INT:
            return GlobalIntBuiltinType();
        case TypeFlag::LONG:
            return GlobalLongBuiltinType();
        case TypeFlag::FLOAT:
            return GlobalFloatBuiltinType();
        case TypeFlag::DOUBLE:
            return GlobalDoubleBuiltinType();
        default:
            break;
    }

    return type;
}

void Checker::ResolveReturnStatement(ir::ScriptFunction *containingFunc, checker::Type *argumentType)
{
    auto *const signature = containingFunc->Signature();
    ES2PANDA_ASSERT(signature);
    signature->AddSignatureFlag(checker::SignatureFlags::INFERRED_RETURN_TYPE);

    auto *funcReturnType = signature->ReturnType();
    ES2PANDA_ASSERT(!Relation()->IsIdenticalTo(funcReturnType, argumentType));

    ES2PANDA_ASSERT(funcReturnType->IsReferenceType() || argumentType->IsReferenceType());

    // Join return types, unwrapping async results before constructing the promise.
    if (containingFunc->IsAsyncFunc()) {
        funcReturnType = CreatePromiseOf(
            checker::CreateUnionType(this, {UnwrapPromiseType(funcReturnType), UnwrapPromiseType(argumentType)}));
    } else {
        funcReturnType = checker::CreateUnionType(this, {funcReturnType, argumentType});
    }

    signature->SetReturnType(funcReturnType);
}

static Type *GetElementTypeFromNumericLiterals(Checker *checker, ArenaVector<ir::Expression *> &elements)
{
    ES2PANDA_ASSERT(!elements.empty());

    lexer::Number::TypeRank inferredTypeRank = elements[0]->AsNumberLiteral()->Number().GetTypeRank();
    for (auto *e : elements) {
        ES2PANDA_ASSERT(e->IsNumberLiteral());
        if (inferredTypeRank != e->AsNumberLiteral()->Number().GetTypeRank()) {
            inferredTypeRank = lexer::Number::TypeRank::DOUBLE;
            break;
        }
    }
    switch (inferredTypeRank) {
        case lexer::Number::TypeRank::INT32:
            return checker->GlobalIntBuiltinType();
        case lexer::Number::TypeRank::INT64:
            return checker->GlobalLongBuiltinType();
        case lexer::Number::TypeRank::FLOAT:
            return checker->GlobalFloatBuiltinType();
        case lexer::Number::TypeRank::DOUBLE:
        default:
            return checker->GlobalDoubleBuiltinType();
    }
}

checker::Type *Checker::CheckArrayElements(ir::ArrayExpression *init)
{
    std::vector<checker::Type *> elementTypes;
    for (auto *elementNode : init->AsArrayExpression()->Elements()) {
        Type *elementType = Analyzer().CheckNode(elementNode);
        if (elementType->IsTypeError()) {
            return elementType;
        }

        if (elementNode->IsSpreadElement() && elementType->IsTupleType()) {
            for (auto *typeFromTuple : elementType->AsTupleType()->GetTupleTypesList()) {
                elementTypes.emplace_back(typeFromTuple);
            }
            continue;
        }

        if (elementNode->IsSpreadElement()) {
            elementType = GetElementTypeOfSpreadType(elementType);
        }

        elementTypes.emplace_back(elementType);
    }

    if (elementTypes.empty()) {
        if (init->PreferredType() != nullptr) {
            return init->PreferredType();
        }
        LogError(diagnostic::UNRESOLVABLE_ARRAY, {}, init->Start());
        return GetGlobalTypesHolder()->GlobalTypeError();
    }
    for (auto *&elementType : elementTypes) {
        elementType = GetNonConstantType(elementType);
    }

    auto const allNumericLiterals =
        std::all_of(init->AsArrayExpression()->Elements().begin(), init->AsArrayExpression()->Elements().end(),
                    [](ir::Expression *elementNode) { return elementNode->IsNumberLiteral(); });
    auto const elementType = allNumericLiterals
                                 ? GetElementTypeFromNumericLiterals(this, init->AsArrayExpression()->Elements())
                                 : checker::CreateUnionType(this, std::move(elementTypes));

    return CreateResizableArrayType(elementType);
}

static void SetTypeforLambdaParamWithoutTypeAnnotation(ir::ParameterExpression *param, Type *type)
{
    auto *const lambdaParam = param->Ident();
    if (lambdaParam->TypeAnnotation() != nullptr) {
        return;
    }
    if (lambdaParam->Variable() != nullptr) {
        lambdaParam->Variable()->SetTsType(type);
    }
    lambdaParam->SetTsType(type);
}

void Checker::InferLambdaInAssignmentExpression(ir::AssignmentExpression *const expr)
{
    auto *left = expr->Left();
    auto *right = expr->Right();

    if (!right->IsArrowFunctionExpression()) {
        return;
    }

    if (left->TsType() == nullptr || !left->TsType()->IsFunctionType() ||
        left->TsType()->AsFunctionType()->CallSignaturesOfMethodOrArrow().empty()) {
        return;
    }

    ArenaVector<ir::Expression *> lambdaParams = right->AsArrowFunctionExpression()->Function()->Params();
    Signature *sig = left->TsType()->AsFunctionType()->CallSignaturesOfMethodOrArrow()[0];

    size_t paramCount = sig->Params().size();
    if (sig->RestVar() != nullptr) {
        paramCount++;
    }

    if (paramCount != lambdaParams.size()) {
        return;
    }

    if (std::any_of(lambdaParams.begin(), lambdaParams.end(),
                    [](auto &param) { return !param->IsParameterExpression(); })) {
        return;
    }

    if (sig->RestVar() != nullptr) {
        if (!lambdaParams.back()->AsParameterExpression()->IsRestParameter()) {
            return;
        }
        SetTypeforLambdaParamWithoutTypeAnnotation(lambdaParams.back()->AsParameterExpression(),
                                                   sig->RestVar()->TsType());
        paramCount--;
    }
    for (size_t i = 0; i < paramCount; i++) {
        auto *inferredType = sig->Params()[i]->TsType();
        SetTypeforLambdaParamWithoutTypeAnnotation(lambdaParams[i]->AsParameterExpression(), inferredType);
    }
}

void Checker::InferAliasLambdaType(ir::TypeNode *localTypeAnnotation, ir::ArrowFunctionExpression *init)
{
    ES2PANDA_ASSERT(localTypeAnnotation != nullptr);

    if (localTypeAnnotation->IsTypeReference()) {
        bool isAnnotationTypeAlias = true;
        while (localTypeAnnotation->IsTypeReference() && isAnnotationTypeAlias) {
            auto *nodeVar = localTypeAnnotation->AsTypeReference()->Part()->GetIdent()->Variable();
            if (nodeVar == nullptr) {
                break;
            }

            auto *node = nodeVar->Declaration()->Node();

            isAnnotationTypeAlias = node->IsTSTypeAliasDeclaration();
            if (isAnnotationTypeAlias) {
                localTypeAnnotation = node->AsTSTypeAliasDeclaration()->TypeAnnotation();
            }
        }
    }

    if (localTypeAnnotation->IsFunctionType()) {
        auto *const arrowFuncExpr = init;
        ir::ScriptFunction *const lambda = arrowFuncExpr->Function();
        if (lambda->Params().size() == localTypeAnnotation->AsFunctionType()->Params().size() &&
            NeedTypeInference(lambda)) {
            InferTypesForLambda(lambda, localTypeAnnotation->AsFunctionType());
        }
    } else if (localTypeAnnotation->IsUnionType()) {
        // Lambda Type infer under union context will be performed in the ArrowExpression check.
        init->SetPreferredType(checker::TypeResolver(this).Resolve(localTypeAnnotation));
    }
}

checker::Type *Checker::FixOptionalVariableType(varbinder::Variable *const bindingVar, ir::ModifierFlags flags)
{
    ES2PANDA_ASSERT(bindingVar != nullptr);
    if ((flags & ir::ModifierFlags::OPTIONAL) != 0) {
        ES2PANDA_ASSERT(bindingVar != nullptr);
        auto *variableType = bindingVar->TsType() != nullptr ? bindingVar->TsType() : GlobalTypeError();
        bindingVar->SetTsType(!variableType->IsTypeError()
                                  ? checker::CreateUnionType(this, {GlobalUndefinedType(), variableType})
                                  : variableType);
    }
    return bindingVar->TsType();
}

checker::Type *PreferredObjectTypeFromAnnotation(checker::Type *annotationType)
{
    if (!annotationType->IsUnionType()) {
        return annotationType;
    }

    checker::Type *resolvedType = nullptr;
    int objectTypeCount = 0;
    for (auto constituentType : annotationType->AsUnionType()->ConstituentTypes()) {
        if (constituentType->IsObjectType()) {
            objectTypeCount++;
            if (resolvedType == nullptr) {
                resolvedType = constituentType;
            }
        }
    }

    // If there's exactly one object type, return it
    if (objectTypeCount == 1) {
        return resolvedType;
    }

    // If there are multiple object types, return the union type itself
    // so that our union resolution logic can handle it
    if (objectTypeCount > 1) {
        return annotationType;
    }

    // If there are no object types, return nullptr
    return nullptr;
}

// CC-OFFNXT(huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++]) solid logic
bool Checker::SetPreferredTypeForExpression(ir::Expression *expr, ir::TypeNode *typeAnnotation, ir::Expression *init,
                                            checker::Type *annotationType)
{
    if (init->IsMemberExpression() && init->AsMemberExpression()->Object()->IsObjectExpression()) {
        LogError(diagnostic::MEMBER_OF_OBJECT_LIT, {}, expr->Start());
    }

    if (annotationType != nullptr && annotationType->HasTypeFlag(TypeFlag::TYPE_ERROR)) {
        return false;
    }

    if ((init->IsMemberExpression()) && (annotationType != nullptr)) {
        SetArrayPreferredTypeForNestedMemberExpressions(init->AsMemberExpression(), annotationType);
    }

    if (init->IsArrayExpression() && (annotationType != nullptr)) {
        if (annotationType->IsTupleType() &&
            !IsArrayExprSizeValidForTuple(init->AsArrayExpression(), annotationType->AsTupleType())) {
            return false;
        }

        init->AsArrayExpression()->SetPreferredType(annotationType);
    }

    if (init->IsObjectExpression() && annotationType != nullptr) {
        init->SetPreferredType(PreferredObjectTypeFromAnnotation(annotationType));
    }

    if (init->IsNewArrayInstanceExpression() && annotationType != nullptr) {
        init->SetPreferredType(annotationType);
    }
    if (init->IsNewMultiDimArrayInstanceExpression() && annotationType != nullptr) {
        init->SetPreferredType(annotationType);
    }
    if (init->IsNumberLiteral() && annotationType != nullptr) {
        auto *numberLiteral = init->AsNumberLiteral();
        // 15.7.1 allows assignment-like contextual typing for integer constants, but an
        // unsuffixed floating-point literal keeps its default 'double' type here and a
        // suffixed one must keep its declared floating type. Overload resolution handles
        // floating-point literal preference separately via invocation context.
        if (!numberLiteral->Number().IsReal()) {
            init->SetPreferredType(annotationType);
        }
    }
    if (init->IsBinaryExpression() && annotationType != nullptr) {
        auto *binExpr = init->AsBinaryExpression();
        if (binExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING &&
            !binExpr->Right()->IsLiteral()) {
            binExpr->Right()->SetPreferredType(annotationType);
        }
    }
    if (init->IsConditionalExpression() && annotationType != nullptr) {
        auto *conditionalExpr = init->AsConditionalExpression();
        conditionalExpr->Consequent()->SetPreferredType(annotationType);
        conditionalExpr->Alternate()->SetPreferredType(annotationType);
    }

    if (typeAnnotation != nullptr && init->IsArrowFunctionExpression()) {
        InferAliasLambdaType(typeAnnotation, init->AsArrowFunctionExpression());
    }

    return true;
}

bool Checker::CheckInit(ir::Identifier *ident, ir::TypeNode *typeAnnotation, ir::Expression *init,
                        checker::Type *annotationType, varbinder::Variable *const bindingVar)
{
    if (init->IsTypeReference()) {
        LogError(diagnostic::INVALID_TYPE_AS_VALUE, {init->AsTypeReference()->BaseName()->Name()}, init->Start());
    }
    if (typeAnnotation == nullptr) {
        if (init->IsArrayExpression()) {
            annotationType = CheckArrayElements(init->AsArrayExpression());
        } else if (init->IsNewArrayInstanceExpression()) {
            annotationType = checker::TypeResolver(this).Resolve(init->AsNewArrayInstanceExpression()->TypeReference());
            annotationType = CreateResizableArrayType(annotationType);
        } else if (init->IsNewMultiDimArrayInstanceExpression()) {
            auto multiArray = init->AsNewMultiDimArrayInstanceExpression();
            annotationType = checker::TypeResolver(this).Resolve(multiArray->TypeReference());
            annotationType = CreateMultiDimResizableArrayType(annotationType, multiArray->Dimensions().size());
        } else if (init->IsObjectExpression()) {
            LogError(diagnostic::CANNOT_INFER_OBJ_LIT, {ident->Name()}, ident->Start());
            return false;
        } else if (init->IsArrowFunctionExpression()) {
            // NOTE: when there is lambda expression which is not fully annotated, there should be no CTE
            // Please refer the issue: 30772
            auto *lambda = init->AsArrowFunctionExpression()->Function();
            const bool allParamsAnnotated =
                std::all_of(lambda->Params().begin(), lambda->Params().end(), [](ir::Expression *p) {
                    return p->IsParameterExpression() && p->AsParameterExpression()->TypeAnnotation() != nullptr;
                });
            const bool hasAnnotatedReturn = (lambda->ReturnTypeAnnotation() != nullptr);
            if (allParamsAnnotated && hasAnnotatedReturn) {
                auto *sigInfo = checker::ComposeSignatureInfo(this, lambda->TypeParams(), lambda->Params());
                ES2PANDA_ASSERT(sigInfo != nullptr);

                checker::Type *returnType =
                    checker::ComposeReturnType(this, lambda->ReturnTypeAnnotation(), lambda->HasAnyModifier(ir::ModifierFlags::ASYNC));
                checker::Signature *sig = checker::ComposeSignature(this, lambda, sigInfo, returnType, bindingVar);
                ES2PANDA_ASSERT(sig != nullptr);

                annotationType = CreateArrowType(sig);
            }
        }
        if (bindingVar != nullptr) {
            bindingVar->SetTsType(annotationType);
        }
    }
    return SetPreferredTypeForExpression(ident, typeAnnotation, init, annotationType);
}

void Checker::CheckEnumType(ir::Expression *init, checker::Type *initType, const util::StringView &varName)
{
    if (initType->IsObjectType() && initType->AsObjectType()->HasObjectFlag(ObjectFlags::ENUM) &&
        !init->IsMemberExpression()) {
        LogError(diagnostic::TYPE_MISMATCH_ENUM, {initType->AsObjectType()->Name(), varName}, init->Start());
    }
}

static bool IsOmitConstInit(ir::ModifierFlags const flags)
{
    return ((flags & ir::ModifierFlags::CONST) != 0) ||
           (((flags & ir::ModifierFlags::READONLY) != 0) && ((flags & ir::ModifierFlags::STATIC) != 0));
}

static bool NeedWidening(ir::Expression *e)
{
    // NOTE: need to be done by smart casts. Return true if we need to infer wider type.
    if (e->IsUnaryExpression()) {
        return NeedWidening(e->AsUnaryExpression()->Argument());
    }
    const bool isConstInit = e->IsIdentifier() && e->Variable()->Declaration()->IsConstDecl();

    return e->IsConditionalExpression() || e->IsLiteral() || isConstInit || e->IsTemplateLiteral();
}

static void CheckRecordSpreadElement(ir::SpreadElement *spreadElement, ArenaVector<checker::Type *> &typeArguments,
                                     Checker *checker, const lexer::SourcePosition &start)
{
    auto spreadArg = spreadElement->Argument();
    auto spreadType = checker->Analyzer().CheckNode(spreadArg);
    // Verify spread source is also a Record type
    if (!spreadType->IsObjectType()) {
        checker->LogError(diagnostic::INVALID_RECORD_PROPERTY, start);
        return;
    }
    // Check if spread type is Record or Map using proper type identity checking
    auto *spreadObjType = spreadType->AsObjectType();
    auto *spreadOriginalBaseType = spreadObjType->GetOriginalBaseType();
    auto *globalTypes = checker->GetGlobalTypesHolder();
    if (!checker->IsTypeIdenticalTo(spreadOriginalBaseType, globalTypes->GlobalMapBuiltinType()) &&
        !checker->IsTypeIdenticalTo(spreadOriginalBaseType, globalTypes->GlobalRecordBuiltinType())) {
        checker->LogError(diagnostic::INVALID_RECORD_PROPERTY, start);
        return;
    }
    // Verify type parameters match
    auto spreadTypeArgs = spreadType->AsObjectType()->TypeArguments();
    constexpr size_t expectedTypeArgumentsSize = 2;
    if (spreadTypeArgs.size() != expectedTypeArgumentsSize) {
        checker->LogError(diagnostic::INVALID_RECORD_PROPERTY, start);
        return;
    }
    // Checking if the key type is a subtype of the type argument
    if (!checker->Relation()->IsSupertypeOf(typeArguments[0], spreadTypeArgs[0])) {
        checker->LogError(diagnostic::TYPE_MISMATCH_AT_IDX, {spreadTypeArgs[0], typeArguments[0], size_t(1)}, start);
    }
    checker::AssignmentContext(checker->Relation(), spreadArg, spreadTypeArgs[1], typeArguments[1], start,
                               util::DiagnosticWithParams {diagnostic::TYPE_MISMATCH_AT_IDX,
                                                           {spreadTypeArgs[1], typeArguments[1], size_t(2)}});
}

static void CheckRecordProperty(ir::Property *p, ArenaVector<checker::Type *> &typeArguments, Checker *checker)
{
    p->Key()->SetPreferredType(typeArguments[0]);
    p->Value()->SetPreferredType(typeArguments[1]);

    checker::Type *keyType = checker->Analyzer().CheckNode(p->Key());
    checker::Type *valueType = checker->Analyzer().CheckNode(p->Value());

    // Checking if the key type is a subtype of the type argument
    if (!checker->Relation()->IsSupertypeOf(typeArguments[0], keyType)) {
        checker->LogError(diagnostic::TYPE_MISMATCH_AT_IDX, {keyType, typeArguments[0], size_t(1)}, p->Key()->Start());
    }
    checker::AssignmentContext(
        checker->Relation(), p->Value(), valueType, typeArguments[1], p->Value()->Start(),
        util::DiagnosticWithParams {diagnostic::TYPE_MISMATCH_AT_IDX, {valueType, typeArguments[1], size_t(2)}});
}

void Checker::CheckRecordType(ir::Expression *init, checker::Type *recordType)
{
    if (!recordType->IsObjectType() || !init->IsObjectExpression()) {
        return;
    }
    // Check if this is actually a Record or Map type using proper type identity checking
    auto *objType = recordType->AsObjectType();
    auto *originalBaseType = objType->GetOriginalBaseType();
    auto *globalTypes = GetGlobalTypesHolder();

    if (!IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalMapBuiltinType()) &&
        !IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalRecordBuiltinType())) {
        return;
    }

    auto objectExpr = init->AsObjectExpression();
    auto typeArguments = recordType->AsObjectType()->TypeArguments();
    auto properties = objectExpr->Properties();
    for (const auto &property : properties) {
        if (property->IsSpreadElement()) {
            CheckRecordSpreadElement(property->AsSpreadElement(), typeArguments, this, property->Start());
            continue;
        }
        if (!property->IsProperty()) {
            LogError(diagnostic::INVALID_RECORD_PROPERTY, property->Start());
            continue;
        }

        CheckRecordProperty(property->AsProperty(), typeArguments, this);
    }
}

// CC-OFFNXT(huge_method,huge_cca_cyclomatic_complexity,huge_cyclomatic_complexity,G.FUN.01-CPP) solid logic
checker::Type *Checker::CheckVariableDeclaration(ir::Identifier *ident, ir::TypeNode *typeAnnotation,
                                                 ir::Expression *init, ir::ModifierFlags const flags)
{
    ES2PANDA_ASSERT(ident != nullptr);
    varbinder::Variable *const bindingVar = ident->Variable();
    checker::Type *annotationType = nullptr;

    // We have to process possible parser errors when variable was not created and bind:
    if (bindingVar != nullptr) {
        if (typeAnnotation != nullptr) {
            annotationType = checker::TypeResolver(this).Resolve(typeAnnotation);
            bindingVar->SetTsType(annotationType);
        }

        if (init == nullptr) {
            return FixOptionalVariableType(bindingVar, flags);
        }
        if (!ident->Parent()->IsClassProperty()) {
            CheckAmbientInitializer(this, ident, init, flags);
        }
    } else {
        ES2PANDA_ASSERT(IsAnyError());
    }

    checker::Type *initType = nullptr;
    if (init != nullptr) {
        if (!CheckInit(ident, typeAnnotation, init, annotationType, bindingVar)) {
            init->SetTsType(GlobalTypeError());
        } else {
            initType = Analyzer().CheckNode(init);
        }
    } else {
        ES2PANDA_ASSERT(IsAnyError());
    }

    if (bindingVar == nullptr) {
        return annotationType != nullptr ? annotationType : GlobalTypeError();
    }

    // initType should not be nullptr. If an error occurs during check, set it to GlobalTypeError().
    if (initType == nullptr || initType->IsTypeError()) {
        return bindingVar->SetTsType(annotationType != nullptr ? annotationType : GlobalTypeError());
    }

    if (typeAnnotation == nullptr && initType->IsFunctionType()) {
        annotationType = initType->AsFunctionType();
        bindingVar->SetTsType(annotationType);
    }

    if (annotationType != nullptr) {
        if (typeAnnotation != nullptr) {
            CheckRecordType(init, annotationType);
            const AssignmentContext context(Relation(), init, initType, annotationType, init->Start(),
                                            {{diagnostic::INVALID_ASSIGNMNENT, {initType, annotationType}}});
            if (!context.IsAssignable()) {
                return GlobalTypeError();
            }
        }
    } else {
        CheckEnumType(init, initType, ident->Name());

        // NOTE: need to be done by smart casts
        auto needWidening = !IsOmitConstInit(flags) && typeAnnotation == nullptr && NeedWidening(init);
        bindingVar->SetTsType(needWidening ? GetNonConstantType(initType) : initType);
    }

    return FixOptionalVariableType(bindingVar, flags);
}

static checker::Type *ResolveGetter(checker::Checker *checker, ir::MemberExpression *const expr, FunctionType *funcType)
{
    auto signature = checker->FindRelativeExtensionGetter(expr, funcType);
    if (signature != nullptr) {
        return signature->ReturnType();
    }

    PropertySearchFlags flags = PropertySearchFlags::SEARCH_INSTANCE_METHOD | PropertySearchFlags::SEARCH_IN_BASE |
                                PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::IS_GETTER;
    auto objType = expr->ObjType();
    auto searchName = objType->GetReExportAliasValue(expr->Property()->AsIdentifier()->Name());
    auto *prop = objType->GetProperty(checker, searchName, flags);
    if (prop == nullptr || prop->TsType() == nullptr ||
        !prop->TsType()->HasTypeFlag(checker::TypeFlag::GETTER_SETTER)) {
        return nullptr;
    }
    auto *propType = prop->TsType()->AsFunctionType();
    auto originalGetter = propType->FindGetter();
    if (originalGetter == nullptr) {
        return nullptr;
    }

    checker->ValidateSignatureAccessibility(objType, originalGetter, expr->Start());
    return originalGetter->ReturnType();
}

Signature *Checker::FindRelativeExtensionGetter(ir::MemberExpression *const expr, FunctionType *funcType)
{
    ES2PANDA_ASSERT(expr->ObjType() != nullptr);
    ES2PANDA_ASSERT(funcType != nullptr && funcType->IsExtensionAccessorType());
    ES2PANDA_ASSERT(expr->Property()->AsIdentifier()->Name() == funcType->Name());
    // Resolve against the current accessor signatures; a name and receiver do not identify their candidate set.
    ArenaVector<ir::Expression *> arguments(Allocator()->Adapter());
    arguments.insert(arguments.begin(), expr->Object());
    auto accessorSigs = funcType->CollectExtensionAccessorSigs(Allocator());

    InferMatchContext sctx {this, util::DiagnosticType::SEMANTIC, expr->Range(), false};
    Signature *signature =

        MatchOrderSignatures(accessorSigs, arguments, expr, TypeRelationFlag::NONE);
    if (!sctx.ValidMatchStatus() || signature == nullptr) {
        return nullptr;
    }

    return signature;
}

Signature *Checker::FindRelativeExtensionSetter(ir::MemberExpression *expr, FunctionType *funcType)
{
    ES2PANDA_ASSERT(expr->ObjType() != nullptr);
    ES2PANDA_ASSERT(funcType != nullptr && funcType->IsExtensionAccessorType());
    ES2PANDA_ASSERT(expr->Property()->AsIdentifier()->Name() == funcType->Name());
    ES2PANDA_ASSERT(expr->Parent()->IsAssignmentExpression() || expr->Parent()->IsUpdateExpression());
    // Setter selection also depends on the right-hand expression or getter result.
    Signature *signature = nullptr;
    ArenaVector<ir::Expression *> arguments(Allocator()->Adapter());
    arguments.insert(arguments.begin(), expr->Object());
    auto accessorSigs = funcType->CollectExtensionAccessorSigs(Allocator());

    InferMatchContext sctx {this, util::DiagnosticType::SEMANTIC, expr->Range(), false};

    if (expr->Parent()->IsAssignmentExpression()) {
        arguments.emplace_back(expr->Parent()->AsAssignmentExpression()->Right());
        signature =

            MatchOrderSignatures(accessorSigs, arguments, expr, TypeRelationFlag::NONE);
    } else {
        // When handle ++a.m, a.m++, is mean to check whether a.m(xx, 1) existed.

        Type *getterReturnType = ResolveGetter(this, expr, funcType);
        expr->SetTsType(getterReturnType);
        arguments.emplace_back(expr);
        signature =

            MatchOrderSignatures(accessorSigs, arguments, expr, TypeRelationFlag::NONE);
    }

    if (!sctx.ValidMatchStatus() || signature == nullptr) {
        return nullptr;
    }

    return signature;
}

// Note: extension accessor looks same as member expression in checker phase, but its return type is FunctionType,
// we need to get type of extension accessor in checker. For getter, its type is the return type of the function.
// and for setter, it was a member expression set as left child of an assignment expression, we temporarily set its
// type the same as the right child type. Further work will be done in lowering.
checker::Type *Checker::GetExtensionAccessorReturnType(ir::MemberExpression *expr)
{
    ES2PANDA_ASSERT(IsExtensionFunctionType(expr->TsType()));

    auto eAccType = expr->TsType()->AsFunctionType();
    auto assignExpr = expr->Parent();
    bool isExtensionSetterLike =
        assignExpr->IsAssignmentExpression() && (assignExpr->AsAssignmentExpression()->Left() == expr);
    if (isExtensionSetterLike) {
        if (!assignExpr->Parent()->IsExpressionStatement()) {
            LogError(diagnostic::EXTENSION_GETTER_INVALID_CTX, {}, assignExpr->Start());
            return GlobalTypeError();
        }

        auto signature = FindRelativeExtensionSetter(expr, eAccType);
        if (signature != nullptr && !expr->Parent()->IsUpdateExpression()) {
            // for a.m += otherExpr, we need to validateSignature again.
            ArenaVector<ir::Expression *> arguments(Allocator()->Adapter());
            ArenaVector<Signature *> candidateSig(Allocator()->Adapter());
            candidateSig.emplace_back(signature);
            arguments.emplace_back(expr->Object());
            arguments.emplace_back(expr->Parent()->AsAssignmentExpression()->Right());

            signature = MatchOrderSignatures(candidateSig, arguments, expr, TypeRelationFlag::NONE);
        }

        if (signature == nullptr) {
            LogError(diagnostic::MISSING_EXTENSION_ACCESSOR, {}, expr->Start());
            return GlobalTypeError();
        }
    }
    expr->SetExtensionAccessorType(eAccType);

    return ResolveGetter(this, expr, eAccType);
}

//==============================================================================//
// Smart cast support
//==============================================================================//

static checker::Type *MaybeReadonlyType(Checker *checker, checker::Type *sourceType, checker::Type *targetType)
{
    //  For left-hand variable of builtin type leave it as is.
    if (targetType->IsBuiltinNumeric()) {
        return targetType;
    }

    // Preserve 'Readonly' type flag in smart type if it exists in declared type
    if (targetType->HasTypeFlag(TypeFlag::READONLY) && !sourceType->HasTypeFlag(TypeFlag::READONLY)) {
        sourceType = sourceType->Clone(checker);
        sourceType->AddTypeFlag(TypeFlag::READONLY);
    }

    if (targetType->IsReadonlyArrayType() && !sourceType->IsReadonlyArrayType()) {
        return targetType;
    }
    return sourceType;
}

checker::Type *Checker::ResolveSmartType(checker::Type *sourceType, checker::Type *targetType,
                                         std::optional<double> value)
{
    //  For left-hand variable of primitive type leave it as is.
    ES2PANDA_ASSERT(!targetType->IsPrimitiveType() && !sourceType->IsPrimitiveType());

    //  For left-hand invalid variable set smart type to right-hand type.
    if (targetType->IsTypeError() || targetType->IsWildcardType()) {
        return sourceType;
    }

    //  For type parameter, null or undefined source type return it as is.
    if (sourceType->IsTypeParameter() || sourceType->DefinitelyNullish()) {
        return sourceType;
    }

    //  In case of Union left-hand type we try to select the proper type from the Union
    if (targetType->IsUnionType()) {
        auto *constituentType = targetType->AsUnionType()->GetAssignableType(this, sourceType, value);
        if (constituentType != nullptr) {
            return MaybeReadonlyType(this, sourceType, constituentType);
        }
    }

    // General case - return more specific subtype
    if (Relation()->IsSupertypeOf(targetType, sourceType)) {
        return MaybeReadonlyType(this, sourceType, targetType);
    }

    return targetType;
}

// Auxiliary method to reduce the size of common 'CheckTestSmartCastConditions' function.
std::pair<Type *, Type *> Checker::CheckTestNullishCondition(Type *testedType, Type *actualType, bool const strict)
{
    if (!strict) {
        return RemoveNullishTypes(actualType);
    }

    if (testedType->IsNullType()) {
        return {GlobalNullType(), RemoveNullType(actualType)};
    }

    if (testedType->IsUndefinedType()) {
        return {GlobalUndefinedType(), RemoveUndefinedType(actualType)};
    }

    return {GlobalUnionUndefinedNull(), GetNonNullishType(actualType)};
}

// Auxiliary method to reduce the size of common 'CheckTestSmartCastConditions' function.
std::pair<Type *, Type *> Checker::CheckTestObjectCondition(ArrayType *testedType, Type *actualType)
{
    if (actualType->IsUnionType()) {
        return actualType->AsUnionType()->GetComplimentaryType(this, testedType);
    }

    // Both testing and actual (smart) types are arrays. Set types according to their relation.
    // NOTE: probably the rules of type extraction should be modified later on!
    if (actualType->IsArrayType()) {
        auto *const arrayType = actualType->AsArrayType();

        if (Relation()->IsIdenticalTo(arrayType, testedType)) {
            return {testedType, GetGlobalTypesHolder()->GlobalNeverType()};
        }

        if (Relation()->IsSupertypeOf(arrayType, testedType)) {
            return {testedType, actualType};
        }

        if (Relation()->IsSupertypeOf(testedType, arrayType)) {
            return {testedType, actualType};
        }
    } else if (actualType->IsObjectType() && actualType->AsObjectType()->IsGlobalObjectType()) {
        return {testedType, actualType};
    }

    return {GetGlobalTypesHolder()->GlobalNeverType(), actualType};
}

// Auxiliary method to reduce the size of common 'CheckTestSmartCastConditions' function.
std::pair<Type *, Type *> Checker::CheckTestObjectCondition(ObjectType *testedType, Type *actualType)
{
    if (actualType->IsUnionType()) {
        return actualType->AsUnionType()->GetComplimentaryType(this, testedType);
    }

    if (actualType->IsFunctionType()) {
        return {actualType, actualType};
    }

    // Both testing and actual (smart) types are objects. Set types according to their relation.
    // NOTE: probably the rules of type extraction should be modified later on!
    if (actualType->IsObjectType()) {
        auto *const objectType = actualType->AsObjectType();

        auto *relation = Relation();
        SavedTypeRelationFlagsContext const savedFlags(relation, TypeRelationFlag::IGNORE_TYPE_PARAMETERS);

        if (relation->IsIdenticalTo(objectType, testedType)) {
            return {actualType, GetGlobalTypesHolder()->GlobalNeverType()};
        }

        if (relation->IsSupertypeOf(objectType, testedType)) {
            return {testedType, actualType};
        }

        if (relation->IsSupertypeOf(testedType, objectType)) {
            return {testedType, GetGlobalTypesHolder()->GlobalNeverType()};
        }

        return {GetGlobalTypesHolder()->GlobalNeverType(), actualType};
    }

    return {testedType, actualType};
}

// Simple and conservative implementation unless smartcasts are not rewritten completely
static std::pair<Type *, Type *> ComputeConditionalSubtypes(TypeRelation *relation, Type *condition, Type *actual)
{
    if (relation->IsSupertypeOf(condition, actual)) {
        if (relation->IsIdenticalTo(condition, actual)) {
            return {condition, relation->GetChecker()->GetGlobalTypesHolder()->GlobalNeverType()};
        }
        return {actual, actual};
    }
    return {condition, actual};
}

checker::Type *CheckerContext::GetUnionOfTypes(checker::Type *const type1, checker::Type *const type2) const noexcept
{
    if (type1 == nullptr || type2 == nullptr) {
        return type1 == nullptr ? type2 : type1;
    }

    const auto never = parent_->GlobalNeverType();
    if (type1 == never || type2 == never) {
        return type1 == never ? type2 : type1;
    }

    return checker::CreateUnionType(parent_, {type1, type2});
}

static std::optional<checker::Type *> GetIntersectionOfTypeAndTypeSetIfExist(Checker *checker, checker::Type *type,
                                                                             const std::vector<Type *> &typeSet)
{
    for (auto *const typeOfTypeSet : typeSet) {
        if (checker->Relation()->IsSupertypeOf(type, typeOfTypeSet)) {
            return std::make_optional(typeOfTypeSet);
        }

        if (checker->Relation()->IsSupertypeOf(typeOfTypeSet, type)) {
            return std::make_optional(type);
        }
    }

    return std::nullopt;
}

// The method name 'intersection' may be misleading. The function does not create a theoretically correct
// intersection type from 2 arbitrary types, instead does an intersection operation on the type set of 2 (possibly)
// union types. Currently this is good enough, and the correct implementation with type algebra will be in the complete
// smart type rework with CFG.
checker::Type *CheckerContext::GetIntersectionOfTypes(checker::Type *const type1,
                                                      checker::Type *const type2) const noexcept
{
    if (type1 == nullptr || type2 == nullptr) {
        return type1 == nullptr ? type2 : type1;
    }

    auto *const checker = parent_;

    if (checker->Relation()->IsIdenticalTo(type1, type2)) {
        return type1;
    }

    std::vector<Type *> typeSet1;
    std::vector<Type *> typeSet2;
    std::vector<Type *> intersection;

    if (type1->IsUnionType()) {
        typeSet1 = ArenaVectorToStdVector(type1->AsUnionType()->ConstituentTypes());
    } else {
        typeSet1.push_back(type1);
    }

    if (type2->IsUnionType()) {
        typeSet2 = ArenaVectorToStdVector(type2->AsUnionType()->ConstituentTypes());
    } else {
        typeSet2.push_back(type2);
    }

    for (auto *const typeOfTypeSet1 : typeSet1) {
        auto possibleIntersectionType = GetIntersectionOfTypeAndTypeSetIfExist(checker, typeOfTypeSet1, typeSet2);
        if (possibleIntersectionType.has_value()) {
            intersection.emplace_back(*possibleIntersectionType);
        }
    }

    return checker::CreateUnionType(checker, std::move(intersection));
}

static constexpr std::size_t const VARIABLE_POSITION = 0UL;
static constexpr std::size_t const CONSEQUENT_TYPE_POSITION = 1UL;
static constexpr std::size_t const ALTERNATE_TYPE_POSITION = 2UL;

void CheckerContext::MergeSmartTypesForLogicalAnd(SmartCastTuple &newSmartCastTypes)
{
    auto const &variable = std::get<VARIABLE_POSITION>(newSmartCastTypes);

    if (testSmartCasts_.find(variable) == testSmartCasts_.end()) {
        testSmartCasts_.emplace(
            variable, std::make_pair(std::get<CONSEQUENT_TYPE_POSITION>(newSmartCastTypes), variable->TsType()));
        return;
    }

    auto *newConsequentType = std::get<CONSEQUENT_TYPE_POSITION>(newSmartCastTypes);
    auto *newAlternateType = std::get<ALTERNATE_TYPE_POSITION>(newSmartCastTypes);
    auto [currentConsequentType, currentAlternateType] = testSmartCasts_.at(variable);
    auto *const mergedConsequentType = GetIntersectionOfTypes(currentConsequentType, newConsequentType);
    auto *const mergedAlternateType = GetUnionOfTypes(currentAlternateType, newAlternateType);
    testSmartCasts_[variable] = {mergedConsequentType, mergedAlternateType};
}

void CheckerContext::InvalidateNecessarySmartCastsInLogicalAnd(std::optional<SmartCastTuple> &newSmartCastTypes)
{
    // If there is no new smart casts in the checked expression, then invalidate all smart casts for the alternate
    // branch.
    // Eg. if(x == null && false) -> we didn't get a new smart cast from 'false', so in the alternate branch 'x'
    // can also be 'null'

    if (!newSmartCastTypes.has_value()) {
        for (auto &smartCast : testSmartCasts_) {
            smartCast.second.second = nullptr;
        }

        return;
    }

    // If there is already exist a smart cast for a variable, that isn't checked in the current expression for the
    // logical and, it means that in the alternate branch it's smart type will not be valid.
    //
    // Example 1:
    // cond: x != null && y != null
    // Here the new smart cast will only contain smart type for 'y', but it's unrelated to the type of 'x', so both
    // smart type needs to by invalidated in the alternate branch.
    //
    // Example 2:
    // let x: null|undefined|A  <- A is an arbitrary type
    // cond: x != null && x != undefined
    // Here the new smart type will contain further check for 'x', so it's still checking the same variable. In this
    // case the alternate type will contain the already computed union type 'null|undefined' , and not needed to be
    // restored to 'null|undefined|A'.

    auto const &variable = std::get<VARIABLE_POSITION>(*newSmartCastTypes);
    bool anyOtherSmartCastCleared = false;

    for (auto existingSmartCast : testSmartCasts_) {
        if (existingSmartCast.first != variable) {
            // If there is a smart cast that doesn't include the current variable, then we need to invalidate the
            // consequent types, because from now on these are unrelated restrictions
            testSmartCasts_[existingSmartCast.first].second = nullptr;
            anyOtherSmartCastCleared = true;
        }
    }

    if (anyOtherSmartCastCleared) {
        testSmartCasts_[variable].second = nullptr;
    }
}

void CheckerContext::CheckTestSmartCastCondition(lexer::TokenType operatorType)
{
    if (operatorType != lexer::TokenType::EOS && operatorType != lexer::TokenType::PUNCTUATOR_LOGICAL_AND &&
        operatorType != lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
        return;
    }

    auto types = ResolveSmartCastTypes();

    if (operatorType_ == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
        if (types.has_value()) {
            MergeSmartTypesForLogicalAnd(*types);
        }
        InvalidateNecessarySmartCastsInLogicalAnd(types);
    } else if (operatorType_ == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
        if (!types.has_value() || CheckTestOrSmartCastCondition(*types)) {
            //  Clear consequent types, because now they become indefinite
            for (auto &smartCast : testSmartCasts_) {
                smartCast.second.first = nullptr;
            }
        }
    } else if (types.has_value()) {
        testSmartCasts_.emplace(
            std::get<VARIABLE_POSITION>(*types),
            std::make_pair(std::get<CONSEQUENT_TYPE_POSITION>(*types), std::get<ALTERNATE_TYPE_POSITION>(*types)));
    }

    testCondition_ = {};
    operatorType_ = operatorType;
}

std::optional<SmartCastTuple> CheckerContext::ResolveSmartCastTypes()
{
    if (testCondition_.variable == nullptr) {
        return std::nullopt;
    }

    // Exclude processing of global variables and those captured in lambdas and modified there
    auto const *const variableScope = testCondition_.variable->GetScope();
    auto const topLevelVariable =
        variableScope != nullptr ? variableScope->IsGlobalScope() ||
                                       (variableScope->Parent() != nullptr && variableScope->Parent()->IsGlobalScope())
                                 : false;
    if (topLevelVariable) {
        return std::nullopt;
    }

    ES2PANDA_ASSERT(testCondition_.testedType != nullptr);
    if (!testCondition_.testedType->IsReferenceType()) {
        return std::nullopt;
    }

    auto *smartType = GetSmartCast(testCondition_.variable);
    if (smartType == nullptr) {
        smartType = testCondition_.variable->TsType();
        if (smartType == nullptr) {
            return std::nullopt;
        }
    }

    auto *const checker = parent_;
    Type *consequentType = nullptr;
    Type *alternateType = nullptr;

    if (testCondition_.testedType->DefinitelyNullish()) {
        // In case of testing for 'null' and/or 'undefined' remove corresponding null-like types.
        std::tie(consequentType, alternateType) =
            checker->CheckTestNullishCondition(testCondition_.testedType, smartType, testCondition_.strict);
    } else if (testCondition_.testedType->IsObjectType()) {
        auto *const testedType = testCondition_.testedType->AsObjectType();
        std::tie(consequentType, alternateType) = checker->CheckTestObjectCondition(testedType, smartType);
    } else if (testCondition_.testedType->IsArrayType()) {
        auto *const testedType = testCondition_.testedType->AsArrayType();
        std::tie(consequentType, alternateType) = checker->CheckTestObjectCondition(testedType, smartType);
    } else if (testCondition_.strict) {
        std::tie(consequentType, alternateType) =
            ComputeConditionalSubtypes(checker->Relation(), testCondition_.testedType, smartType);
    }

    return !testCondition_.negate
               ? std::make_optional(std::make_tuple(testCondition_.variable, consequentType, alternateType))
               : std::make_optional(std::make_tuple(testCondition_.variable, alternateType, consequentType));
}

void Checker::ApplySmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    ES2PANDA_ASSERT(variable != nullptr);
    if (smartType != nullptr) {
        auto *variableType = variable->TsType();

        if (Relation()->IsIdenticalTo(variableType, smartType)) {
            Analyzer().State().RemoveSmartCast(variable);
        } else {
            Analyzer().State().SetSmartCast(variable, smartType);
        }
    }
}

bool CheckerContext::CheckTestOrSmartCastCondition(SmartCastTuple const &types)
{
    auto *const &variable = std::get<VARIABLE_POSITION>(types);
    auto *const &consequentTypeNew = std::get<CONSEQUENT_TYPE_POSITION>(types);
    auto *const &alternateTypeNew = std::get<ALTERNATE_TYPE_POSITION>(types);

    if (auto const it = testSmartCasts_.find(variable); it != testSmartCasts_.end()) {
        auto *const consequentTypeOld = it->second.first;
        if (consequentTypeOld == nullptr) {
            return true;
        }

        if (consequentTypeNew != nullptr && !parent_->Relation()->IsIdenticalTo(consequentTypeOld, consequentTypeNew)) {
            it->second.first = checker::CreateUnionType(parent_, {consequentTypeOld, consequentTypeNew});
        }

        if (auto *const alternateTypeOld = it->second.second; alternateTypeOld != nullptr) {
            if (alternateTypeNew != nullptr &&
                !parent_->Relation()->IsIdenticalTo(alternateTypeOld, alternateTypeNew)) {
                it->second.second = checker::CreateUnionType(parent_, {alternateTypeOld, alternateTypeNew});
            }
        } else {
            it->second.second = alternateTypeNew;
        }

        return false;
    }

    //  NOTE: now we support only cases like 'if (x != null || y != null)' or 'if (x instanceof A || x instanceof B)'
    //  although it seems that the resulting variable type in the second case isn't used in subsequent code directly.
    //  More complex conditions can be implemented later on if the need arises.
    testSmartCasts_.emplace(variable, std::make_pair(consequentTypeNew, alternateTypeNew));
    return true;
}

//==============================================================================//

void Checker::SetArrayPreferredTypeForNestedMemberExpressions(ir::MemberExpression *expr, Type *annotationType)
{
    if ((expr == nullptr) || (annotationType == nullptr)) {
        return;
    }

    if (expr->Kind() != ir::MemberExpressionKind::ELEMENT_ACCESS) {
        return;
    }

    // Expand all member expressions
    Type *elementType = annotationType;
    ir::Expression *object = expr->Object();
    while ((object != nullptr) && (object->IsMemberExpression())) {
        ir::MemberExpression *memberExpr = object->AsMemberExpression();
        if (memberExpr->Kind() != ir::MemberExpressionKind::ELEMENT_ACCESS) {
            return;
        }

        object = memberExpr->Object();
        elementType = CreateArrayType(elementType);
    }

    // Set explicit target type for array
    if ((object != nullptr) && (object->IsArrayExpression())) {
        ir::ArrayExpression *array = object->AsArrayExpression();
        array->SetPreferredType(CreateArrayType(elementType));
    }
}

bool Checker::CheckMinimumTypeArgsPresent(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                          const ir::TSTypeParameterInstantiation *typeParams)
{
    size_t minNumberOfTypeParams =
        std::count_if(typeAliasNode->TypeParams()->Params().begin(), typeAliasNode->TypeParams()->Params().end(),
                      [](const ir::TSTypeParameter *param) { return param->DefaultType() == nullptr; });
    if (minNumberOfTypeParams > typeParams->Params().size() ||
        typeParams->Params().size() > typeAliasNode->TypeParams()->Params().size()) {
        LogError(diagnostic::EXPECTED_TYPE_ARGUMENTS, {minNumberOfTypeParams, typeParams->Params().size()},
                 typeParams->Start());
        return true;
    }

    return false;
}

ir::TypeNode *Checker::ResolveTypeNodeForTypeArg(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                                 const ir::TSTypeParameterInstantiation *typeParams, size_t idx)
{
    if (typeParams != nullptr && typeParams->Params().size() > idx) {
        return typeParams->Params().at(idx);
    }

    return typeAliasNode->TypeParams()->Params().at(idx)->DefaultType();
}

// CC-OFFNXT(huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++]) solid logic
Type *Checker::HandleTypeAlias(ir::Expression *const name, const ir::TSTypeParameterInstantiation *const typeParams,
                               ir::TSTypeAliasDeclaration *const typeAliasNode)
{
    if (typeParams == nullptr && typeAliasNode->TypeParams() != nullptr) {
        auto const &params = typeAliasNode->TypeParams()->Params();
        auto isAllTypeParamsHasDefaultType = std::find_if(params.begin(), params.end(), [](ir::TSTypeParameter *param) {
                                                 return param->DefaultType() == nullptr;
                                             }) == params.end();
        if (!isAllTypeParamsHasDefaultType) {
            LogError(diagnostic::GENERIC_ALIAS_WITHOUT_PARAMS, {}, name->Start());
            return GlobalTypeError();
        }
    }

    if (typeParams != nullptr && typeAliasNode->TypeParams() == nullptr) {
        LogError(diagnostic::NON_GENERIC_ALIAS_WITH_PARAMS, {}, typeParams->Start());
        return GlobalTypeError();
    }

    if (typeParams == nullptr && typeAliasNode->TypeParams() == nullptr) {
        return GetReferencedTypeBase(name);
    }

    if (typeParams != nullptr) {
        for (auto *const origTypeParam : typeParams->Params()) {
            Analyzer().CheckNode(origTypeParam);
        }
        if (CheckMinimumTypeArgsPresent(typeAliasNode, typeParams)) {
            return GlobalTypeError();
        }
    }

    Type *const aliasType = GetReferencedTypeBase(name);
    auto substitution = Substitution {};
    auto relation = Relation();

    for (std::size_t idx = 0U; idx < typeAliasNode->TypeParams()->Params().size(); ++idx) {
        auto *typeAliasTypeName = typeAliasNode->TypeParams()->Params().at(idx)->Name();
        auto *typeAliasType = typeAliasTypeName->Variable()->TsType();
        if (typeAliasType->IsTypeParameter()) {
            ir::TypeNode *typeNode = ResolveTypeNodeForTypeArg(typeAliasNode, typeParams, idx);
            checker::TypeStackElement tse(this, typeNode, {{diagnostic::TYPE_PARAM_CIRCULAR_DEFAULT_TYPE}},
                                          typeNode->Start());
            Type *paramType = nullptr;
            if (tse.HasTypeError()) {
                paramType = GlobalTypeError();
            } else {
                paramType = checker::TypeResolver(this).Resolve(typeNode);
            }

            EmplaceSubstituted(&substitution, typeAliasType->AsTypeParameter(), paramType);

            auto *constraintType = typeAliasType->AsTypeParameter()->GetConstraintType();
            if (paramType->IsTypeError() || constraintType->IsTypeError()) {
                continue;  // Don't issue extra error notification!
            }

            constraintType = constraintType->Substitute(relation, &substitution);
            if (!relation->IsSupertypeOf(constraintType, paramType)) {
                LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING, {paramType, constraintType}, typeNode->Start());
            }
        }
    }

    ValidateGenericTypeAliasForClonedNode(typeAliasNode->AsTSTypeAliasDeclaration(), typeParams);

    return aliasType->Substitute(Relation(), &substitution);
}

std::vector<util::StringView> Checker::GetNameForSynteticObjectType(const util::StringView &source)
{
    const std::string str = source.Mutf8();
    std::istringstream ss {str};
    const char delimiter = '.';
    std::string token;

    std::vector<util::StringView> syntheticName {};

    while (std::getline(ss, token, delimiter)) {
        if (!token.empty()) {
            util::UString sV(token, Allocator());
            syntheticName.emplace_back(sV.View());
        }
    }

    return syntheticName;
}

static std::pair<bool, util::StringView> FindSpecifierForModuleObject(ir::ResolvedImportDeclaration *importDecl,
                                                                      varbinder::Variable *binding)
{
    ES2PANDA_ASSERT(importDecl != nullptr);
    if ((!importDecl->Specifiers().empty()) && importDecl->Specifiers()[0]->IsImportNamespaceSpecifier()) {
        return std::make_pair(true, util::StringView());
    }

    for (auto item : importDecl->Specifiers()) {
        if (item->IsImportSpecifier() && (item->AsImportSpecifier()->Imported()->Variable() == binding)) {
            util::StringView alias {};
            auto specifier = item->AsImportSpecifier();
            if (specifier->Imported()->Name() != specifier->Local()->Name()) {
                alias = item->AsImportSpecifier()->Local()->Name();
            }
            return std::make_pair(true, alias);
        }
        if (item->IsImportDefaultSpecifier() && (item->AsImportDefaultSpecifier()->Local()->Variable() == binding)) {
            return std::make_pair(true, item->AsImportDefaultSpecifier()->Local()->Name());
        }
    }
    return std::make_pair(false, util::StringView());
}

static void BuildExportedFunctionSignature(Checker *checker, varbinder::Variable *var)
{
    auto method = var->AsLocalVariable()->Declaration()->Node()->AsMethodDefinition();
    ES2PANDA_ASSERT(method->Parent()->IsClassDefinition() &&
                    method->Parent()->AsClassDefinition()->Ident()->Name().Is(compiler::Signatures::GLOBAL_CLASS));
    auto classDef = method->Parent()->AsClassDefinition();
    if (classDef->TsType() == nullptr) {
        checker->BuildBasicClassProperties(classDef);
    }

    SavedCheckerContext scc(checker, checker->Analyzer().State().Status(), classDef->TsType()->AsObjectType());
    auto funcType = checker::BuildMethodSignature(checker, method);
    funcType->SetVariable(var);
    var->SetTsType(funcType);
    method->SetTsType(funcType);
}

template <checker::PropertyType TYPE>
void Checker::BindingsModuleObjectAddProperty(checker::ObjectType *moduleObjType,
                                              ir::ResolvedImportDeclaration *importDecl,
                                              const varbinder::Scope::VariableMap &bindings,
                                              const util::StringView &importPath)
{
    ES2PANDA_ASSERT(importDecl != nullptr);
    for (auto [_, var] : bindings) {
        (void)_;
        auto [foundInSpecifiers, aliasedName] = FindSpecifierForModuleObject(importDecl, var);
        auto node = var->AsLocalVariable()->Declaration()->Node();
        auto isReExportDefault = ir::IsDefaultExported(node) && !importDecl->Specifiers().empty() &&
                                 !importDecl->Specifiers()[0]->IsImportNamespaceSpecifier();
        if ((ir::IsExported(node) || ir::HasExportAlias(node) || isReExportDefault) && foundInSpecifiers) {
            if (node->IsMethodDefinition()) {
                BuildExportedFunctionSignature(this, var);
            }

            if (!aliasedName.Empty()) {
                moduleObjType->AddReExportAlias(var->Declaration()->Name(), aliasedName);
            }
            auto propNames = FindPropNameForNamespaceImport(var->AsLocalVariable()->Name(), importPath);
            for (auto &propName : propNames) {
                moduleObjType->AddProperty<TYPE>(var->AsLocalVariable(), propName);
            }
        }
    }
}

template void Checker::BindingsModuleObjectAddProperty<PropertyType::INSTANCE_DECL>(
    ObjectType *, ir::ResolvedImportDeclaration *, const varbinder::Scope::VariableMap &, const util::StringView &);
template void Checker::BindingsModuleObjectAddProperty<PropertyType::INSTANCE_METHOD>(
    ObjectType *, ir::ResolvedImportDeclaration *, const varbinder::Scope::VariableMap &, const util::StringView &);

std::vector<util::StringView> Checker::FindPropNameForNamespaceImport(const util::StringView &originalName,
                                                                      const util::StringView &importPath)
{
    std::vector<util::StringView> results;
    const auto &exportAliases = Binder()->GetSelectiveExportAliasMultimap();
    auto relatedMapItem = exportAliases.find(importPath);
    if (relatedMapItem != exportAliases.end()) {
        for (auto &item : relatedMapItem->second) {
            if (item.second.first == originalName) {
                results.push_back(item.first);
            }
        }
    }

    if (results.empty()) {
        results.push_back(originalName);
    }
    return results;
}

void Checker::SetPropertiesForModuleObject(checker::ObjectType *moduleObjType, const util::StringView &importPath,
                                           ir::ResolvedImportDeclaration *importDecl)
{
    parser::Program *program = Binder()->GetExternalProgram(importDecl);
    // Check imported properties before assigning them to module object
    ES2PANDA_ASSERT(program != nullptr);
    if (!program->IsASTChecked()) {
        // NOTE: helps to avoid endless loop in case of recursive imports that uses all bindings
        varbinder::RecordTableContext recordTableCtx(Binder(), program);
        // If external program import current program, the checker status should not contain external
        checker::SavedCheckerContext savedContext(this, Analyzer().State().Status(), Analyzer().State().ContainingClass());
        if (!Binder()->GetGlobalRecordTable()->IsExternal()) {
            // NOTE(dkofanov): Looks like dead code.
            Analyzer().RemoveStatus(CheckerStatus::IN_EXTERNAL);
        }
        auto savedProgram = Program();
        auto topScopeCtx = varbinder::TopScopeContext(Binder(), program->GlobalScope());
        Binder()->SetProgram(program);
        program->SetASTChecked();
        Analyzer().CheckNode(program->Ast());
        Binder()->SetProgram(savedProgram);
    }

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_FIELD>(
        moduleObjType, importDecl, program->GlobalClassScope()->StaticFieldScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_METHOD>(
        moduleObjType, importDecl, program->GlobalClassScope()->StaticMethodScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        moduleObjType, importDecl, program->GlobalClassScope()->StaticDeclScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        moduleObjType, importDecl, program->GlobalClassScope()->InstanceDeclScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        moduleObjType, importDecl, program->GlobalClassScope()->TypeAliasScope()->Bindings(), importPath);
}

void Checker::SetrModuleObjectTsType(ir::Identifier *local, checker::ObjectType *moduleObjType)
{
    auto *binder = static_cast<varbinder::Binder *>(Binder());

    for (auto [bindingName, var] : binder->TopScope()->Bindings()) {
        if (bindingName.Is(local->Name().Mutf8())) {
            var->SetTsType(moduleObjType);
        }
    }
}

Type *Checker::GetReferencedTypeFromBase([[maybe_unused]] Type *baseType, [[maybe_unused]] ir::Expression *name)
{
    return TypeError(name, diagnostic::INVALID_TYPE_REF, name->Start());
}

Type *Checker::GetReferencedTypeBase(ir::Expression *name)
{
    if (name->IsTSQualifiedName()) {
        return Analyzer().CheckNode(name);
    }

    if (name->IsMemberExpression()) {
        return Analyzer().CheckNode(name);
    }

    if (name->IsLiteral()) {
        return Analyzer().CheckNode(name);
    }

    ES2PANDA_ASSERT(name->IsIdentifier());
    if (name->AsIdentifier()->Variable() == nullptr) {
        Binder()->LookupTypeReference(name->AsIdentifier());
    }

    auto *const var = name->AsIdentifier()->Variable();
    ES2PANDA_ASSERT(var != nullptr);

    if (var->TsType() != nullptr && var->TsType()->IsTypeError()) {
        return name->SetTsType(GlobalTypeError());
    }

    return name->SetTsType(ResolveReferencedType(var->AsLocalVariable(), name));
}

Type *Checker::ResolveReferencedType(varbinder::LocalVariable *refVar, const ir::Expression *name)
{
    switch (refVar->Declaration()->Node()->Type()) {
        case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            return GetTypeFromInterfaceReference(refVar);
        case ir::AstNodeType::TS_ENUM_DECLARATION:
            return GlobalTypeError();
        case ir::AstNodeType::CLASS_DECLARATION:
        case ir::AstNodeType::STRUCT_DECLARATION:
        case ir::AstNodeType::CLASS_DEFINITION:
            if (refVar->Declaration()->Node()->IsClassDefinition() &&
                refVar->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed()) {
                LogError(diagnostic::NAMESPACE_AS_TYPE, {refVar->Name()}, name->Start());
                return GlobalTypeError();
            }
            return GetTypeFromClassReference(refVar);
        case ir::AstNodeType::TS_TYPE_PARAMETER:
            return GetTypeFromTypeParameterReference(refVar, name->Start());
        case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            return GetTypeFromTypeAliasReference(refVar);
        case ir::AstNodeType::ANNOTATION_DECLARATION:
            LogError(diagnostic::ANNOTATION_AS_TYPE, {}, name->Start());
            return GlobalTypeError();

        default:
            ES2PANDA_UNREACHABLE();
    }
}

checker::Type *Checker::GetElementTypeOfArray(checker::Type *type) const
{
    if (type->IsTypeError()) {
        return GlobalTypeError();
    }
    if (type->IsArrayType()) {
        return type->AsArrayType()->ElementType();
    }
    if (type->IsResizableArrayType()) {
        return type->AsResizableArrayType()->ElementType();
    }
    if (type->IsReadonlyArrayType()) {
        auto const &typeArgs = type->AsObjectType()->TypeArguments();
        ES2PANDA_ASSERT(!typeArgs.empty());
        return typeArgs.front();
    }
    ES2PANDA_UNREACHABLE();
}

const checker::Type *Checker::GetElementTypeOfArray(const checker::Type *type) const
{
    return GetElementTypeOfArray(const_cast<Type *>(type));
}

Type *Checker::NormalizeSpreadType(Type *type)
{
    while (type != nullptr && type->IsTypeAliasType()) {
        type = GetNonConstantType(type->AsTypeAliasType()->GetTargetType());
    }

    return type == nullptr ? GlobalTypeError() : GetNonConstantType(type);
}

static PropertySearchFlags BuildIteratorMethodSearchFlags(ObjectType *sourceType)
{
    auto searchFlags = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::SEARCH_IN_BASE |
                       PropertySearchFlags::SEARCH_IN_INTERFACES;
    if (sourceType->HasTypeFlag(TypeFlag::GENERIC)) {
        searchFlags |= PropertySearchFlags::SEARCH_ALL;
    }
    return searchFlags;
}

static bool IsSignatureVisibleFromCurrentContext(Checker *checker, Signature *signature)
{
    if ((checker->Analyzer().State().Status() & CheckerStatus::IGNORE_VISIBILITY) != 0U) {
        return true;
    }

    auto *const containingClass = checker->Analyzer().State().ContainingClass();
    if (containingClass == nullptr) {
        return !signature->HasSignatureFlag(SignatureFlags::PRIVATE | SignatureFlags::PROTECTED);
    }

    return IsSignatureAccessible(signature, containingClass, checker->Relation());
}

static Signature *FindZeroArgSignature(Checker *checker, FunctionType *functionType)
{
    if (functionType == nullptr) {
        return nullptr;
    }

    for (auto *const signature : functionType->CallSignatures()) {
        if (signature->Params().empty() && IsSignatureVisibleFromCurrentContext(checker, signature)) {
            return signature;
        }
    }

    return nullptr;
}

static bool IsSameBuiltinObject(const ObjectType *type, ObjectType *builtin)
{
    return builtin != nullptr && type->GetConstOriginalBaseType() == builtin->GetOriginalBaseType();
}

static bool IsStandardLibraryIterableInterface(Checker *checker, ObjectType *type)
{
    return type->IsInterface() && IsSameBuiltinObject(type, checker->GlobalBuiltinIterableType());
}

static bool IsStandardLibraryIteratorInterface(Checker *checker, ObjectType *type)
{
    return type->IsInterface() && IsSameBuiltinObject(type, checker->GlobalBuiltinIteratorType());
}

static bool CheckIteratorInterfaceForObject(Checker *checker, ObjectType *obj)
{
    if (IsStandardLibraryIteratorInterface(checker, obj)) {
        return true;
    }

    for (auto *const it : obj->Interfaces()) {
        if (CheckIteratorInterfaceForObject(checker, it)) {
            return true;
        }
    }

    return obj->SuperType() != nullptr && obj->SuperType()->IsObjectType() &&
           CheckIteratorInterfaceForObject(checker, obj->SuperType()->AsObjectType());
}

bool Checker::HasStandardLibraryIterableInterface(ObjectType *type)
{
    if (IsStandardLibraryIterableInterface(this, type)) {
        return true;
    }

    for (auto *const it : type->Interfaces()) {
        if (HasStandardLibraryIterableInterface(it)) {
            return true;
        }
    }

    return type->SuperType() != nullptr && type->SuperType()->IsObjectType() &&
           HasStandardLibraryIterableInterface(type->SuperType()->AsObjectType());
}

static bool CheckReturnTypeOfIteratorMethod(Checker *checker, ObjectType *sourceType, Signature *signature,
                                            const lexer::SourcePosition &position, bool reportDiagnostics)
{
    if ((signature->ReturnType() == nullptr || signature->ReturnType()->IsUndefinedType()) &&
        signature->Function()->HasBody() && signature->Function()->Body()->IsBlockStatement()) {
        for (auto *const it : signature->Function()->Body()->AsBlockStatement()->Statements()) {
            if (it->IsReturnStatement()) {
                SavedCheckerContext savedContext(checker, CheckerStatus::IN_CLASS, sourceType);
                checker->Analyzer().CheckNode(it->AsReturnStatement());
                break;
            }
        }
    }

    if (signature->ReturnType() != nullptr && signature->ReturnType()->IsObjectType() &&
        CheckIteratorInterfaceForObject(checker, signature->ReturnType()->AsObjectType())) {
        return true;
    }

    if (reportDiagnostics) {
        checker->LogError(diagnostic::ITERATOR_DOESNT_RETURN_ITERABLE, {}, position);
    }
    return false;
}

static Signature *GetIteratorMethodSignature(Checker *checker, Type *methodType, const lexer::SourcePosition &position,
                                             bool reportDiagnostics)
{
    auto *const methodFunctionType = methodType->AsFunctionType();
    if (methodFunctionType == nullptr) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
        }
        return nullptr;
    }

    auto *const signature = FindZeroArgSignature(checker, methodFunctionType);
    if (signature == nullptr && reportDiagnostics) {
        checker->LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
    }
    return signature;
}

static Type *GetIteratorResultElementType(Checker *checker, Signature *signature, PropertySearchFlags searchFlags,
                                          const lexer::SourcePosition &position, bool reportDiagnostics)
{
    auto *const returnType = signature->ReturnType();
    if (returnType == nullptr || !returnType->IsObjectType()) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::ITERATOR_DOESNT_RETURN_ITERABLE, {}, position);
        }
        return checker->GlobalTypeError();
    }

    auto *const nextMethod = returnType->AsObjectType()->GetProperty(checker, ir::ITERATOR_INTERFACE_METHOD, searchFlags);
    if (nextMethod == nullptr || !nextMethod->HasFlag(varbinder::VariableFlags::METHOD)) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::ITERATOR_MISSING_NEXT, {}, position);
        }
        return checker->GlobalTypeError();
    }

    auto *const nextMethodType = checker->GetTypeOfVariable(nextMethod);
    if (nextMethodType == nullptr || !nextMethodType->IsFunctionType()) {
        return checker->GlobalTypeError();
    }

    auto const *const nextSignature = FindZeroArgSignature(checker, nextMethodType->AsFunctionType());
    if (nextSignature != nullptr && nextSignature->ReturnType()->IsObjectType()) {
        auto *const resultType = nextSignature->ReturnType()->AsObjectType();
        if (IsSameBuiltinObject(resultType, checker->GlobalBuiltinIteratorResultType())) {
            return resultType->TypeArguments()[0];
        }
    }

    return checker->GlobalTypeError();
}

Type *Checker::GetElementTypeOfIteratorMethod(ObjectType *sourceType, const ir::Expression *expr,
                                              bool reportDiagnostics)
{
    auto const position = expr != nullptr ? expr->Start() : lexer::SourcePosition {};
    auto const searchFlags = BuildIteratorMethodSearchFlags(sourceType);

    auto *const method = sourceType->GetProperty(this, compiler::Signatures::ITERATOR_METHOD, searchFlags);
    if (method == nullptr || !method->HasFlag(varbinder::VariableFlags::METHOD)) {
        if (reportDiagnostics) {
            LogError(diagnostic::MISSING_ITERATOR_METHOD, {}, position);
        }
        return GlobalTypeError();
    }

    if (method->TsType() != nullptr && method->TsType()->IsFunctionType()) {
        auto *const functionType = method->TsType()->AsFunctionType();
        auto const &callSignatures = functionType->CallSignatures();
        if (callSignatures.empty() || callSignatures[0] == nullptr || callSignatures[0]->Owner() == nullptr) {
            if (reportDiagnostics) {
                LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
            }
            return GlobalTypeError();
        }
        sourceType = callSignatures[0]->Owner();
    }

    auto *const methodType = GetTypeOfVariable(method);
    if (methodType == nullptr || !methodType->IsFunctionType()) {
        if (reportDiagnostics) {
            LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
        }
        return GlobalTypeError();
    }

    auto *const signature = GetIteratorMethodSignature(this, methodType, position, reportDiagnostics);
    if (signature == nullptr) {
        return GlobalTypeError();
    }

    ES2PANDA_ASSERT(signature->Function() != nullptr);
    if (!CheckReturnTypeOfIteratorMethod(this, sourceType, signature, position, reportDiagnostics)) {
        return GlobalTypeError();
    }

    if (IsClassStaticMethod(sourceType, signature)) {
        if (reportDiagnostics) {
            LogError(diagnostic::PROP_IS_STATIC, {compiler::Signatures::ITERATOR_METHOD, sourceType->Name()}, position);
        }
        return GlobalTypeError();
    }

    return GetIteratorResultElementType(this, signature, searchFlags, position, reportDiagnostics);
}

class SpreadElementTypeCollector final {
public:
    static bool Collect(Checker *checker, Type *type, std::vector<Type *> &elementTypes)
    {
        return Collect(checker, type, elementTypes, true);
    }

    static bool IsValid(Checker *checker, Type *type)
    {
        return IsValid(checker, type, true);
    }

    static bool IsIterable(Checker *checker, Type *type)
    {
        return IsValid(checker, type, false);
    }

private:
    static bool IsValidUnion(Checker *checker, UnionType *unionType)
    {
        for (auto *const constituentType : unionType->ConstituentTypes()) {
            auto *const normalizedConstituent = checker->NormalizeSpreadType(constituentType);
            if (normalizedConstituent->IsTupleType() || !IsValid(checker, constituentType, false)) {
                return false;
            }
        }

        return !unionType->ConstituentTypes().empty();
    }

    static bool IsValid(Checker *checker, Type *type, bool allowTuple)
    {
        type = checker->NormalizeSpreadType(type);
        if (type->IsTypeError()) {
            return false;
        }

        if (type->IsUnionType()) {
            return IsValidUnion(checker, type->AsUnionType());
        }

        if (type->IsStringType() || util::Helpers::IsArrayType(type)) {
            return true;
        }

        if (type->IsTupleType()) {
            return allowTuple;
        }

        if (!type->IsObjectType()) {
            return false;
        }

        if (!checker->HasStandardLibraryIterableInterface(type->AsObjectType())) {
            return false;
        }

        auto *const iterableElementType = checker->GetElementTypeOfIteratorMethod(type->AsObjectType(), nullptr, false);
        return iterableElementType != nullptr && !iterableElementType->IsTypeError();
    }

    static bool CollectUnion(Checker *checker, UnionType *unionType, std::vector<Type *> &elementTypes)
    {
        auto const initialSize = elementTypes.size();
        for (auto *const constituentType : unionType->ConstituentTypes()) {
            auto *const normalizedConstituent = checker->NormalizeSpreadType(constituentType);
            if (normalizedConstituent->IsTupleType()) {
                elementTypes.resize(initialSize);
                return false;
            }

            if (!Collect(checker, constituentType, elementTypes, false)) {
                elementTypes.resize(initialSize);
                return false;
            }
        }

        return elementTypes.size() != initialSize;
    }

    static bool Collect(Checker *checker, Type *type, std::vector<Type *> &elementTypes, bool allowTuple)
    {
        type = checker->NormalizeSpreadType(type);
        if (type->IsTypeError()) {
            return false;
        }

        if (type->IsUnionType()) {
            return CollectUnion(checker, type->AsUnionType(), elementTypes);
        }

        if (type->IsStringType()) {
            elementTypes.emplace_back(checker->GlobalBuiltinStringType());
            return true;
        }

        if (type->IsTupleType()) {
            if (!allowTuple) {
                return false;
            }
            auto const &tupleTypes = type->AsTupleType()->GetTupleTypesList();
            if (tupleTypes.empty()) {
                elementTypes.emplace_back(checker->GlobalNeverType());
                return true;
            }
            elementTypes.insert(elementTypes.end(), tupleTypes.begin(), tupleTypes.end());
            return true;
        }

        if (util::Helpers::IsArrayType(type)) {
            elementTypes.emplace_back(checker->GetElementTypeOfArray(type));
            return true;
        }

        if (!type->IsObjectType()) {
            return false;
        }

        if (!checker->HasStandardLibraryIterableInterface(type->AsObjectType())) {
            return false;
        }

        auto *const iterableElementType = checker->GetElementTypeOfIteratorMethod(type->AsObjectType(), nullptr, false);
        if (iterableElementType != nullptr && !iterableElementType->IsTypeError()) {
            elementTypes.emplace_back(iterableElementType);
            return true;
        }

        return false;
    }
};

bool Checker::IsValidSpreadType(Type *type)
{
    return SpreadElementTypeCollector::IsValid(this, type);
}

bool Checker::IsIterableSpreadType(Type *type)
{
    return SpreadElementTypeCollector::IsIterable(this, type);
}

Type *Checker::GetElementTypeOfSpreadType(Type *type)
{
    std::vector<Type *> elementTypes;
    if (!SpreadElementTypeCollector::Collect(this, type, elementTypes) || elementTypes.empty()) {
        return GlobalTypeError();
    }

    if (elementTypes.size() == 1U) {
        return elementTypes.front();
    }

    auto *const unionType = checker::CreateUnionType(this, std::move(elementTypes));
    return GetNonConstantType(unionType->IsUnionType() ? unionType->AsUnionType()->NormalizedType() : unionType);
}

void Checker::ConcatConstantString(util::UString &target, Type *type)
{
    switch (TypeKind(type)) {
        case TypeFlag::OBJECT: {
            if (!type->IsStringType()) {
                break;
            }
            target.Append(type->AsStringType()->GetValue());
            break;
        }
        case TypeFlag::BOOLEAN: {
            target.Append(type->AsBooleanType()->GetValue() ? "true" : "false");
            break;
        }
        case TypeFlag::BYTE: {
            target.Append(std::to_string(type->AsByteType()->GetValue()));
            break;
        }
        case TypeFlag::CHAR: {
            std::string s(1, type->AsCharType()->GetValue());
            target.Append(s);
            break;
        }
        case TypeFlag::SHORT: {
            target.Append(std::to_string(type->AsShortType()->GetValue()));
            break;
        }
        case TypeFlag::INT: {
            target.Append(std::to_string(type->AsIntType()->GetValue()));
            break;
        }
        case TypeFlag::LONG: {
            target.Append(std::to_string(type->AsLongType()->GetValue()));
            break;
        }
        case TypeFlag::FLOAT: {
            target.Append(std::to_string(type->AsFloatType()->GetValue()));
            break;
        }
        case TypeFlag::DOUBLE: {
            target.Append(std::to_string(type->AsDoubleType()->GetValue()));
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

Type *Checker::HandleStringConcatenation(Type *leftType, Type *rightType)
{
    ES2PANDA_ASSERT(leftType->IsStringType() || rightType->IsStringType());

    if (!leftType->HasTypeFlag(checker::TypeFlag::CONSTANT) || !rightType->HasTypeFlag(checker::TypeFlag::CONSTANT) ||
        leftType->IsBigIntType() || rightType->IsBigIntType()) {
        return GlobalBuiltinStringType();
    }

    util::UString concatenated(Allocator());
    ConcatConstantString(concatenated, leftType);
    ConcatConstantString(concatenated, rightType);

    return CreateStringLiteralType(concatenated.View());
}

checker::FunctionType *Checker::FindFunctionInVectorGivenByName(util::StringView name,
                                                                std::vector<checker::FunctionType *> &list)
{
    for (auto *it : list) {
        if (it->Name() == name) {
            return it;
        }
    }

    return nullptr;
}

bool Checker::IsFunctionContainsSignature(checker::FunctionType *funcType, Signature *signature)
{
    for (auto *it : funcType->CallSignatures()) {
        if (checker::SignatureIsSupertypeOf(Relation(), it, signature)) {
            return true;
        }
    }

    return false;
}

bool Checker::CheckFunctionContainsClashingSignature(const checker::FunctionType *funcType, Signature *signature)
{
    for (auto *it : funcType->CallSignatures()) {
        if (checker::SignatureIsSupertypeOf(Relation(), it, signature) &&
            it->Function()->Id()->Name() == signature->Function()->Id()->Name()) {
            std::stringstream ss;
            it->ToString(ss, nullptr, true);
            auto sigStr1 = ss.str();
            ss.str(std::string {});  // Clear buffer
            signature->ToString(ss, nullptr, true);
            auto sigStr2 = ss.str();
            LogError(
                diagnostic::FUNCTION_REDECLERATION,
                {it->Function()->Id()->Name(), sigStr1.c_str(), signature->Function()->Id()->Name(), sigStr2.c_str()},
                signature->Function()->ReturnTypeAnnotation()->Start());
            return false;
        }
    }
    return true;
}

void Checker::MergeSignatures(checker::FunctionType *target, checker::FunctionType *source)
{
    for (auto *s : source->CallSignatures()) {
        if (IsFunctionContainsSignature(target, s)) {
            continue;
        }

        if (!CheckFunctionContainsClashingSignature(target, s)) {
            continue;
        }
        target->AddCallSignature(s);
    }
}

void Checker::MergeComputedAbstracts(std::vector<checker::FunctionType *> &merged,
                                     std::vector<checker::FunctionType *> &current)
{
    for (auto *curr : current) {
        auto name = curr->Name();
        auto *found = FindFunctionInVectorGivenByName(name, merged);
        if (found != nullptr) {
            MergeSignatures(found, curr);
            continue;
        }

        merged.push_back(curr);
    }
}

ir::AstNode *Checker::FindAncestorGivenByType(ir::AstNode *node, ir::AstNodeType type, const ir::AstNode *endNode)
{
    auto *iter = node->Parent();

    while (iter != endNode) {
        if (iter->Type() == type) {
            return iter;
        }

        iter = iter->Parent();
    }

    return nullptr;
}

util::StringView Checker::GetContainingObjectNameFromSignature(Signature *signature)
{
    ES2PANDA_ASSERT(signature->Function());
    auto *iter = signature->Function()->Parent();

    while (iter != nullptr) {
        if (iter->IsClassDefinition()) {
            return iter->AsClassDefinition()->Ident()->Name();
        }

        if (iter->IsTSInterfaceDeclaration()) {
            return iter->AsTSInterfaceDeclaration()->Id()->Name();
        }

        iter = iter->Parent();
    }

    ES2PANDA_UNREACHABLE();
    return {""};
}

varbinder::VariableFlags Checker::GetAccessFlagFromNode(const ir::AstNode *node)
{
    if (node->HasAnyModifier(ir::ModifierFlags::PRIVATE)) {
        return varbinder::VariableFlags::PRIVATE;
    }

    if (node->HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
        return varbinder::VariableFlags::PROTECTED;
    }

    return varbinder::VariableFlags::PUBLIC;
}

Type *Checker::CheckSwitchDiscriminant(ir::Expression *discriminant)
{
    Type *discriminantType = Analyzer().CheckNode(discriminant);
    discriminantType = GetNonConstantType(discriminantType);
    ES2PANDA_ASSERT(discriminantType != nullptr);

    return discriminantType;
}

Type *Checker::MaybeBoxExpression(ir::Expression *expr)
{
    auto *promoted = MaybeBoxType(expr->TsType());
    return promoted;
}

void Checker::CheckForSameSwitchCases(ArenaVector<ir::SwitchCaseStatement *> const &cases)
{
    CheckItemCasesConstant(cases);
}

std::string Checker::GetStringFromIdentifierValue(checker::Type *caseType) const
{
    if (caseType->IsStringType()) {
        return std::string(caseType->AsStringType()->GetValue());
    }
    const auto identifierTypeKind = Checker::TypeKind(caseType);
    switch (identifierTypeKind) {
        case TypeFlag::BYTE: {
            return std::to_string(caseType->AsByteType()->GetValue());
        }
        case TypeFlag::SHORT: {
            return std::to_string(caseType->AsShortType()->GetValue());
        }
        case TypeFlag::CHAR: {
            return std::to_string(caseType->AsCharType()->GetValue());
        }
        case TypeFlag::INT: {
            return std::to_string(caseType->AsIntType()->GetValue());
        }
        case TypeFlag::LONG: {
            return std::to_string(caseType->AsLongType()->GetValue());
        }
        case TypeFlag::OBJECT: {
            Binder()->ThrowError(caseType->AsObjectType()->Variable()->Declaration()->Node()->Start(),
                                 diagnostic::NOT_IMPLEMENTED);
            return "error";
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

bool IsConstantMemberOrIdentifierExpression(ir::Expression *expression, bool checkForConst = false)
{
    varbinder::Variable *var = nullptr;
    if (expression->IsIdentifier()) {
        var = expression->AsIdentifier()->Variable();
    } else if (expression->IsMemberExpression()) {
        var = expression->AsMemberExpression()->PropVar();
    }

    if (var == nullptr) {
        return false;
    }
    ES2PANDA_ASSERT(var->TsType() != nullptr);
    bool isConst = checkForConst ? (var->TsType()->HasTypeFlag(checker::TypeFlag::CONSTANT)) : true;
    return ((var->Declaration()->IsConstDecl() && isConst) ||
            (var->Declaration()->IsReadonlyDecl() && var->HasFlag(varbinder::VariableFlags::STATIC)));
}

void CheckEnumCaseUnqualified(Checker *checker, ir::Expression const *const caseTest)
{
    if (!caseTest->IsMemberExpression()) {
        checker->LogError(diagnostic::SWITCH_ENUM_NOT_UNQUALIFIED_ENUM_CONST, {}, caseTest->Start());
        return;
    }

    auto caseMember = caseTest->AsMemberExpression();
    auto baseObject = caseMember->Object();

    util::StringView enumName;
    if (baseObject->IsIdentifier()) {
        enumName = baseObject->AsIdentifier()->Name();
    } else if (baseObject->IsMemberExpression()) {
        enumName = baseObject->AsMemberExpression()->Property()->AsIdentifier()->Name();
    } else {
        checker->LogError(diagnostic::SWITCH_ENUM_NOT_UNQUALIFIED_ENUM_CONST, {}, caseTest->Start());
    }

    auto enumType = caseTest->TsType()->AsObjectType();
    if (enumName != enumType->Name()) {
        checker->LogError(diagnostic::SWITCH_ENUM_NOT_UNQUALIFIED_ENUM_CONST, {}, caseTest->Start());
    }
}

void Checker::CheckItemCasesConstant(ArenaVector<ir::SwitchCaseStatement *> const &cases)
{
    for (auto &it : cases) {
        auto *caseTest = it->Test();
        if (caseTest == nullptr) {
            continue;
        }
        auto *caseType = MaybeUnboxType(caseTest->TsType());
        if (caseType->HasTypeFlag(TypeFlag::TYPE_ERROR)) {
            continue;
        }

        if (caseTest->TsType()->IsEnumType()) {
            CheckEnumCaseUnqualified(this, caseTest);
            continue;
        }

        if (caseTest->IsIdentifier() || caseTest->IsMemberExpression()) {
            if (!IsConstantMemberOrIdentifierExpression(caseTest)) {
                LogError(diagnostic::NOT_CONSTANT, {}, it->Start());
                continue;
            }
        }
    }
}

bool Checker::CompareIdentifiersValuesAreDifferent(ir::Expression *compareValue, const std::string &caseValue)
{
    checker::Type *compareCaseType = compareValue->TsType();

    if (compareCaseType->HasTypeFlag(TypeFlag::TYPE_ERROR)) {
        return true;
    }

    if (IsConstantMemberOrIdentifierExpression(compareValue)) {
        const auto compareCaseValue = GetStringFromIdentifierValue(compareCaseType);
        return caseValue != compareCaseValue;
    }

    return caseValue != compareValue->ToString();
}

bool Checker::IsSameDeclarationType(varbinder::LocalVariable *target, varbinder::LocalVariable *compare)
{
    return target->Declaration()->Type() == compare->Declaration()->Type();
}

ir::BlockStatement *Checker::FindFinalizerOfTryStatement(ir::AstNode *startFrom, const ir::AstNode *p)
{
    auto *iter = startFrom->Parent();

    do {
        if (iter->IsBlockStatement()) {
            ir::BlockStatement *finallyBlock = iter->AsBlockStatement();

            if (finallyBlock == p->AsTryStatement()->FinallyBlock()) {
                return finallyBlock;
            }
        }

        iter = iter->Parent();
    } while (iter != p);

    return nullptr;
}

ObjectType *Checker::GetRelevantArgumentedTypeFromChild(ObjectType *const child, ObjectType *const target)
{
    if (child->GetDeclNode() == target->GetDeclNode()) {
        auto *relevantType = CreateObjectType(child->GetDeclNode(), child->GetObjectFlags());

        ArenaVector<Type *> params = child->TypeArguments();
        ES2PANDA_ASSERT(relevantType != nullptr);
        relevantType->SetTypeArguments(std::move(params));
        relevantType->SetEnclosingType(child->EnclosingType());
        relevantType->SetSuperType(child->SuperType());

        return relevantType;
    }

    ES2PANDA_ASSERT(child->SuperType() != nullptr);

    return GetRelevantArgumentedTypeFromChild(child->SuperType(), target);
}

Substitution Checker::ArenaSubstitutionToSubstitution(const ArenaSubstitution *orig)
{
    Substitution copied {};
    std::copy(orig->begin(), orig->end(), std::inserter(copied, copied.end()));
    return copied;
}

void Checker::EmplaceSubstituted(Substitution *substitution, TypeParameter *tparam, Type *typeArg)
{
    // *only* reference type may be substituted, no exceptions
    ES2PANDA_ASSERT(typeArg->IsReferenceType());
    ES2PANDA_ASSERT(substitution != nullptr);
    substitution->emplace(tparam, typeArg);
}

void Checker::EmplaceSubstituted(ArenaSubstitution *substitution, TypeParameter *tparam, Type *typeArg)
{
    // *only* reference type may be substituted, no exceptions
    ES2PANDA_ASSERT(typeArg->IsReferenceType());
    substitution->emplace(tparam, typeArg);
}

ObjectType *Checker::GetOriginalBaseType(Type *const object)
{
    if (object == nullptr || !object->IsObjectType()) {
        return nullptr;
    }

    return object->AsObjectType()->GetOriginalBaseType();
}

void Checker::CheckValidGenericTypeParameter(Type *const argType, const lexer::SourcePosition &pos)
{
    std::stringstream ss;
    argType->ToString(ss);
    LogError(diagnostic::INVALID_TYPE_PARAM, {ss.str()}, pos);
}

bool Checker::CheckNumberOfTypeArguments(ObjectType *const type, ir::TSTypeParameterInstantiation *const typeArgs,
                                         const lexer::SourcePosition &pos)
{
    auto const &typeParams = type->TypeArguments();
    if (typeParams.empty()) {
        if (typeArgs != nullptr) {
            LogError(diagnostic::NOT_GENERIC, {type}, pos);
            return false;
        }
        return true;
    }

    size_t minimumTypeArgs = std::count_if(typeParams.begin(), typeParams.end(), [](Type *param) {
        return param->IsTypeParameter() && param->AsTypeParameter()->GetDefaultType() == nullptr;
    });
    if (typeArgs == nullptr && minimumTypeArgs > 0) {
        LogError(diagnostic::GENERIC_WITHOUT_TYPE_PARAMS, {type}, pos);
        return false;
    }

    if (typeArgs != nullptr &&
        ((minimumTypeArgs > typeArgs->Params().size()) || (typeParams.size() < typeArgs->Params().size()))) {
        LogError(diagnostic::GENERIC_TYPE_PARAM_COUNT_MISMATCH, {type, minimumTypeArgs, typeArgs->Params().size()},
                 pos);
        return false;
    }
    return true;
}

bool Checker::ValidateArrayTypeInitializerByElement(ir::ArrayExpression *node, Type *target)
{
    bool ok = true;
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(target != nullptr);
    if (target->IsTupleType()) {
        return true;
    }

    for (uint32_t index = 0; index < node->Elements().size(); index++) {
        ir::Expression *currentArrayElem = node->Elements()[index];
        Type *currentArrayElementType = Analyzer().CheckNode(currentArrayElem);
        if (currentArrayElem->IsSpreadElement() && currentArrayElementType->IsTupleType()) {
            currentArrayElementType =
                util::Helpers::CreateUnionOfTupleConstituentTypes(this, currentArrayElementType->AsTupleType());
        } else if (currentArrayElem->IsSpreadElement()) {
            currentArrayElementType = GetElementTypeOfSpreadType(currentArrayElementType);
        }
        auto assignCtx =
            AssignmentContext(Relation(), currentArrayElem, currentArrayElementType, GetElementTypeOfArray(target),
                              currentArrayElem->Start(), std::nullopt, TypeRelationFlag::NONE);
        if (!assignCtx.IsAssignable()) {
            LogError(diagnostic::ARRAY_ELEMENT_INIT_TYPE_INCOMPAT,
                     {index, currentArrayElementType, GetElementTypeOfArray(target)}, currentArrayElem->Start());
            ok = false;
        }
    }
    return ok;
}

bool Checker::NeedTypeInference(const ir::ScriptFunction *lambda)
{
    if (lambda->ReturnTypeAnnotation() == nullptr) {
        return true;
    }
    for (auto *const param : lambda->Params()) {
        if (param->AsParameterExpression()->TypeAnnotation() == nullptr) {
            return true;
        }
    }
    return false;
}

void Checker::InferTypesForLambda(ir::ScriptFunction *lambda, ir::FunctionType *calleeType,
                                  Signature *maybeSubstitutedFunctionSig)
{
    if (lambda->ReturnTypeAnnotation() == nullptr) {
        Type *inferredReturnType = checker::TypeResolver(this).Resolve(calleeType->ReturnType());
        if (maybeSubstitutedFunctionSig != nullptr) {
            inferredReturnType = maybeSubstitutedFunctionSig->ReturnType();
        }
        lambda->SetPreferredReturnType(inferredReturnType);
        /*
         * NOTE(knazarov): Should be intersection of type Promise<T> with the preferred type of the func;
         * However, current implementation lacks the support for intersection of two types;
         * Rewrite when intersection types are supported;
         */
        if (lambda->IsAsyncFunc()) {
            lambda->SetPreferredReturnType(ResolvePreferredReturnTypeForAsyncFunction(lambda));
        }
    }

    if (calleeType->Params().empty()) {
        return;
    }

    for (size_t i = 0; i < lambda->Params().size(); ++i) {
        if (!lambda->Params().at(i)->IsParameterExpression()) {
            LogError(diagnostic::INVALID_LAMBDA_PARAMETER, lambda->Params().at(i)->Start());
            continue;
        }
        auto *const lambdaParam = lambda->Params().at(i)->AsParameterExpression()->Ident();
        if (lambdaParam->TypeAnnotation() != nullptr) {
            continue;
        }

        Type *inferredType = Analyzer().CheckNode(calleeType->Params()[i]->AsParameterExpression()->TypeAnnotation());
        if (maybeSubstitutedFunctionSig != nullptr) {
            auto sigParamSize = maybeSubstitutedFunctionSig->Params().size();
            ES2PANDA_ASSERT(
                sigParamSize == calleeType->Params().size() ||
                (maybeSubstitutedFunctionSig->HasRestParameter() && sigParamSize <= calleeType->Params().size()));
            if (i < sigParamSize) {
                inferredType = maybeSubstitutedFunctionSig->Params()[i]->TsType();
            } else if (!maybeSubstitutedFunctionSig->RestVar()->TsType()->IsTupleType()) {
                inferredType = GetElementTypeOfArray(maybeSubstitutedFunctionSig->RestVar()->TsType());
            }
        }
        lambdaParam->Variable()->SetTsType(inferredType);
        lambdaParam->SetTsType(inferredType);
    }
}

void Checker::InferTypesForLambda(ir::ScriptFunction *lambda, Signature *signature)
{
    ES2PANDA_ASSERT(signature->Params().size() >= lambda->Params().size());
    for (size_t i = 0; i < lambda->Params().size(); ++i) {
        if (!lambda->Params().at(i)->IsParameterExpression()) {
            LogError(diagnostic::INVALID_LAMBDA_PARAMETER, lambda->Params().at(i)->Start());
            continue;
        }
        auto *const lambdaParam = lambda->Params().at(i)->AsParameterExpression()->Ident();
        if (lambdaParam->TypeAnnotation() == nullptr) {
            lambdaParam->Variable()->SetTsType(signature->Params().at(i)->TsType());
            lambdaParam->SetTsType(signature->Params().at(i)->TsType());
        }
    }

    if (lambda->ReturnTypeAnnotation() == nullptr) {
        lambda->SetPreferredReturnType(signature->ReturnType());
        /*
         * NOTE(knazarov): Should be intersection of type Promise<T> with the preferred type of the func;
         * However, current implementation lacks the support for intersection of two types;
         * Rewrite when intersection types are supported;
         */
        if (lambda->IsAsyncFunc()) {
            lambda->SetPreferredReturnType(ResolvePreferredReturnTypeForAsyncFunction(lambda));
        }
    }
}

void Checker::ModifyPreferredType(ir::ArrayExpression *const arrayExpr, Type *const newPreferredType)
{
    // After modifying the preferred type of an array expression, it needs to be rechecked at the call site
    arrayExpr->SetPreferredType(newPreferredType);
    arrayExpr->SetTsType(nullptr);

    for (auto *const element : arrayExpr->Elements()) {
        if (element->IsArrayExpression()) {
            ModifyPreferredType(element->AsArrayExpression(), nullptr);
        }
    }
}

void Checker::TryInferTypeForLambdaTypeAlias(ir::ArrowFunctionExpression *expr, FunctionType *calleeType)
{
    ES2PANDA_ASSERT(expr->IsArrowFunctionExpression());
    ES2PANDA_ASSERT(calleeType->IsArrowType());

    ir::ScriptFunction *const lambda = expr->AsArrowFunctionExpression()->Function();

    auto *signature = calleeType->CallSignaturesOfMethodOrArrow()[0];
    if (signature->Params().size() >= lambda->Params().size() && NeedTypeInference(lambda)) {
        InferTypesForLambda(lambda, signature);
    }
}

bool Checker::IsInLocalClass(const ir::AstNode *node) const
{
    while (node != nullptr) {
        if (node->Type() == ir::AstNodeType::CLASS_DEFINITION) {
            return node->AsClassDefinition()->IsLocal();
        }
        node = node->Parent();
    }

    return false;
}

ir::Expression *Checker::GenerateImplicitInstantiateArg(const std::string &className)
{
    auto context = Binder()->GetContext();
    auto parser = context->parser;
    std::string implicitInstantiateArgument = "()=>{return new " + className + "()}";

    auto *argExpr = parser->CreateExpression(implicitInstantiateArgument);
    // NOTE(kaskov): #23399 We temporary delete SourceRange of all artificially created nodes (not from original
    // Lexer()), because all errors, which created by this code, will got a segfault. That caused because Program exist
    // till the end this function, and not avaible in diagnosticEngine. Now errors printed, but whitout position
    // because it doesn't actually exist). PS.Previously written competely wrong positons and file, so situation
    // isn't changed.
    compiler::SetSourceRangesRecursively(argExpr, lexer::SourceRange());
    argExpr->IterateRecursively([](ir::AstNode *node) -> void { node->SetRange(lexer::SourceRange()); });
    compiler::ScopesInitPhase::RunExternalNode(argExpr, Program());

    return argExpr;
}

static bool IsInterfaceObjectLiteralClass(const ir::ClassDefinition *classDef)
{
    if (classDef == nullptr || !classDef->HasAnnotations()) {
        return false;
    }

    auto isInterfaceObjectLiteralAnno = [](ir::AnnotationUsage *annotation) -> bool {
        if (annotation == nullptr || annotation->Expr() == nullptr) {
            return false;
        }
        auto *expr = annotation->Expr();
        if (expr->IsCallExpression()) {
            expr = expr->AsCallExpression()->Callee();
        }
        return expr != nullptr && expr->IsIdentifier() &&
               expr->AsIdentifier()->Name() == compiler::Signatures::INTERFACE_OBJ_LITERAL;
    };
    for (auto *annotation : classDef->Annotations()) {
        if (isInterfaceObjectLiteralAnno(annotation)) {
            return true;
        }
    }
    return false;
}

static void ReInitScopesForTypeAnnotation(Checker *checker, ir::TypeNode *typeAnno, varbinder::Scope *paramScope)
{
    if (typeAnno != nullptr) {
        compiler::ClearTypesVariablesAndScopes(typeAnno);
        auto classCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), paramScope);
        compiler::ScopesInitPhase::RunExternalNode(typeAnno, checker->Binder());
    }
}

static void SetTypeAnnotationForSetterParam(Checker *checker, ir::Identifier *paramIdent, ir::ClassProperty *field,
                                            varbinder::FunctionParamScope *paramScope)
{
    ir::TypeNode *typeAnnotation = nullptr;
    if (field->TypeAnnotation() != nullptr) {
        typeAnnotation = field->TypeAnnotation()->Clone(checker->Allocator(), paramIdent);
    } else {
        ES2PANDA_ASSERT(field->TsType() != nullptr);
        typeAnnotation =

            checker->Allocator()->New<ir::OpaqueTypeNode>(field->TsType(), checker->Allocator());
    }
    paramIdent->SetTypeAnnotation(typeAnnotation);
    ReInitScopesForTypeAnnotation(checker, typeAnnotation, paramScope);
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
void Checker::GenerateGetterSetterBody(ArenaVector<ir::Statement *> &stmts, ArenaVector<ir::Expression *> &params,
                                       ir::ClassProperty *const field, varbinder::FunctionParamScope *paramScope,
                                       bool isSetter)
{
    auto *classDef = field->Parent()->AsClassDefinition();

    ir::Expression *baseExpression;
    if ((field->Modifiers() & ir::ModifierFlags::SUPER_OWNER) != 0U) {
        baseExpression = Allocator()->New<ir::SuperExpression>();
    } else {
        baseExpression = Allocator()->New<ir::ThisExpression>();
    }
    baseExpression->SetParent(classDef);
    baseExpression->SetTsType(classDef->TsType());

    auto *memberExpression =

        ProgramAllocNode<ir::MemberExpression>(baseExpression,

                                               field->Key()->AsIdentifier()->Clone(Allocator(), nullptr),
                                               ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
    memberExpression->SetTsType(field->TsType());
    memberExpression->SetPropVar(field->Key()->Variable()->AsLocalVariable());
    memberExpression->SetRange(classDef->Range());
    if (memberExpression->ObjType() == nullptr && classDef->TsType() != nullptr) {
        memberExpression->SetObjectType(classDef->TsType()->AsObjectType());
    }

    if (!isSetter) {
        stmts.push_back(ProgramAllocNode<ir::ReturnStatement>(memberExpression));
        return;
    }

    auto *paramIdent = field->Key()->AsIdentifier()->Clone(Allocator(), nullptr);

    SetTypeAnnotationForSetterParam(this, paramIdent, field, paramScope);

    auto *paramExpression = ProgramAllocNode<ir::ParameterExpression>(paramIdent, false, Allocator());
    paramExpression->SetRange(paramIdent->Range());

    auto [paramVar, node] = paramScope->AddParamDecl(Allocator(), Binder(), paramExpression);
    if (node != nullptr) {
        Binder()->ThrowRedeclaration(node->Start(), paramVar->Name(), paramVar->Declaration()->Type());
    }

    paramIdent->SetVariable(paramVar);
    paramExpression->SetVariable(paramVar);
    params.push_back(paramExpression);

    auto ident = ProgramAllocNode<ir::Identifier>(paramExpression->Ident()->Name(), Allocator());
    ident->SetVariable(paramExpression->Variable());
    ident->SetTsTypeAnnotation(nullptr);
    auto *assignmentExpression =

        ProgramAllocNode<ir::AssignmentExpression>(memberExpression, ident, lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    ident->SetParent(assignmentExpression);
    assignmentExpression->SetTsType(paramVar->TsType());

    assignmentExpression->SetRange({field->Start(), field->End()});

    stmts.push_back(ProgramAllocNode<ir::ExpressionStatement>(assignmentExpression));

    stmts.push_back(Allocator()->New<ir::ReturnStatement>(nullptr));
}

static ir::BlockStatement *GenGetterSetterBodyHelper(Checker *checker, ArenaVector<ir::Statement *> &stmts,
                                                     ir::ClassProperty *const property,
                                                     varbinder::FunctionScope *functionScope)
{
    if (property->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        return nullptr;
    }
    auto *body = checker->ProgramAllocNode<ir::BlockStatement>(checker->Allocator(), std::move(stmts));
    ES2PANDA_ASSERT(body != nullptr);
    body->SetScope(functionScope);
    return body;
}

// Need to avoid codecheck
static std::tuple<ir::ScriptFunction *, varbinder::FunctionScope *, ir::ModifierFlags> GenGetterSetterScriptFunc(
    ir::ClassProperty *const property, ir::ClassProperty *const field, varbinder::ClassScope *classScope, bool isSetter,
    Checker *checker)
{
    auto *paramScope = checker->Allocator()->New<varbinder::FunctionParamScope>(checker->Allocator(), classScope);
    auto *functionScope = checker->Allocator()->New<varbinder::FunctionScope>(checker->Allocator(), paramScope);

    functionScope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(functionScope);
    auto classCtx = varbinder::LexicalScope<varbinder::ClassScope>::Enter(checker->Binder(), classScope);

    ArenaVector<ir::Expression *> params(checker->Allocator()->Adapter());
    ArenaVector<ir::Statement *> stmts(checker->Allocator()->Adapter());

    checker->GenerateGetterSetterBody(stmts, params, field, paramScope, isSetter);

    auto funcFlags = isSetter ? ir::ScriptFunctionFlags::SETTER
                              : ir::ScriptFunctionFlags::GETTER | ir::ScriptFunctionFlags::HAS_RETURN;
    auto *returnTypeAnn = isSetter || field->TypeAnnotation() == nullptr
                              ? nullptr

                              : field->TypeAnnotation()->Clone(checker->Allocator(), nullptr);
    ReInitScopesForTypeAnnotation(checker, returnTypeAnn, paramScope);

    ir::ModifierFlags modifierFlag =
        (ir::ModifierFlags::PUBLIC |
         static_cast<ir::ModifierFlags>(property->Modifiers() & ir::ModifierFlags::DECLARE) |
         (isSetter ? ir::ModifierFlags::SETTER : ir::ModifierFlags::GETTER));

    auto *func = checker->ProgramAllocNode<ir::ScriptFunction>(
        checker->Allocator(),

        ir::ScriptFunction::ScriptFunctionData {GenGetterSetterBodyHelper(checker, stmts, property, functionScope),
                                                ir::FunctionSignature(nullptr, std::move(params), returnTypeAnn),
                                                funcFlags, modifierFlag});
    paramScope->BindNode(func);
    func->SetOriginalNode(field);
    return {func, functionScope, modifierFlag};
}

ir::MethodDefinition *Checker::GenerateDefaultGetterSetter(ir::ClassProperty *const property,
                                                           ir::ClassProperty *const field,
                                                           varbinder::ClassScope *classScope, bool isSetter,
                                                           Checker *checker)
{
    auto [func, functionScope, modifierFlag] =

        GenGetterSetterScriptFunc(property, field, classScope, isSetter, checker);
    func->SetRange(field->Range());
    func->SetScope(functionScope);

    auto *methodIdent = property->Key()->AsIdentifier()->Clone(checker->Allocator(), nullptr);

    auto *funcExpr = checker->ProgramAllocNode<ir::FunctionExpression>(func);
    CHECK_NOT_NULL(funcExpr);
    funcExpr->SetRange(func->Range());
    func->AddFlag(ir::ScriptFunctionFlags::METHOD);

    auto *method = checker->ProgramAllocNode<ir::MethodDefinition>(
        isSetter ? ir::MethodDefinitionKind::SET : ir::MethodDefinitionKind::GET, methodIdent, funcExpr, modifierFlag,
        checker->Allocator(), false);
    auto *decl = checker->Allocator()->New<varbinder::FunctionDecl>(checker->Allocator(),
                                                                    property->Key()->AsIdentifier()->Name(), method);
    auto *var = checker->Allocator()->New<varbinder::LocalVariable>(decl, varbinder::VariableFlags::VAR);
    CHECK_NOT_NULL(var);
    var->AddFlag(varbinder::VariableFlags::METHOD);

    methodIdent->SetVariable(var);

    auto *methodId = method->Id();
    CHECK_NOT_NULL(methodId);
    methodId->SetMutator();
    method->SetRange(field->Range());
    auto *methodFunc = method->Function();
    CHECK_NOT_NULL(methodFunc);

    methodFunc->SetIdent(methodId->Clone(checker->Allocator(), nullptr));
    methodFunc->AddModifiers(method->Modifiers());
    method->SetVariable(var);
    method->SetParent(field->Parent());

    functionScope->BindNode(func);

    checker->Binder()->ResolveMethodDefinition(method);
    method->Function()->ClearFlag(ir::ScriptFunctionFlags::EXTERNAL);

    functionScope->BindName(classScope->Node()->AsClassDefinition()->InternalName());
    checker->Analyzer().CheckNode(method);

    return method;
}

ir::ClassProperty *GetSuperClassProp(checker::Checker *checker, ir::ClassProperty *interfaceProp, ObjectType *classType)
{
    auto *const classProp =
        classType
            ->GetProperty(checker, interfaceProp->Key()->AsIdentifier()->Name(),
                          PropertySearchFlags::SEARCH_INSTANCE_FIELD | PropertySearchFlags::SEARCH_IN_BASE)
            ->Declaration()
            ->Node()
            ->AsClassProperty();
    classProp->AddModifiers(ir::ModifierFlags::SUPER_OWNER);
    return classProp;
}

void Checker::SetupGetterSetterFlags(ir::ClassProperty *originalProp, ObjectType *classType,
                                     ir::MethodDefinition *getter, ir::MethodDefinition *setter, const bool inExternal)
{
    auto getProgram = [](ir::AstNode *node) { return node->Range().start.Program(); };

    auto *const classDef = classType->GetDeclNode()->AsClassDefinition();
    for (auto &method : {getter, setter}) {
        if (method == nullptr) {
            continue;
        }

        const auto mflag = method == getter ? ir::ModifierFlags::GETTER : ir::ModifierFlags::SETTER;
        const auto tflag = method == getter ? TypeFlag::GETTER : TypeFlag::SETTER;

        method->TsType()->AddTypeFlag(tflag);
        method->Variable()->SetTsType(method->TsType());
        auto *func = method->Function();
        ES2PANDA_ASSERT(func != nullptr);
        if (((originalProp->Modifiers() & mflag) != 0U)) {
            func->AddModifiers(ir::ModifierFlags::OVERRIDE);
        }

        if (inExternal && !getProgram(originalProp)->IsBuiltSimultaneously()) {
            func->AddFlag(ir::ScriptFunctionFlags::EXTERNAL);
        }

        if (originalProp->HasAnyModifier(ir::ModifierFlags::DECLARE)) {  // NOTE(vpukhov): #28197 DECLARE flag should not be read from the method
            method->AddModifiers(ir::ModifierFlags::DECLARE);
            func->AddModifiers(ir::ModifierFlags::DECLARE);
        }
        this->CheckOverride(func->Signature());
        method->SetParent(classDef);
        classType->AddProperty<checker::PropertyType::INSTANCE_METHOD>(method->Variable()->AsLocalVariable());
    }
}

void Checker::GenerateGetterSetterPropertyAndMethod(ir::ClassProperty *originalProp, ObjectType *classType)
{
    auto *const classDef = classType->GetDeclNode()->AsClassDefinition();

    originalProp->ClearModifiers(ir::ModifierFlags::OVERRIDE);
    auto isSuperClassProp = (originalProp->Modifiers() & ir::ModifierFlags::SUPER_OWNER) != 0U;

    auto *const classProp = isSuperClassProp ? GetSuperClassProp(this, originalProp, classType) : originalProp;
    if (!isSuperClassProp) {
        classType->AddProperty<PropertyType::INSTANCE_FIELD>(classProp->Key()->Variable()->AsLocalVariable());
    }
    if (IsInterfaceObjectLiteralClass(classDef)) {
        return;
    }

    auto *interfaceProp = originalProp->Clone(Allocator(), originalProp->Parent());
    interfaceProp->SetRange(originalProp->Range());
    interfaceProp->ClearModifiers(ir::ModifierFlags::GETTER_SETTER);

    auto *const scope = Scope()->AsClassScope();

    auto classCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), scope);
    ReInitScopesForTypeAnnotation(this, interfaceProp->TypeAnnotation(), scope);

    ir::MethodDefinition *getter = GenerateDefaultGetterSetter(interfaceProp, classProp, scope, false, this);
    getter->SetOriginalNode(classProp);
    classDef->EmplaceBody(getter);

    const auto &name = getter->Key()->AsIdentifier()->Name();

    ir::MethodDefinition *setter =

        GenerateDefaultGetterSetter(interfaceProp, classProp, Scope()->AsClassScope(), true, this);
    setter->SetOriginalNode(classProp);

    if (classProp->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        setter->ClearModifiers(ir::ModifierFlags::PUBLIC | ir::ModifierFlags::PROTECTED);
        setter->AddModifiers(ir::ModifierFlags::PRIVATE);
    }

    auto *const methodScope = scope->InstanceMethodScope();
    auto *const decl = Allocator()->New<varbinder::FunctionDecl>(Allocator(), name, getter);

    auto *var = methodScope->AddDecl(Allocator(), decl);
    if (var == nullptr) {
        auto *const prevDecl = methodScope->FindDecl(name);
        for (const auto &method : {getter, setter}) {
            if (method != nullptr) {
                prevDecl->Node()->AsMethodDefinition()->AddOverload(method);
            }
        }
        var = methodScope->FindLocal(name, varbinder::ResolveBindingOptions::BINDINGS);
        var->AddFlag(varbinder::VariableFlags::METHOD);
    }

    getter->Function()->Id()->SetVariable(var);

    SetupGetterSetterFlags(originalProp, classType, getter, setter, Analyzer().HasStatus(CheckerStatus::IN_EXTERNAL));

    if (setter != nullptr && !setter->TsType()->IsTypeError()) {
        getter->Variable()->TsType()->AsFunctionType()->AddCallSignature(
            setter->TsType()->AsFunctionType()->CallSignatures()[0]);
        getter->AddOverload(setter);
        setter->SetParent(getter);
    }
}

void Checker::CreateTransformedCallee(ir::Identifier *ident, ir::Identifier *classId, ir::Identifier *methodId,
                                      ir::CallExpression *callExpr)
{
    ir::MemberExpression *transformedCallee = nullptr;
    classId->SetRange(ident->Range());
    if (ident->Parent()->IsMemberExpression()) {
        transformedCallee = ProgramAllocNode<ir::MemberExpression>(
            ident->Parent()->AsMemberExpression(), methodId, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
        ident->Parent()->AsMemberExpression()->SetParent(transformedCallee);
    } else {
        transformedCallee = ProgramAllocNode<ir::MemberExpression>(
            classId, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
        transformedCallee->SetParent(callExpr);
    }

    methodId->SetRange(ident->Range());
    transformedCallee->SetRange(ident->Range());
    // Note: Should not modify the AST
    // Related issue: #issue27122
    callExpr->SetCallee(transformedCallee);
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
bool Checker::TryTransformingToStaticInvoke(ir::Identifier *const ident, const Type *resolvedType)
{
    ir::CallExpression *callExpr = nullptr;
    if (ident->Parent()->IsMemberExpression()) {
        callExpr = ident->Parent()->Parent()->AsCallExpression();
    } else {
        ES2PANDA_ASSERT(ident->Parent()->IsCallExpression());
        ES2PANDA_ASSERT(ident->Parent()->AsCallExpression()->Callee() == ident);
        callExpr = ident->Parent()->AsCallExpression();
    }

    if (!resolvedType->IsObjectType() || IsVariableGetterSetter(ident->Variable())) {
        return false;
    }

    auto className = ident->Name();
    std::string_view propertyName;

    PropertySearchFlags searchFlag = PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::SEARCH_IN_BASE |
                                     PropertySearchFlags::SEARCH_STATIC_METHOD;
    auto *instantiateMethod =
        resolvedType->AsObjectType()->GetProperty(this, compiler::Signatures::STATIC_INSTANTIATE_METHOD, searchFlag);
    auto *invokeMethod =
        resolvedType->AsObjectType()->GetProperty(this, compiler::Signatures::STATIC_INVOKE_METHOD, searchFlag);
    if (instantiateMethod != nullptr) {
        propertyName = compiler::Signatures::STATIC_INSTANTIATE_METHOD;
    } else if (invokeMethod != nullptr) {
        propertyName = compiler::Signatures::STATIC_INVOKE_METHOD;
    } else {
        LogError(diagnostic::NO_STATIC_INVOKE,
                 {compiler::Signatures::STATIC_INVOKE_METHOD, compiler::Signatures::STATIC_INSTANTIATE_METHOD,
                  className, className},
                 ident->Start());
        return true;
    }

    auto *classId = ProgramAllocNode<ir::Identifier>(className, Allocator());

    auto *methodId = ProgramAllocNode<ir::Identifier>(propertyName, Allocator());
    if (propertyName == compiler::Signatures::STATIC_INSTANTIATE_METHOD) {
        methodId->SetVariable(instantiateMethod);
    } else if (propertyName == compiler::Signatures::STATIC_INVOKE_METHOD) {
        methodId->SetVariable(invokeMethod);
    }

    CreateTransformedCallee(ident, classId, methodId, callExpr);
    if (instantiateMethod != nullptr) {
        auto lexScope {varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), compiler::NearestScope(callExpr))};

        auto *argExpr = GenerateImplicitInstantiateArg(std::string(className));

        argExpr->SetParent(callExpr);
        argExpr->SetRange(ident->Range());

        Binder()->HandleCustomNodes(argExpr);

        auto &arguments = callExpr->Arguments();
        arguments.insert(arguments.begin(), argExpr);
    }

    return true;
}

static void AddImportNamespacePropertyToObjectType(ir::ReExportDeclaration *reExportDecl,
                                                   checker::ObjectType *lastObjectType)
{
    for (auto &import : reExportDecl->GetResolvedImportDeclarations()->Specifiers()) {
        if (import->IsImportNamespaceSpecifier()) {
            auto *local = import->AsImportNamespaceSpecifier()->Local();
            if (local != nullptr && local->Variable() != nullptr) {
                auto *var = local->Variable()->AsLocalVariable();
                lastObjectType->AddProperty<checker::PropertyType::STATIC_FIELD>(var, local->Name());
                var->SetTsType(lastObjectType);
            }
        }
    }
}

void Checker::ImportNamespaceObjectTypeAddReExportType(ir::ResolvedImportDeclaration *importDecl,
                                                       checker::ObjectType *lastObjectType, ir::Identifier *ident,
                                                       std::unordered_set<parser::Program *> *moduleStackCache)
{
    auto *importedProg = Binder()->GetExternalProgram(importDecl);
    const auto &reexportImports = Binder()->ReExportImports()[importedProg];
    for (auto item : reexportImports) {
        auto *reExportType =
            GetImportSpecifierObjectType(item->GetResolvedImportDeclarations(), ident, moduleStackCache);
        if (reExportType->IsTypeError()) {
            continue;
        }
        ES2PANDA_ASSERT(lastObjectType != nullptr);
        lastObjectType->AddReExports(reExportType->AsObjectType());
        AddImportNamespacePropertyToObjectType(item, lastObjectType);
        for (auto node : importDecl->Specifiers()) {
            if (node->IsImportSpecifier()) {
                auto specifier = node->AsImportSpecifier();
                lastObjectType->AddReExportAlias(specifier->Imported()->Name(), specifier->Local()->Name());
            }
        }
    }
}

Type *Checker::GetImportSpecifierObjectType(ir::ResolvedImportDeclaration *importDecl, ir::Identifier *ident,
                                            std::unordered_set<parser::Program *> *moduleStackCache)
{
    parser::Program *program = Binder()->GetExternalProgram(importDecl);
    if (program == nullptr) {
        return GlobalTypeError();
    }
    std::unordered_set<parser::Program *> localCache;
    if (moduleStackCache == nullptr) {
        moduleStackCache = &localCache;
    }
    RecursionPreserver<parser::Program> guard(*moduleStackCache, program);

    if (*guard) {
        LogError(diagnostic::CYCLIC_EXPORT, ident->Start());
        return GlobalTypeError();
    }

    auto const moduleName = program->ModuleName();
    auto const internalName = util::UString(std::string(moduleName)
                                                .append(compiler::Signatures::METHOD_SEPARATOR)
                                                .append(compiler::Signatures::GLOBAL_CLASS),
                                            Allocator())
                                  .View();

    auto *moduleObjectType = Allocator()->New<ObjectType>(Types(), Allocator(), moduleName, internalName, ident,
                                                          checker::ObjectFlags::CLASS);
    moduleObjectType->SetSuperType(GlobalObjectType());

    auto *rootDecl = Allocator()->New<varbinder::ClassDecl>(moduleName);
    varbinder::LocalVariable *rootVar =
        Allocator()->New<varbinder::LocalVariable>(rootDecl, varbinder::VariableFlags::NONE);
    ES2PANDA_ASSERT(rootVar != nullptr);
    rootVar->SetTsType(moduleObjectType);

    ImportNamespaceObjectTypeAddReExportType(importDecl, moduleObjectType, ident, moduleStackCache);
    auto importPath =
        importDecl->ImportInfo().HasSpecifiedDeclPath() ? importDecl->DeclPath() : importDecl->ResolvedSource();
    SetPropertiesForModuleObject(moduleObjectType, importPath, importDecl);
    SetrModuleObjectTsType(ident, moduleObjectType);

    return moduleObjectType;
}

Checker::NamedAccessMeta Checker::FormNamedAccessMetadata(varbinder::Variable const *prop)
{
    CHECK_NOT_NULL(prop);
    const auto *field = prop->Declaration()->Node()->AsClassProperty();
    const auto *owner = field->Parent()->AsClassDefinition();
    auto *fieldId = field->Id();
    CHECK_NOT_NULL(fieldId);
    return {owner->TsType()->AsObjectType(), field->TsType(), fieldId->Name()};
}

ir::CallExpression *Checker::CreateExtensionAccessorCall(Checker *checker, ir::MemberExpression *expr,
                                                         ArenaVector<ir::Expression *> &&args)
{
    ir::Expression *callExpr = nullptr;
    if (expr->Object()->IsNewClassInstanceExpression()) {
        args.insert(args.begin(), expr->Object());
        callExpr =

            checker->ProgramAllocNode<ir::CallExpression>(expr->Property(), std::move(args), nullptr, false, false);
    } else {
        callExpr = checker->ProgramAllocNode<ir::CallExpression>(expr, std::move(args), nullptr, false, false);
    }
    ES2PANDA_ASSERT(callExpr != nullptr);
    callExpr->SetRange(expr->Range());
    return callExpr->AsCallExpression();
}

static VarianceFlag ComposeVariance(VarianceFlag outer, VarianceFlag inner)
{
    if (outer == VarianceFlag::INVARIANT || inner == VarianceFlag::INVARIANT) {
        return VarianceFlag::INVARIANT;
    }
    if (inner == VarianceFlag::COVARIANT) {
        return outer;
    }
    return outer == VarianceFlag::COVARIANT ? VarianceFlag::CONTRAVARIANT : VarianceFlag::COVARIANT;
}

static bool CheckParameterVariance(Checker *checker, ObjectType *owner, TypeParameter *parameter, VarianceFlag variance,
                                   const ir::Expression *source)
{
    auto *declaration = parameter->GetDeclNode();
    if (!declaration->HasAnyModifier(ir::ModifierFlags::IN | ir::ModifierFlags::OUT) ||
        parameter->DoAllowUnsafeVariance()) {
        return true;
    }
    const auto &parameters = owner->TypeArguments();
    if (std::none_of(parameters.begin(), parameters.end(), [parameter](Type *candidate) {
            return candidate->AsTypeParameter()->GetOriginal()->GetDeclNode() ==
                   parameter->GetOriginal()->GetDeclNode();
        })) {
        return true;
    }
    if (variance == VarianceFlag::INVARIANT) {
        checker->LogError(
            diagnostic::VARIANT_PARAM_INVARIAN_USE,
            {declaration->Name()->Name(), declaration->HasAnyModifier(ir::ModifierFlags::OUT) ? " 'out'" : " 'in'"},
            source->Start());
        return false;
    }
    if (variance == VarianceFlag::COVARIANT && !declaration->HasAnyModifier(ir::ModifierFlags::OUT)) {
        checker->LogError(diagnostic::VARIANCE_TPARAM_IN_OUT, {declaration->Name()->Name()}, source->Start());
        return false;
    }
    if (variance == VarianceFlag::CONTRAVARIANT && !declaration->HasAnyModifier(ir::ModifierFlags::IN)) {
        checker->LogError(diagnostic::VARIANCE_TPARAM_OUT_IN, {declaration->Name()->Name()}, source->Start());
        return false;
    }
    return true;
}

static bool CheckVariance(Checker *checker, ObjectType *owner, Type *type, VarianceFlag variance,
                          const ir::Expression *source);

static bool CheckSignatureVariance(Checker *checker, ObjectType *owner, Signature *signature, VarianceFlag variance,
                                   const ir::Expression *source)
{
    bool valid = true;
    auto *function = signature->HasFunction() ? signature->Function() : nullptr;
    if (signature->HasSignatureFlag(SignatureFlags::SETTER)) {
        ES2PANDA_ASSERT(function != nullptr);
        auto *original = function->OriginalNode();
        if (original != nullptr && original->IsClassProperty() &&
            original->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY)) {
            return true;
        }
    }
    auto *returnSource =
        function != nullptr && function->ReturnTypeAnnotation() != nullptr ? function->ReturnTypeAnnotation() : source;
    valid &= CheckVariance(checker, owner, signature->ReturnType(), variance, returnSource);
    if (signature->HasRestParameter()) {
        auto *restSource = function != nullptr ? function->Params().at(signature->Params().size()) : source;
        // TODO: rest inputs currently follow the legacy covariant rule; review their mutability contract.
        valid &= CheckVariance(checker, owner, signature->RestVar()->TsType(), variance, restSource);
    }
    for (auto *parameter : signature->Params()) {
        auto *parameterSource = source;
        if (function != nullptr) {
            auto *node = parameter->Declaration()->AsParameterDecl()->Node()->AsParameterExpression();
            parameterSource = node;
            if (node->TypeAnnotation() != nullptr) {
                parameterSource = node->TypeAnnotation();
            }
        }
        valid &= CheckVariance(checker, owner, parameter->TsType(),
                               ComposeVariance(variance, VarianceFlag::CONTRAVARIANT), parameterSource);
    }
    return valid;
}

static bool CheckFunctionVariance(Checker *checker, ObjectType *owner, FunctionType *type, VarianceFlag variance,
                                  const ir::Expression *source)
{
    if (type->IsArrowType()) {
        return CheckSignatureVariance(checker, owner, type->ArrowSignature(), variance, source);
    }
    bool valid = true;
    for (auto *signature : type->CallSignatures()) {
        valid &= CheckSignatureVariance(checker, owner, signature, variance, source);
    }
    return valid;
}

static bool CheckVariance(Checker *checker, ObjectType *owner, Type *type, VarianceFlag variance,
                          const ir::Expression *source)
{
    checker->Types().CheckType(type);
    if (type->IsTypeParameter()) {
        return CheckParameterVariance(checker, owner, type->AsTypeParameter(), variance, source);
    }
    if (type->IsFunctionType()) {
        return CheckFunctionVariance(checker, owner, type->AsFunctionType(), variance, source);
    }
    bool valid = true;
    if (type->IsObjectType()) {
        auto *object = type->AsObjectType();
        if (object->HasObjectFlag(ObjectFlags::FUNCTIONAL)) {
            return CheckVariance(checker, owner, object->GetFunctionalInterfaceInvokeType(checker), variance, source);
        }
        auto *declaration = object->GetDeclNode();
        auto *parameters = declaration != nullptr && declaration->IsClassDefinition()
                               ? declaration->AsClassDefinition()->TypeParams()
                           : declaration != nullptr && declaration->IsTSInterfaceDeclaration()
                               ? declaration->AsTSInterfaceDeclaration()->TypeParams()
                               : nullptr;
        if (parameters == nullptr) {
            return true;
        }
        const auto &arguments = object->TypeArguments();
        for (size_t i = 0; i < arguments.size(); ++i) {
            auto *parameter = parameters->Params().at(i);
            auto position = parameter->HasAnyModifier(ir::ModifierFlags::IN)    ? VarianceFlag::CONTRAVARIANT
                            : parameter->HasAnyModifier(ir::ModifierFlags::OUT) ? VarianceFlag::COVARIANT
                                                                                : VarianceFlag::INVARIANT;
            valid &= CheckVariance(checker, owner, arguments[i], ComposeVariance(variance, position), source);
        }
    } else if (type->IsArrayType() || type->IsTupleType() || type->IsUnionType() || type->IsNonNullishType() ||
               type->IsReadonlyType() || type->IsAwaitedType() || type->IsReturnTypeUtilityType()) {
        auto nested = type->IsArrayType() || type->IsTupleType() ? VarianceFlag::INVARIANT : variance;
        type->Iterate([&](const Type *child) {
            valid &= CheckVariance(checker, owner, const_cast<Type *>(child), nested, source);
        });
    }
    return valid;
}

void Checker::CheckTypeParameterVariance(ir::ClassDefinition *classDef)
{
    if (classDef->TypeParams() == nullptr) {
        return;
    }

    auto *owner = classDef->TsType()->AsObjectType();
    auto checkVariance = [this, owner](VarianceFlag varianceFlag, ir::Expression *expression, Type *type) {
        return CheckVariance(this, owner, type, varianceFlag, expression);
    };

    for (auto *it : classDef->Body()) {
        if (!it->IsClassProperty() || it->AsClassProperty()->TypeAnnotation() == nullptr) {
            continue;
        }
        // Readonly Fields may have out type parameters, otherwise fields should be invariant type parameters
        checkVariance(it->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY) ? VarianceFlag::COVARIANT
                                                                                         : VarianceFlag::INVARIANT,
                      it->AsClassProperty()->TypeAnnotation(), it->AsClassProperty()->TsType());
    }

    for (auto *it : classDef->Body()) {
        if (!it->IsMethodDefinition() || it->AsMethodDefinition()->IsConstructor()) {
            continue;
        }
        // Methods may have out type parameters as return types, and in type parameters as parameter types，(in)=>out
        checkVariance(VarianceFlag::COVARIANT, it->AsMethodDefinition()->Id(), it->AsMethodDefinition()->TsType());
    }

    if (classDef->Super() != nullptr) {
        checkVariance(VarianceFlag::COVARIANT, classDef->Super(), classDef->Super()->TsType());
    }

    for (auto *implement : classDef->Implements()) {
        checkVariance(VarianceFlag::COVARIANT, implement, implement->Expr()->TsType());
    }
}

void Checker::CheckTypeParameterVariance(ir::TSInterfaceDeclaration *ifaceDecl)
{
    if (ifaceDecl->TypeParams() == nullptr) {
        return;
    }

    auto *owner = ifaceDecl->TsType()->AsObjectType();
    auto checkVariance = [this, owner](ir::Expression *expression, Type *type) {
        return CheckVariance(this, owner, type, VarianceFlag::COVARIANT, expression);
    };

    for (auto *it : ifaceDecl->Body()->Body()) {
        // All interface properties should have been lowered into getters and setters there
        if ((it->IsIdentifier() && it->AsIdentifier()->IsErrorPlaceHolder()) || it->IsOverloadDeclaration()) {
            continue;
        }

        ES2PANDA_ASSERT(it->IsMethodDefinition());

        // Methods may have out type parameters as return types, and in type parameters as parameter types，(in)=>out
        checkVariance(it->AsMethodDefinition()->Id(), it->AsMethodDefinition()->TsType());
    }

    for (auto *implement : ifaceDecl->Extends()) {
        checkVariance(implement, implement->Expr()->TsType());
    }
}

checker::FunctionType *Checker::IntersectSignatureSets(const checker::FunctionType *left,
                                                       const checker::FunctionType *right)
{
    auto sameSig = [this](checker::Signature *leftSig, checker::Signature *rightSig) {
        auto relation = Relation();
        auto mask = ~(checker::SignatureFlags::FINAL | checker::SignatureFlags::ABSTRACT);
        if ((leftSig->Flags() & mask) != (rightSig->Flags() & mask)) {
            return false;
        }
        return checker::SignatureIsIdenticalTo(relation, rightSig, leftSig);
    };

    if (left->CallSignatures().size() > right->CallSignatures().size()) {
        std::swap(left, right);
    }

    ArenaVector<checker::Signature *> intersection {Allocator()->Adapter()};

    for (const auto sig : left->CallSignatures()) {
        auto found = right->FindSpecificSignature(
            [sig, &sameSig](checker::Signature *otherSig) { return sameSig(sig, otherSig); });
        if (found != nullptr) {
            intersection.push_back(found);
        }
    }

    return Allocator()->New<FunctionType>(Types(), left->Name(), std::move(intersection));
}

}  // namespace ark::es2panda::checker
