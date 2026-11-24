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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/checkerContext.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/objectMembers.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/reExportDeclaration.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/module/importDefaultSpecifier.h"
#include "ir/module/importNamespaceSpecifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"

#include <map>
#include <set>
#include <utility>

namespace ark::es2panda::checker {

static std::vector<util::StringView> FindPropNameForNamespaceImport(Checker *checker,
                                                                    const util::StringView &originalName,
                                                                    const util::StringView &importPath);
static Type *ResolveReferencedType(Checker *checker, varbinder::LocalVariable *refVar, const ir::Expression *name);
static varbinder::Variable *FindVariableInGlobal(
    Checker *checker, const ir::Identifier *identifier,
    const varbinder::ResolveBindingOptions options = varbinder::ResolveBindingOptions::ALL);
static void ImportNamespaceObjectTypeAddReExportType(Checker *checker, ir::ResolvedImportDeclaration *importDecl,
                                                     checker::ObjectType *lastObjectType, ir::Identifier *ident,
                                                     std::unordered_set<parser::Program *> *moduleStackCache = nullptr);

varbinder::Variable *Checker::FindVariableInFunctionScope(const util::StringView name,
                                                          const varbinder::ResolveBindingOptions options)
{
    return Scope() != nullptr ? Scope()->FindInFunctionScope(name, options).variable : nullptr;
}

static std::pair<varbinder::Variable *, const ObjectType *> FindVariableInClassOrEnclosing(Checker *checker,
                                                                                           const util::StringView name,
                                                                                           const ObjectType *classType)
{
    // For Annotation, it doesnot have containing class, so classType will be nullptr.
    if (classType == nullptr) {
        return {nullptr, nullptr};
    }
    const auto searchFlags = PropertySearchFlags::SEARCH_ALL | PropertySearchFlags::SEARCH_IN_BASE |
                             PropertySearchFlags::SEARCH_IN_INTERFACES |
                             PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *resolved = classType->GetProperty(checker, name, searchFlags);
    while (classType->EnclosingType() != nullptr && resolved == nullptr) {
        classType = classType->EnclosingType();
        resolved = classType->GetProperty(checker, name, searchFlags);
    }

    return {resolved, classType};
}

static const ObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property)
{
    if (!Checker::IsVariableStatic(property)) {
        return nullptr;
    }

    if (property->TsType() != nullptr && property->TsType()->IsMethodType()) {
        auto *funcType = property->TsType()->AsMethodType();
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

static varbinder::Variable *FindVariableInGlobal(Checker *checker, const ir::Identifier *const identifier,
                                                 const varbinder::ResolveBindingOptions options)
{
    return checker->Scope() != nullptr ? checker->Scope()->FindInGlobal(identifier->Name(), options).variable : nullptr;
}

bool Checker::IsVariableStatic(const varbinder::Variable *var)
{
    CHECK_NOT_NULL(var);
    if (var->HasFlag(varbinder::VariableFlags::METHOD) && var->TsType() != nullptr) {
        return var->TsType()->IsMethodType() && !var->TsType()->AsMethodType()->CallSignatures().empty() &&
               std::all_of(var->TsType()->AsMethodType()->CallSignatures().begin(),
                           var->TsType()->AsMethodType()->CallSignatures().end(),
                           [](auto *signature) { return signature->HasSignatureFlag(SignatureFlags::STATIC); });
    }
    return var->HasFlag(varbinder::VariableFlags::STATIC);
}

bool Checker::IsVariableGetterSetter(const varbinder::Variable *var)
{
    return var != nullptr && var->TsType() != nullptr && var->TsType()->IsMethodType() &&
           var->TsType()->AsMethodType()->IsAccessor();
}

bool Checker::IsVariableGetterSetterClassProperty(const varbinder::Variable *var)
{
    if (var == nullptr) {
        return false;
    }
    auto isProperty = [](varbinder::Decl const *declaration) {
        auto *node = declaration == nullptr ? nullptr : declaration->Node();
        return node != nullptr && node->IsClassProperty() && node->HasAnyModifier(ir::ModifierFlags::GETTER_SETTER);
    };
    if (var->Declaration() != nullptr) {
        return isProperty(var->Declaration());
    }
    if (!IsVariableGetterSetter(var)) {
        return false;
    }
    auto const &signatures = var->TsType()->AsMethodType()->CallSignatures();
    return !signatures.empty() && std::all_of(signatures.begin(), signatures.end(), [&](auto *signature) {
        return signature->OwnerVar() != nullptr && isProperty(signature->OwnerVar()->Declaration());
    });
}

bool Checker::IsVariableOverloadDeclaration(const varbinder::Variable *var)
{
    return var != nullptr && var->Declaration() != nullptr && var->Declaration()->Node() != nullptr &&
           var->Declaration()->Node()->IsOverloadDeclaration();
}

bool Checker::IsVariableExtensionAccessor(const varbinder::Variable *var)
{
    return var != nullptr && var->TsType() != nullptr && var->TsType()->IsMethodType() &&
           var->TsType()->AsMethodType()->IsExtensionAccessorType();
}

static void LogUnresolvedReferenceError(Checker *checker, ir::Identifier *const ident)
{
    if (!ident->IsErrorPlaceHolder()) {
        checker->LogError(diagnostic::UNRESOLVED_REF, {ident->Name()}, ident->Start());
    }
}

static void ThrowErrorWithSpecificCategoryName(Checker *checker, const diagnostic::DiagnosticKind &errMsg,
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

static void NotResolvedError(Checker *checker, ir::Identifier *const ident, const varbinder::Variable *classVar,
                             const ObjectType *classType)
{
    if (classVar == nullptr || (classVar->TsType() != nullptr && classVar->TsType()->IsTypeError())) {
        if (ident->Name() == compiler::Signatures::DELETE) {
            checker->LogError(diagnostic::TYPES_CANNOT_BE_MODIFIED_AT_RUNTIME, {ident->Name()}, ident->Start());
            return;
        }

        LogUnresolvedReferenceError(checker, ident);
        return;
    }

    if (checker->IsVariableStatic(classVar)) {
        const auto *declaringType =
            classVar->IsLocalVariable() ? GetStaticPropertyDeclType(classVar->AsLocalVariable()) : nullptr;
        checker->LogError(diagnostic::STATIC_PROP_INVALID_CTX,
                          {ident->Name(), declaringType != nullptr ? declaringType : classType}, ident->Start());
    } else {
        if (checker->Analyzer().HasStatus(CheckerStatus::IN_STATIC_CONTEXT)) {
            LogUnresolvedReferenceError(checker, ident);
            return;
        }
        checker->LogError(diagnostic::PROP_ACCESS_WITHOUT_THIS, {ident->Name()}, ident->Start());
    }
}

static varbinder::Variable *ExtraCheckForResolvedError(Checker *checker, ir::Identifier *const ident)
{
    const auto [class_var, class_type] =
        FindVariableInClassOrEnclosing(checker, ident->Name(), checker->Analyzer().State().ContainingClass());
    auto *parentClass = checker->FindAncestorGivenByType(ident, ir::AstNodeType::CLASS_DEFINITION);
    if (parentClass != nullptr && parentClass->AsClassDefinition()->IsLocal()) {
        if (parentClass != class_type->GetDeclNode()) {
            checker->LogError(diagnostic::PROPERTY_CAPTURE,
                              {ident->Name(), class_type->Name(), parentClass->AsClassDefinition()->Ident()->Name()},
                              ident->Start());
        }
    }
    NotResolvedError(checker, ident, class_var, class_type);
    return nullptr;
}

static void SaveCapturedVariable(Checker *checker, varbinder::Variable *const var, ir::Identifier *ident)
{
    const auto &pos = ident->Start();

    if (!checker->Analyzer().HasStatus(CheckerStatus::IN_LAMBDA)) {
        return;
    }

    if (var->HasFlag(varbinder::VariableFlags::PROPERTY)) {
        checker->Analyzer().State().AddCapturedVar(var, pos);
        return;
    }

    if ((!var->HasFlag(varbinder::VariableFlags::LOCAL) && !var->HasFlag(varbinder::VariableFlags::METHOD)) ||
        checker->Analyzer().State().ContainingLambda()->IsVarFromSubscope(var)) {
        return;
    }

    const auto *scopeIter = checker->Scope();
    while (scopeIter != var->GetScope()) {
        if (scopeIter->IsFunctionScope()) {
            checker->Analyzer().State().AddCapturedVar(var, pos);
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
                return PropertySearchFlags::SEARCH_ALL | PropertySearchFlags::IS_GETTER;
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
        case ir::AstNodeType::UPDATE_EXPRESSION: {
            return PropertySearchFlags::SEARCH_FIELD | GETTER_FLAGS | SETTER_FLAGS;
        }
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

static Type *GetIdentifierReferenceType(Checker *checker, ir::Identifier *ident)
{
    auto *variable = ident->Variable();
    if (variable->TsType() == nullptr) {
        auto *type = checker->GetTypeOfVariable(variable);
        if (variable->TsType() == nullptr) {
            return type;
        }
    }
    auto *bindingType = variable->TsType();
    if (!bindingType->IsMethodType() ||
        (!HasOrdinaryAccessor(bindingType->AsMethodType(), AccessorKind::GETTER) &&
         !HasOrdinaryAccessor(bindingType->AsMethodType(), AccessorKind::SETTER))) {
        return checker->GetTypeOfVariable(variable);
    }
    auto flags = GetInitialSearchFlags(ident);
    auto *method = ident->Variable()->TsType()->AsMethodType();
    Signature const *getter = nullptr;
    Signature const *setter = nullptr;
    if ((flags & PropertySearchFlags::IS_GETTER) != 0) {
        getter = ResolveOrdinaryGetter(checker, method, ident->Start());
        if (getter == nullptr && !HasOrdinaryAccessor(method, AccessorKind::GETTER)) {
            checker->LogError(diagnostic::READ_FROM_WRITEONLY_PROP, {}, ident->Start());
        }
    }
    if (getter != nullptr) {
        ident->SetTsType(getter->ReturnType());
    }
    if ((flags & PropertySearchFlags::IS_SETTER) != 0) {
        auto *parent = ident->Parent();
        auto *value = parent->IsAssignmentExpression() &&
                              parent->AsAssignmentExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION
                          ? parent->AsAssignmentExpression()->Right()
                          : ident;
        setter = ResolveOrdinarySetter(checker, method, value, parent->AsExpression());
        if (setter == nullptr && !HasOrdinaryAccessor(method, AccessorKind::SETTER)) {
            checker->LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, ident->Start());
        }
    }
    if (getter != nullptr && setter != nullptr && setter->Params().size() == 1U &&
        !checker->Relation()->IsAssignableTo(getter->ReturnType(), setter->Params()[0]->TsType())) {
        checker->LogError(diagnostic::INVALID_ASSIGNMNENT_2,
                          {getter->ReturnType(), setter->Params()[0]->TsType()}, ident->Start());
    }
    ident->SetAccessors(checker->Allocator()->New<AccessorResolution>(getter, setter));
    if (getter != nullptr) {
        return getter->ReturnType();
    }
    return setter != nullptr && setter->Params().size() == 1U ? setter->Params()[0]->TsType() : checker->GlobalTypeError();
}

Type *Checker::ResolveIdentifier(ir::Identifier *ident)
{
    auto *resolved = ident->Variable();
    if (resolved != nullptr && !resolved->HasFlag(varbinder::VariableFlags::LOCAL)) {
        SaveCapturedVariable(this, resolved, ident);
        return GetIdentifierReferenceType(this, ident);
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
        resolved = FindVariableInGlobal(this, ident, options);
    }

    if (resolved == nullptr) {
        resolved = ExtraCheckForResolvedError(this, ident);
        if (resolved == nullptr) {
            return ident->SetTsType(GlobalTypeError());
        }
        ident->SetVariable(resolved);
        return GetTypeOfVariable(resolved);
    }

    ident->SetVariable(resolved);

    ValidateResolvedIdentifier(ident);

    ValidatePropertyAccess(resolved, Analyzer().State().ContainingClass(), ident);
    SaveCapturedVariable(this, resolved, ident);

    return GetIdentifierReferenceType(this, ident);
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

    auto flags = signature->Flags();
    flags |= SignatureFlags::INFERRED_RETURN_TYPE;
    containingFunc->SetSignature(signature->WithReturnType(funcReturnType)->WithFlags(flags));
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

static checker::Type *CheckArrayElements(Checker *checker, ir::ArrayExpression *init)
{
    std::vector<checker::Type *> elementTypes;
    for (auto *elementNode : init->AsArrayExpression()->Elements()) {
        Type *elementType = checker->Analyzer().CheckNode(elementNode);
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
            elementType = checker->GetElementTypeOfSpreadType(elementType);
        }

        elementTypes.emplace_back(elementType);
    }

    if (elementTypes.empty()) {
        if (init->PreferredType() != nullptr) {
            return init->PreferredType();
        }
        checker->LogError(diagnostic::UNRESOLVABLE_ARRAY, {}, init->Start());
        return checker->GetGlobalTypesHolder()->GlobalTypeError();
    }
    for (auto *&elementType : elementTypes) {
        elementType = checker->WidenStringLiterals(elementType);
    }

    auto const allNumericLiterals =
        std::all_of(init->AsArrayExpression()->Elements().begin(), init->AsArrayExpression()->Elements().end(),
                    [](ir::Expression *elementNode) { return elementNode->IsNumberLiteral(); });
    auto const elementType = allNumericLiterals
                                 ? GetElementTypeFromNumericLiterals(checker, init->AsArrayExpression()->Elements())
                                 : checker::CreateUnionType(checker, std::move(elementTypes));

    return checker->CreateResizableArrayType(elementType);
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

    if (left->TsType() == nullptr || !left->TsType()->IsArrowType()) {
        return;
    }

    ArenaVector<ir::Expression *> lambdaParams = right->AsArrowFunctionExpression()->Function()->Params();
    Signature const *sig = left->TsType()->AsArrowType()->ArrowSignature();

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

static checker::Type *PreferredObjectTypeFromAnnotation(checker::Type *annotationType)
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
bool Checker::SetPreferredTypeForExpression(ir::Expression *expr, ir::Expression *init, checker::Type *annotationType)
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

    if (annotationType != nullptr && init->IsArrowFunctionExpression()) {
        // Context comes from the resolved application, including alias substitutions.
        // Walking its declaration syntax loses applied arguments and leaks the
        // alias's original parameters into the lambda signature.
        init->SetPreferredType(annotationType);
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
            annotationType = CheckArrayElements(this, init->AsArrayExpression());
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
                checker::Signature const *sig = checker::ComposeSignature(this, lambda, sigInfo, returnType, bindingVar);
                ES2PANDA_ASSERT(sig != nullptr);

                annotationType = CreateArrowType(sig);
            }
        }
        if (bindingVar != nullptr) {
            bindingVar->SetTsType(annotationType);
        }
    }
    return SetPreferredTypeForExpression(ident, init, annotationType);
}

static void CheckEnumType(Checker *checker, ir::Expression *init, checker::Type *initType,
                          const util::StringView &varName)
{
    if (initType->IsObjectType() && initType->AsObjectType()->HasObjectFlag(ObjectFlags::ENUM) &&
        !init->IsMemberExpression()) {
        checker->LogError(diagnostic::TYPE_MISMATCH_ENUM, {initType->AsObjectType()->Name(), varName}, init->Start());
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
    if (!checker->Relation()->IsSubtypeOf(spreadTypeArgs[0], typeArguments[0])) {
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
    if (!checker->Relation()->IsSubtypeOf(keyType, typeArguments[0])) {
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

    if (typeAnnotation == nullptr && initType->IsArrowType()) {
        annotationType = initType;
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
        CheckEnumType(this, init, initType, ident->Name());

        // NOTE: need to be done by smart casts
        auto needWidening = !IsOmitConstInit(flags) && typeAnnotation == nullptr && NeedWidening(init);
        bindingVar->SetTsType(needWidening ? WidenStringLiterals(initType) : initType);
    }

    return FixOptionalVariableType(bindingVar, flags);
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
        // Array cloning may return its interned mutable type. Qualification
        // must construct a separate view instead of changing published facts.
        sourceType = checker->GetReadonlyType(sourceType);
    }

    if (targetType->IsReadonlyArrayType() && !sourceType->IsReadonlyArrayType()) {
        return targetType;
    }
    return sourceType;
}

checker::Type *Checker::ResolveLegacySmartType(checker::Type *sourceType, checker::Type *targetType)
{
    // This legacy consumer needs materialized source views. Structural unions no
    // longer freeze a reduced snapshot, including readonly-dominated alternatives.
    sourceType = GetNormalizedType(sourceType);
    targetType = GetNormalizedType(targetType);
    //  For left-hand variable of primitive type leave it as is.
    ES2PANDA_ASSERT(!targetType->IsPrimitiveType() && !sourceType->IsPrimitiveType());

    //  For left-hand invalid variable set smart type to right-hand type.
    if (targetType->IsTypeError() || targetType->IsWildcardType()) {
        return sourceType;
    }

    //  For type parameter, null or undefined source type return it as is.
    if (sourceType->IsTypeParameter() || Relation()->IsNullishOnly(sourceType)) {
        return sourceType;
    }

    // General case - return more specific subtype
    if (Relation()->IsSubtypeOf(sourceType, targetType)) {
        return MaybeReadonlyType(this, sourceType, targetType);
    }

    // LEGACY assignment-flow selection: the stored value has undergone the
    // accepted assignment conversion. For Int -> Long | undefined, retaining
    // Int is false and retaining the full union loses the established Long fact.
    // Select only a unique accepted conversion destination; this is not an
    // intersection or a proof that the original source was already its subtype.
    if (targetType->IsUnionType() &&
        Relation()->GetAssignmentResult(sourceType, targetType) == AssignmentResult::ACCEPTED) {
        Type *convertedType = nullptr;
        for (auto *member : targetType->AsUnionType()->ConstituentTypes()) {
            if (Relation()->GetAssignmentResult(sourceType, member) == AssignmentResult::ACCEPTED) {
                if (convertedType != nullptr) {
                    return targetType;
                }
                convertedType = member;
            }
        }
        if (convertedType != nullptr) {
            return MaybeReadonlyType(this, convertedType, targetType);
        }
    }
    return targetType;
}

// Equality against nil singletons has an exact partition. Truthiness is handled
// separately from its actual predicate: falsity also includes non-nil values.
static std::pair<Type *, Type *> NarrowByNullishEquality(Checker *checker, Type *source, Type *tested)
{
    return {CreateIntersectionType(checker, {source, tested}), CreateDifferenceType(checker, source, tested)};
}

// A runtime test checks value membership. Preserve any readonly access
// restriction of the source when adding the tested membership.
static bool HasReadonlyAccess(Type const *type, std::set<Type const *> &visited)
{
    if (type == nullptr) {
        return true;
    }
    if (type->HasTypeFlag(TypeFlag::READONLY) || type->IsReadonlyType()) {
        return true;
    }
    if (!visited.insert(type).second) {
        return false;
    }
    if (type->IsTypeAliasType()) {
        return HasReadonlyAccess(type->AsTypeAliasType()->GetTargetType(), visited);
    }
    if (type->IsTypeParameter()) {
        return HasReadonlyAccess(type->AsTypeParameter()->GetConstraintType(), visited);
    }
    if (type->IsWildcardType()) {
        return HasReadonlyAccess(type->AsWildcardType()->GetUnderlying(), visited);
    }
    if (type->IsDifferenceType()) {
        return HasReadonlyAccess(type->AsDifferenceType()->Minuend(), visited);
    }
    if (type->IsAwaitedType()) {
        bool readonly = false;
        VisitAwaitedConstituents(type->Domain(), type, [&](auto *member) {
            readonly = readonly || HasReadonlyAccess(member, visited);
        });
        return readonly;
    }
    if (!type->IsUnionType() && !type->IsIntersectionType()) {
        return false;
    }
    auto const &members = type->IsUnionType() ? type->AsUnionType()->ConstituentTypes()
                                              : type->AsIntersectionType()->ConstituentTypes();
    return std::any_of(members.begin(), members.end(),
                       [&](auto *member) { return HasReadonlyAccess(member, visited); });
}

// Every value of these types passes its own runtime test. The predicate can
// also accept additional values after erasure. Subtract the written type on
// failure only when this inclusion is known. In particular an upper bound on
// the values accepted by the predicate cannot justify a negative refinement.
static bool CanExcludeFailedInstanceofTarget(Type const *type, std::set<Type const *> &active)
{
    if (type == nullptr || !active.insert(type).second) {
        return false;
    }
    bool result;
    if (type->IsTypeAliasType()) {
        result = CanExcludeFailedInstanceofTarget(type->AsTypeAliasType()->GetTargetType(), active);
    } else if (type->IsUnionType()) {
        auto const &members = type->AsUnionType()->ConstituentTypes();
        result = std::all_of(members.begin(), members.end(), [&](auto *member) {
            return CanExcludeFailedInstanceofTarget(member, active);
        });
    } else {
        result = type->IsObjectType() || type->IsArrayType() || type->IsTupleType() || type->IsNullType() ||
                 type->IsUndefinedType() || type->IsVoidType() || type->IsNeverType() || type->IsAnyType();
    }
    active.erase(type);
    return result;
}

static std::pair<Type *, Type *> NarrowByInstanceof(Checker *checker, Type *source, Type *target)
{
    std::set<Type const *> visited;
    bool const canExclude = CanExcludeFailedInstanceofTarget(target, visited);
    source = checker->GetNormalizedType(source);
    std::vector<Type *> alternatives {source};
    if (source->IsUnionType()) {
        auto const &parts = source->AsUnionType()->ConstituentTypes();
        alternatives.assign(parts.begin(), parts.end());
    }
    auto *relation = checker->Relation();
    auto *never = checker->GlobalNeverType();
    std::vector<Type *> matched;
    std::vector<Type *> unmatched;
    for (auto *alternative : alternatives) {
        if (!relation->IsIntersectionSubtypeOf(alternative, target, never)) {
            visited.clear();
            auto *tested = HasReadonlyAccess(alternative, visited) ? checker->GetReadonlyType(target) : target;
            matched.push_back(checker->GetNormalizedType(CreateIntersectionType(checker, {alternative, tested})));
        }
        if (canExclude && !relation->IsSubtypeOf(alternative, target)) {
            unmatched.push_back(alternative);
        }
    }
    // Keep the full successful membership. On failure, subtract only whole
    // alternatives that the test always accepts. A remaining alternative is
    // an upper bound on that edge and retains its declaration's generic shape.
    // Body checking still checks unreachable branches for diagnostics. Use
    // the target in an empty success branch, preserving access restrictions.
    if (matched.empty()) {
        visited.clear();
        matched.push_back(HasReadonlyAccess(source, visited) ? checker->GetReadonlyType(target) : target);
    }
    auto *yes = checker->GetNormalizedType(CreateUnionType(checker, std::move(matched)));
    auto *no = unmatched.empty() ? nullptr : checker->GetNormalizedType(CreateUnionType(checker, std::move(unmatched)));
    return {yes, no};
}

// A missing fact means no additional constraint, not the empty type. Combining
// predicates follows their evaluation tree, without shared last-operator state.
using ConditionFacts = std::map<varbinder::Variable const *, std::pair<Type *, Type *>>;

static Type *MeetConditionFacts(Checker *checker, Type *left, Type *right)
{
    if (left == right || left == nullptr || right == nullptr) {
        return left == nullptr ? right : left;
    }
    return checker->GetNormalizedType(CreateIntersectionType(checker, {left, right}));
}

static Type *JoinConditionFacts(Checker *checker, Type *left, Type *right)
{
    return left == nullptr || right == nullptr ? nullptr : CreateUnionType(checker, {left, right});
}

static ConditionFacts ComputeConditionFacts(Checker *checker, ir::Expression *expression,
                                            AssignedVariables const &changed)
{
    if (expression->IsUnaryExpression()) {
        auto *unary = expression->AsUnaryExpression();
        if (unary->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            auto facts = ComputeConditionFacts(checker, unary->Argument(), changed);
            for (auto &entry : facts) {
                std::swap(entry.second.first, entry.second.second);
            }
            return facts;
        }
        return {};
    }
    auto *identifier = expression->IsIdentifier() ? expression->AsIdentifier() : nullptr;
    Type *tested = nullptr;
    auto operation = lexer::TokenType::EOS;
    if (expression->IsBinaryExpression()) {
        auto *binary = expression->AsBinaryExpression();
        operation = binary->OperatorType();
        if (operation == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ||
            operation == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
            auto left = ComputeConditionFacts(checker, binary->Left(), changed);
            auto right = ComputeConditionFacts(checker, binary->Right(), changed);
            for (auto const &entry : right) {
                left.try_emplace(entry.first, nullptr, nullptr);
            }
            for (auto &[variable, paths] : left) {
                auto found = right.find(variable);
                auto rhs = found == right.end() ? std::pair<Type *, Type *> {nullptr, nullptr} : found->second;
                auto [yes, no] = paths;
                if (operation == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
                    paths = {MeetConditionFacts(checker, yes, rhs.first),
                             JoinConditionFacts(checker, no, MeetConditionFacts(checker, yes, rhs.second))};
                } else {
                    paths = {JoinConditionFacts(checker, yes, MeetConditionFacts(checker, no, rhs.first)),
                             MeetConditionFacts(checker, no, rhs.second)};
                }
            }
            return left;
        }
        if (operation == lexer::TokenType::KEYW_INSTANCEOF) {
            identifier = binary->Left()->IsIdentifier() ? binary->Left()->AsIdentifier() : nullptr;
            tested = binary->Right()->TsType();
        } else if (operation == lexer::TokenType::PUNCTUATOR_EQUAL ||
                   operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                   operation == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                   operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
            auto *value = binary->Left();
            auto *literal = binary->Right();
            if (!value->IsIdentifier()) {
                std::swap(value, literal);
            }
            if (value->IsIdentifier() && literal->IsLiteral() && literal->TsType() != nullptr &&
                checker->Relation()->IsNullishOnly(literal->TsType())) {
                identifier = value->AsIdentifier();
                bool strict = operation == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                              operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
                tested = strict ? literal->TsType() : checker->GlobalUnionUndefinedNull();
            }
        }
    }
    if (identifier == nullptr || identifier->TsType() == nullptr || identifier->TsType()->IsTypeError() ||
        (expression->IsBinaryExpression() && (tested == nullptr || tested->IsTypeError()))) {
        return {};
    }
    auto *variable = identifier->Variable();
    if (variable == nullptr || changed.count(variable) != 0 || variable->TsType() == nullptr ||
        variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) || variable->TsType()->IsMethodType()) {
        return {};
    }
    auto *scope = variable->GetScope();
    if (scope != nullptr &&
        (scope->IsGlobalScope() || (scope->Parent() != nullptr && scope->Parent()->IsGlobalScope()))) {
        return {};
    }
    auto *source = identifier->TsType();
    if (source->IsPrimitiveType()) {
        return {};  // Internal unboxed lowering operands carry no nil membership.
    }
    std::pair<Type *, Type *> paths;
    if (tested == nullptr) {
        // False truthiness also admits zero, NaN, false and empty String.
        paths = {checker->GetNonNullishType(source), nullptr};
    } else if (operation == lexer::TokenType::KEYW_INSTANCEOF) {
        paths = NarrowByInstanceof(checker, source, tested);
    } else {
        paths = NarrowByNullishEquality(checker, source, tested);
    }
    if (operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
        operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
        std::swap(paths.first, paths.second);
    }
    return {{variable, paths}};
}

SmartCastTypes CheckerContext::AnalyzeCondition(ir::Expression *expression)
{
    // A fact observed before a write is not a fact about the binding after it.
    // Conservatively discard facts for bindings written anywhere in this condition
    // until flow tracks value versions. Captured mutable bindings are excluded too.
    auto facts = ComputeConditionFacts(parent_, expression, GetReassignedVariablesInNode(expression));
    SmartCastTestArray result;
    for (auto const &[variable, paths] : facts) {
        if (paths.first != nullptr || paths.second != nullptr) {
            result.emplace_back(variable, paths.first, paths.second);
        }
    }
    return result.empty() ? std::nullopt : std::make_optional(std::move(result));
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

static bool CheckMinimumTypeArgsPresent(Checker *checker, const ir::TSTypeAliasDeclaration *typeAliasNode,
                                        const ir::TSTypeParameterInstantiation *typeParams)
{
    size_t minNumberOfTypeParams =
        std::count_if(typeAliasNode->TypeParams()->Params().begin(), typeAliasNode->TypeParams()->Params().end(),
                      [](const ir::TSTypeParameter *param) { return param->DefaultType() == nullptr; });
    if (minNumberOfTypeParams > typeParams->Params().size() ||
        typeParams->Params().size() > typeAliasNode->TypeParams()->Params().size()) {
        checker->LogError(diagnostic::EXPECTED_TYPE_ARGUMENTS, {minNumberOfTypeParams, typeParams->Params().size()},
                          typeParams->Start());
        return true;
    }

    return false;
}

static ir::TypeNode *ResolveTypeNodeForTypeArg(const ir::TSTypeAliasDeclaration *typeAliasNode,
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
        if (CheckMinimumTypeArgsPresent(this, typeAliasNode, typeParams)) {
            return GlobalTypeError();
        }
    }

    Type *const aliasType = GetReferencedTypeBase(name);
    ConstraintCheckScope constraintChecks(this);
    auto substitution = Substitution {};
    auto *parameters = Allocator()->New<ArenaVector<Type *>>(Allocator()->Adapter());
    std::vector<lexer::SourcePosition> positions;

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

            parameters->push_back(typeAliasType);
            positions.push_back(typeNode->Start());
        }
    }

    // Validate dependent bounds with the complete substitution, after construction.
    auto *result = aliasType->Substitute(Relation(), &substitution);
    PendingConstraintCheckRecords().push_back(
        {parameters, std::move(substitution), name->Start(), std::move(positions)});
    constraintChecks.TryCheckConstraints();
    return result;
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
    if (!funcType->IsTypeError()) {
        funcType->SetVariable(var);
    }
    var->SetTsType(funcType);
    method->SetTsType(funcType);
}

template <checker::PropertyType TYPE>
static void BindingsModuleObjectAddProperty(Checker *checker, checker::ObjectType *moduleObjType,
                                            ir::ResolvedImportDeclaration *importDecl,
                                            const varbinder::Scope::VariableMap &bindings,
                                            const util::StringView &importPath)
{
    ES2PANDA_ASSERT_POS(importDecl != nullptr, checker->GetPositionForDiagnostic());
    for (auto [_, var] : bindings) {
        (void)_;
        auto [foundInSpecifiers, aliasedName] = FindSpecifierForModuleObject(importDecl, var);
        auto node = var->AsLocalVariable()->Declaration()->Node();
        auto isReExportDefault = ir::IsDefaultExported(node) && !importDecl->Specifiers().empty() &&
                                 !importDecl->Specifiers()[0]->IsImportNamespaceSpecifier();
        if ((ir::IsExported(node) || ir::HasExportAlias(node) || isReExportDefault) && foundInSpecifiers) {
            if (node->IsMethodDefinition()) {
                BuildExportedFunctionSignature(checker, var);
            }

            if (!aliasedName.Empty()) {
                moduleObjType->AddReExportAlias(var->Declaration()->Name(), aliasedName);
            }
            auto propNames = FindPropNameForNamespaceImport(checker, var->AsLocalVariable()->Name(), importPath);
            for (auto &propName : propNames) {
                ObjectMemberQuery(checker).Insert(moduleObjType, TYPE, var->AsLocalVariable(), propName);
            }
        }
    }
}

static std::vector<util::StringView> FindPropNameForNamespaceImport(Checker *checker,
                                                                    const util::StringView &originalName,
                                                                    const util::StringView &importPath)
{
    std::vector<util::StringView> results;
    const auto &exportAliases = checker->Binder()->GetSelectiveExportAliasMultimap();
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

static void SetPropertiesForModuleObject(Checker *checker, parser::Program *currentProgram,
                                         checker::ObjectType *moduleObjType, const util::StringView &importPath,
                                         ir::ResolvedImportDeclaration *importDecl)
{
    parser::Program *program = checker->Binder()->GetExternalProgram(importDecl);
    // Check imported properties before assigning them to module object
    ES2PANDA_ASSERT_POS(program != nullptr, checker->GetPositionForDiagnostic());
    if (!program->IsASTChecked()) {
        // NOTE: helps to avoid endless loop in case of recursive imports that uses all bindings
        varbinder::RecordTableContext recordTableCtx(checker->Binder(), program);
        // If external program import current program, the checker status should not contain external
        checker::SavedCheckerContext savedContext(checker, checker->Analyzer().State().Status(),
                                                  checker->Analyzer().State().ContainingClass());
        if (!checker->Binder()->GetGlobalRecordTable()->IsExternal()) {
            // NOTE(dkofanov): Looks like dead code.
            checker->Analyzer().RemoveStatus(CheckerStatus::IN_EXTERNAL);
        }
        auto *savedProgram = currentProgram;
        auto topScopeCtx = varbinder::TopScopeContext(checker->Binder(), program->GlobalScope());
        checker->Binder()->SetProgram(program);
        program->SetASTChecked();
        checker->Analyzer().CheckNode(program->Ast());
        checker->Binder()->SetProgram(savedProgram);
    }

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_FIELD>(
        checker, moduleObjType, importDecl, program->GlobalClassScope()->StaticFieldScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_METHOD>(
        checker, moduleObjType, importDecl, program->GlobalClassScope()->StaticMethodScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        checker, moduleObjType, importDecl, program->GlobalClassScope()->StaticDeclScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        checker, moduleObjType, importDecl, program->GlobalClassScope()->InstanceDeclScope()->Bindings(), importPath);

    BindingsModuleObjectAddProperty<checker::PropertyType::STATIC_DECL>(
        checker, moduleObjType, importDecl, program->GlobalClassScope()->TypeAliasScope()->Bindings(), importPath);
}

static void SetrModuleObjectTsType(Checker *checker, ir::Identifier *local, checker::ObjectType *moduleObjType)
{
    auto *binder = static_cast<varbinder::Binder *>(checker->Binder());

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

    return name->SetTsType(ResolveReferencedType(this, var->AsLocalVariable(), name));
}

static Type *ResolveReferencedType(Checker *checker, varbinder::LocalVariable *refVar, const ir::Expression *name)
{
    switch (refVar->Declaration()->Node()->Type()) {
        case ir::AstNodeType::TS_INTERFACE_DECLARATION:
            return checker->GetTypeFromInterfaceReference(refVar);
        case ir::AstNodeType::TS_ENUM_DECLARATION:
            return checker->GlobalTypeError();
        case ir::AstNodeType::CLASS_DECLARATION:
        case ir::AstNodeType::STRUCT_DECLARATION:
        case ir::AstNodeType::CLASS_DEFINITION:
            if (refVar->Declaration()->Node()->IsClassDefinition() &&
                refVar->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed()) {
                checker->LogError(diagnostic::NAMESPACE_AS_TYPE, {refVar->Name()}, name->Start());
                return checker->GlobalTypeError();
            }
            return checker->GetTypeFromClassReference(refVar);
        case ir::AstNodeType::TS_TYPE_PARAMETER:
            return checker->GetTypeFromTypeParameterReference(refVar, name->Start());
        case ir::AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            return checker->GetTypeFromTypeAliasReference(refVar);
        case ir::AstNodeType::ANNOTATION_DECLARATION:
            checker->LogError(diagnostic::ANNOTATION_AS_TYPE, {}, name->Start());
            return checker->GlobalTypeError();

        default:
            ES2PANDA_UNREACHABLE_POS(checker->GetPositionForDiagnostic());
    }
}

template <class T>
static T *GetArrayElementType(Checker const *checker, T *type)
{
    ES2PANDA_ASSERT(type != nullptr);
    if (type->IsTypeError()) {
        return checker->GlobalTypeError();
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

Type *Checker::GetElementTypeOfArray(Type *type) const
{
    return GetArrayElementType(this, type);
}

Type const *Checker::GetElementTypeOfArray(Type const *type) const
{
    return GetArrayElementType(this, type);
}

Type *Checker::NormalizeSpreadType(Type *type)
{
    while (type != nullptr && type->IsTypeAliasType()) {
        type = WidenStringLiterals(type->AsTypeAliasType()->GetTargetType());
    }

    return type == nullptr ? GlobalTypeError() : WidenStringLiterals(type);
}

static PropertySearchFlags BuildIteratorMethodSearchFlags(ObjectType *sourceType)
{
    auto searchFlags = PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::SEARCH_IN_BASE |
                       PropertySearchFlags::SEARCH_IN_INTERFACES;
    if (!sourceType->TypeArguments().empty()) {
        searchFlags |= PropertySearchFlags::SEARCH_ALL;
    }
    return searchFlags;
}

static bool IsSignatureVisibleFromCurrentContext(Checker *checker, Signature const *signature)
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

static Signature const *FindZeroArgSignature(Checker *checker, MethodType *functionType)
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

static bool CheckReturnTypeOfIteratorMethod(Checker *checker, Signature const *signature,
                                             const lexer::SourcePosition &position, bool reportDiagnostics)
{
    if (signature->ReturnType()->IsObjectType() &&
        CheckIteratorInterfaceForObject(checker, signature->ReturnType()->AsObjectType())) {
        return true;
    }
    if (reportDiagnostics) {
        checker->LogError(diagnostic::ITERATOR_DOESNT_RETURN_ITERABLE, {}, position);
    }
    return false;
}

static Signature const *GetIteratorMethodSignature(Checker *checker, Type *methodType, const lexer::SourcePosition &position,
                                             bool reportDiagnostics)
{
    auto *const methodFunctionType = methodType->AsMethodType();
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

static Type *GetIteratorResultElementType(Checker *checker, Signature const *signature, PropertySearchFlags searchFlags,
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
    if (nextMethodType == nullptr || !nextMethodType->IsMethodType()) {
        return checker->GlobalTypeError();
    }

    auto const *const nextSignature = FindZeroArgSignature(checker, nextMethodType->AsMethodType());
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

    if (method->TsType() != nullptr && method->TsType()->IsMethodType()) {
        auto *const functionType = method->TsType()->AsMethodType();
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
    if (methodType == nullptr || !methodType->IsMethodType()) {
        if (reportDiagnostics) {
            LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
        }
        return GlobalTypeError();
    }

    auto *signature = GetIteratorMethodSignature(this, methodType, position, reportDiagnostics);
    if (signature == nullptr) {
        return GlobalTypeError();
    }

    ES2PANDA_ASSERT(signature->Function() != nullptr);
    if (IsClassStaticMethod(sourceType, signature)) {
        if (reportDiagnostics) {
            LogError(diagnostic::PROP_IS_STATIC, {compiler::Signatures::ITERATOR_METHOD, sourceType->Name()}, position);
        }
        return GlobalTypeError();
    }

    signature = ResolveInferredReturnType(this, signature);
    if (!CheckReturnTypeOfIteratorMethod(this, signature, position, reportDiagnostics)) {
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
    return WidenStringLiterals(GetNormalizedType(unionType));
}

Type *Checker::HandleStringConcatenation(Type *leftType, Type *rightType)
{
    ES2PANDA_ASSERT(leftType->IsStringType() || rightType->IsStringType());

    // Only genuine string literal types encode a value. A numeric or boolean
    // expression's type cannot prove its value, even if its operands are literals.
    if (!leftType->IsStringLiteralType() || !rightType->IsStringLiteralType()) {
        return GlobalBuiltinStringType();
    }
    util::UString concatenated(leftType->AsStringType()->GetValue(), Allocator());
    concatenated.Append(rightType->AsStringType()->GetValue());
    return CreateStringLiteralType(concatenated.View());
}

checker::MethodType *Checker::FindFunctionInVectorGivenByName(util::StringView name,
                                                                std::vector<checker::MethodType *> &list)
{
    for (auto *it : list) {
        if (it->Name() == name) {
            return it;
        }
    }

    return nullptr;
}

static bool IsFunctionContainsSignature(Checker *checker, checker::MethodType *funcType, Signature const *signature)
{
    for (auto *it : funcType->CallSignatures()) {
        if (checker::SignatureIsIdenticalTo(checker->Relation(), it, signature)) {
            return true;
        }
    }

    return false;
}

static bool CheckFunctionContainsClashingSignature(Checker *checker, const checker::MethodType *funcType,
                                                   Signature const *signature)
{
    for (auto *it : funcType->CallSignatures()) {
        if (checker::SignatureIsIdenticalTo(checker->Relation(), it, signature) &&
            it->Function()->Id()->Name() == signature->Function()->Id()->Name()) {
            std::stringstream ss;
            checker::TypePrinter::Print(it, ss, true);
            auto sigStr1 = ss.str();
            ss.str(std::string {});  // Clear buffer
            checker::TypePrinter::Print(signature, ss, true);
            auto sigStr2 = ss.str();
            checker->LogError(
                diagnostic::FUNCTION_REDECLERATION,
                {it->Function()->Id()->Name(), sigStr1.c_str(), signature->Function()->Id()->Name(), sigStr2.c_str()},
                signature->Function()->ReturnTypeAnnotation()->Start());
            return false;
        }
    }
    return true;
}

static MethodType *MergeSignatures(Checker *checker, checker::MethodType *target, checker::MethodType *source)
{
    for (auto *s : source->CallSignatures()) {
        if (IsFunctionContainsSignature(checker, target, s)) {
            continue;
        }

        if (!CheckFunctionContainsClashingSignature(checker, target, s)) {
            continue;
        }
        target = target->WithAddedSignature(s);
    }
    return target;
}

void Checker::MergeComputedAbstracts(std::vector<checker::MethodType *> &merged,
                                     std::vector<checker::MethodType *> &current)
{
    for (auto *curr : current) {
        auto name = curr->Name();
        auto *found = FindFunctionInVectorGivenByName(name, merged);
        if (found != nullptr) {
            *std::find(merged.begin(), merged.end(), found) = MergeSignatures(this, found, curr);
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

util::StringView Checker::GetContainingObjectNameFromSignature(Signature const *signature)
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
    discriminantType = WidenStringLiterals(discriminantType);
    ES2PANDA_ASSERT(discriminantType != nullptr);

    return discriminantType;
}

Type *Checker::MaybeBoxExpression(ir::Expression *expr)
{
    auto *promoted = MaybeBoxType(expr->TsType());
    return promoted;
}

static bool IsConstantMemberOrIdentifierExpression(ir::Expression *expression)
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
    return (var->Declaration()->IsConstDecl() ||
            (var->Declaration()->IsReadonlyDecl() && var->HasFlag(varbinder::VariableFlags::STATIC)));
}

static void CheckEnumCaseUnqualified(Checker *checker, ir::Expression const *const caseTest)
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

void Checker::CheckForSameSwitchCases(ArenaVector<ir::SwitchCaseStatement *> const &cases)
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

bool Checker::IsSameDeclarationType(varbinder::LocalVariable *target, varbinder::LocalVariable *compare)
{
    return target->Declaration()->Type() == compare->Declaration()->Type();
}

void Checker::EmplaceSubstituted(Substitution *substitution, TypeParameter *tparam, Type *typeArg)
{
    // *only* reference type may be substituted, no exceptions
    ES2PANDA_ASSERT(typeArg->IsReferenceType());
    ES2PANDA_ASSERT(substitution != nullptr);
    substitution->emplace(tparam, typeArg);
}

ObjectType *Checker::GetOriginalBaseType(Type *const object)
{
    if (object == nullptr || !object->IsObjectType()) {
        return nullptr;
    }

    return object->AsObjectType()->GetOriginalBaseType();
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
                              currentArrayElem->Start(), std::nullopt);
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

static Type *ContextualLambdaParameterType(Checker *checker, Signature const *signature, size_t index, bool isRest)
{
    auto const &parameters = signature->Params();
    auto *rest = signature->RestVar();
    if (isRest) {
        return index == parameters.size() && rest != nullptr ? rest->TsType() : nullptr;
    }
    if (index < parameters.size()) {
        return parameters[index]->TsType();
    }
    if (rest == nullptr) {
        return nullptr;
    }
    auto *restType = rest->TsType();
    if (restType->IsTupleType()) {
        auto *tuple = restType->AsTupleType();
        auto offset = index - parameters.size();
        return offset < tuple->GetTupleSize() ? tuple->GetTypeAtIndex(offset) : nullptr;
    }
    return checker->GetElementTypeOfArray(restType);
}

void Checker::InferTypesForLambda(ir::ScriptFunction *lambda, Signature const *signature)
{
    for (size_t i = 0; i < lambda->Params().size(); ++i) {
        if (!lambda->Params().at(i)->IsParameterExpression()) {
            LogError(diagnostic::INVALID_LAMBDA_PARAMETER, lambda->Params().at(i)->Start());
            continue;
        }
        auto *const lambdaParam = lambda->Params().at(i)->AsParameterExpression()->Ident();
        if (lambdaParam->TypeAnnotation() == nullptr) {
            auto *type = ContextualLambdaParameterType(this, signature, i,
                                                       lambda->Params()[i]->AsParameterExpression()->IsRestParameter());
            if (type != nullptr) {
                lambdaParam->Variable()->SetTsType(type);
                lambdaParam->SetTsType(type);
            }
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

void Checker::TryInferTypeForLambdaTypeAlias(ir::ArrowFunctionExpression *expr, ArrowType *calleeType)
{
    ES2PANDA_ASSERT(expr->IsArrowFunctionExpression());
    ES2PANDA_ASSERT(calleeType->IsArrowType());

    ir::ScriptFunction *const lambda = expr->AsArrowFunctionExpression()->Function();

    auto *signature = calleeType->ArrowSignature();
    if (NeedTypeInference(lambda)) {
        InferTypesForLambda(lambda, signature);
    }
}

static ir::Expression *GenerateImplicitInstantiateArg(Checker *checker, parser::Program *program,
                                                      const std::string &className)
{
    auto context = checker->Binder()->GetContext();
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
    compiler::ScopesInitPhase::RunExternalNode(argExpr, program);

    return argExpr;
}

static void CreateTransformedCallee(Checker *checker, ir::Identifier *ident, ir::Identifier *classId,
                                    ir::Identifier *methodId, ir::CallExpression *callExpr)
{
    ir::MemberExpression *transformedCallee = nullptr;
    classId->SetRange(ident->Range());
    if (ident->Parent()->IsMemberExpression()) {
        transformedCallee = checker->ProgramAllocNode<ir::MemberExpression>(
            ident->Parent()->AsMemberExpression(), methodId, ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);
        ident->Parent()->AsMemberExpression()->SetParent(transformedCallee);
    } else {
        transformedCallee = checker->ProgramAllocNode<ir::MemberExpression>(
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

    CreateTransformedCallee(this, ident, classId, methodId, callExpr);
    if (instantiateMethod != nullptr) {
        auto lexScope {varbinder::LexicalScope<varbinder::Scope>::Enter(Binder(), compiler::NearestScope(callExpr))};

        auto *argExpr = GenerateImplicitInstantiateArg(this, Program(), std::string(className));

        argExpr->SetParent(callExpr);
        argExpr->SetRange(ident->Range());

        Binder()->HandleCustomNodes(argExpr);

        auto &arguments = callExpr->Arguments();
        arguments.insert(arguments.begin(), argExpr);
    }

    return true;
}

static void AddImportNamespacePropertyToObjectType(Checker *checker, ir::ReExportDeclaration *reExportDecl,
                                                   checker::ObjectType *lastObjectType)
{
    for (auto &import : reExportDecl->GetResolvedImportDeclarations()->Specifiers()) {
        if (import->IsImportNamespaceSpecifier()) {
            auto *local = import->AsImportNamespaceSpecifier()->Local();
            if (local != nullptr && local->Variable() != nullptr) {
                auto *var = local->Variable()->AsLocalVariable();
                ObjectMemberQuery(checker).Insert(lastObjectType, checker::PropertyType::STATIC_FIELD, var,
                                                  local->Name());
                var->SetTsType(lastObjectType);
            }
        }
    }
}

static void ImportNamespaceObjectTypeAddReExportType(Checker *checker, ir::ResolvedImportDeclaration *importDecl,
                                                     checker::ObjectType *lastObjectType, ir::Identifier *ident,
                                                     std::unordered_set<parser::Program *> *moduleStackCache)
{
    auto *importedProg = checker->Binder()->GetExternalProgram(importDecl);
    const auto &reexportImports = checker->Binder()->ReExportImports()[importedProg];
    for (auto item : reexportImports) {
        auto *reExportType =
            checker->GetImportSpecifierObjectType(item->GetResolvedImportDeclarations(), ident, moduleStackCache);
        if (reExportType->IsTypeError()) {
            continue;
        }
        ES2PANDA_ASSERT_POS(lastObjectType != nullptr, checker->GetPositionForDiagnostic());
        lastObjectType->AddReExports(reExportType->AsObjectType());
        AddImportNamespacePropertyToObjectType(checker, item, lastObjectType);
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

    ImportNamespaceObjectTypeAddReExportType(this, importDecl, moduleObjectType, ident, moduleStackCache);
    auto importPath =
        importDecl->ImportInfo().HasSpecifiedDeclPath() ? importDecl->DeclPath() : importDecl->ResolvedSource();
    SetPropertiesForModuleObject(this, Program(), moduleObjectType, importPath, importDecl);
    SetrModuleObjectTsType(this, ident, moduleObjectType);

    return moduleObjectType;
}

enum class Variance { COVARIANT, CONTRAVARIANT, INVARIANT };

static Variance ComposeVariance(Variance outer, Variance inner)
{
    if (outer == Variance::INVARIANT || inner == Variance::INVARIANT) {
        return Variance::INVARIANT;
    }
    if (inner == Variance::COVARIANT) {
        return outer;
    }
    return outer == Variance::COVARIANT ? Variance::CONTRAVARIANT : Variance::COVARIANT;
}

static bool CheckParameterVariance(Checker *checker, ObjectType const *owner, TypeParameter const *parameter, Variance variance,
                                   const ir::Expression *source)
{
    auto *declaration = parameter->GetDeclNode();
    auto declaredVariance = parameter->GetVariance();
    if (declaredVariance == TypeParameter::Variance::INVARIANT || parameter->AllowsUnsafeVariance()) {
        return true;
    }
    const auto &parameters = owner->TypeArguments();
    if (std::none_of(parameters.begin(), parameters.end(), [parameter](Type const *candidate) {
            return candidate->AsTypeParameter()->GetOriginal()->GetDeclNode() ==
                   parameter->GetOriginal()->GetDeclNode();
        })) {
        return true;
    }
    if (variance == Variance::INVARIANT) {
        checker->LogError(
            diagnostic::VARIANT_PARAM_INVARIAN_USE,
            {declaration->Name()->Name(), declaredVariance == TypeParameter::Variance::OUT ? " 'out'" : " 'in'"},
            source->Start());
        return false;
    }
    if (variance == Variance::COVARIANT && declaredVariance != TypeParameter::Variance::OUT) {
        checker->LogError(diagnostic::VARIANCE_TPARAM_IN_OUT, {declaration->Name()->Name()}, source->Start());
        return false;
    }
    if (variance == Variance::CONTRAVARIANT && declaredVariance != TypeParameter::Variance::IN) {
        checker->LogError(diagnostic::VARIANCE_TPARAM_OUT_IN, {declaration->Name()->Name()}, source->Start());
        return false;
    }
    return true;
}

static bool CheckVariance(Checker *checker, ObjectType const *owner, Type const *type, Variance variance,
                          const ir::Expression *source, std::vector<std::pair<Type const *, Variance>> &active);

static bool CheckSignatureVariance(Checker *checker, ObjectType const *owner, Signature const *signature,
                                   Variance variance, const ir::Expression *source,
                                   std::vector<std::pair<Type const *, Variance>> &active)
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
    valid &= CheckVariance(checker, owner, signature->ReturnType(), variance, returnSource, active);
    if (signature->HasRestParameter()) {
        auto *restSource = function != nullptr ? function->Params().at(signature->Params().size()) : source;
        // Rest is an input position just like a fixed formal. Keep the container's
        // ordinary variance: only its outer call packet is copied. Nested mutable
        // arrays stay shared, and even a fresh FixedArray has a reified component
        // type. Repacking alone therefore does not justify covariant storage.
        valid &= CheckVariance(checker, owner, signature->RestVar()->TsType(),
                               ComposeVariance(variance, Variance::CONTRAVARIANT), restSource, active);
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
        valid &= CheckVariance(checker, owner, parameter->TsType(), ComposeVariance(variance, Variance::CONTRAVARIANT),
                               parameterSource, active);
    }
    return valid;
}

static bool CheckFunctionVariance(Checker *checker, ObjectType const *owner, MethodType const *type, Variance variance,
                                  const ir::Expression *source, std::vector<std::pair<Type const *, Variance>> &active)
{
    bool valid = true;
    for (auto *signature : type->CallSignatures()) {
        valid &= CheckSignatureVariance(checker, owner, signature, variance, source, active);
    }
    return valid;
}

static bool CheckVariance(Checker *checker, ObjectType const *owner, Type const *type, Variance variance,
                          const ir::Expression *source, std::vector<std::pair<Type const *, Variance>> &active)
{
    checker->Types().CheckType(type);
    auto key = std::make_pair(type, variance);
    if (std::find(active.begin(), active.end(), key) != active.end())
        return true;
    active.push_back(key);
    struct Pop final {
        std::vector<std::pair<Type const *, Variance>> &values;
        ~Pop()
        {
            values.pop_back();
        }
    } pop {active};
    if (type->IsTypeAliasType()) {
        // Follow the applied target, not Iterate(): applied arguments may be
        // phantom and must not introduce occurrences absent from the target.
        auto *target = type->AsTypeAliasType()->GetTargetType();
        ES2PANDA_ASSERT(target != nullptr || checker->IsAnyError());
        return target != nullptr && CheckVariance(checker, owner, target, variance, source, active);
    }
    if (type->IsTypeParameter()) {
        return CheckParameterVariance(checker, owner, type->AsTypeParameter(), variance, source);
    }
    if (type->IsArrowType()) {
        return CheckSignatureVariance(checker, owner, type->AsArrowType()->ArrowSignature(), variance, source, active);
    }
    if (type->IsMethodType()) {
        return CheckFunctionVariance(checker, owner, type->AsMethodType(), variance, source, active);
    }
    bool valid = true;
    if (type->IsObjectType()) {
        auto *object = type->AsObjectType();
        if (object->HasObjectFlag(ObjectFlags::FUNCTIONAL)) {
            return CheckSignatureVariance(checker, owner, object->GetFunctionalInterfaceInvokeSignature(checker),
                                          variance, source, active);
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
            auto position = parameter->HasAnyModifier(ir::ModifierFlags::IN)    ? Variance::CONTRAVARIANT
                            : parameter->HasAnyModifier(ir::ModifierFlags::OUT) ? Variance::COVARIANT
                                                                                : Variance::INVARIANT;
            valid &= CheckVariance(checker, owner, arguments[i], ComposeVariance(variance, position), source, active);
        }
    } else if (type->IsDifferenceType()) {
        auto *difference = type->AsDifferenceType();
        valid &= CheckVariance(checker, owner, difference->Minuend(), variance, source, active);
        valid &= CheckVariance(checker, owner, difference->Subtrahend(),
                               ComposeVariance(variance, Variance::CONTRAVARIANT), source, active);
    } else if (type->IsArrayType() || type->IsTupleType() || type->IsUnionType() || type->IsIntersectionType() ||
               type->IsReadonlyType() || type->IsAwaitedType() || type->IsReturnTypeUtilityType()) {
        auto nested = type->IsArrayType() || type->IsTupleType() ? Variance::INVARIANT : variance;
        type->Iterate(
            [&](const Type *child) { valid &= CheckVariance(checker, owner, child, nested, source, active); });
    }
    return valid;
}

void Checker::CheckTypeParameterVariance(ir::ClassDefinition *classDef)
{
    if (classDef->TypeParams() == nullptr) {
        return;
    }

    auto *owner = classDef->TsType()->AsObjectType();
    std::vector<std::pair<Type const *, Variance>> active;
    auto checkVariance = [this, owner, &active](Variance varianceFlag, ir::Expression *expression, Type *type) {
        return CheckVariance(this, owner, type, varianceFlag, expression, active);
    };

    for (auto *it : classDef->Body()) {
        if (!it->IsClassProperty() || it->AsClassProperty()->TypeAnnotation() == nullptr) {
            continue;
        }
        // Readonly Fields may have out type parameters, otherwise fields should be invariant type parameters
        checkVariance(it->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY) ? Variance::COVARIANT
                                                                                         : Variance::INVARIANT,
                      it->AsClassProperty()->TypeAnnotation(), it->AsClassProperty()->TsType());
    }

    for (auto *it : classDef->Body()) {
        if (!it->IsMethodDefinition() || it->AsMethodDefinition()->IsConstructor()) {
            continue;
        }
        // Methods may have out type parameters as return types, and in type parameters as parameter types，(in)=>out
        checkVariance(Variance::COVARIANT, it->AsMethodDefinition()->Id(), it->AsMethodDefinition()->TsType());
    }

    if (classDef->Super() != nullptr) {
        checkVariance(Variance::COVARIANT, classDef->Super(), classDef->Super()->TsType());
    }

    for (auto *implement : classDef->Implements()) {
        checkVariance(Variance::COVARIANT, implement, implement->Expr()->TsType());
    }
}

void Checker::CheckTypeParameterVariance(ir::TSInterfaceDeclaration *ifaceDecl)
{
    if (ifaceDecl->TypeParams() == nullptr) {
        return;
    }

    auto *owner = ifaceDecl->TsType()->AsObjectType();
    std::vector<std::pair<Type const *, Variance>> active;
    auto checkVariance = [this, owner, &active](ir::Expression *expression, Type *type) {
        return CheckVariance(this, owner, type, Variance::COVARIANT, expression, active);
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

}  // namespace ark::es2panda::checker
