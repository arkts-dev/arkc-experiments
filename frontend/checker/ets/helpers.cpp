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
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/flowState.h"
#include "checker/iteration.h"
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
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "checker/unionDispatch.h"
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
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/resolvedImportDeclaration.h"
#include "ir/ets/typeReference.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"

#include <algorithm>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static Type *ResolveReferencedType(Checker *checker, varbinder::LocalVariable *refVar, const ir::Expression *name);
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
    auto *const use = classType->GetDeclNode();
    auto *resolved = classType->GetProperty(checker, name, searchFlags, use);
    while (classType->EnclosingType() != nullptr && resolved == nullptr) {
        classType = classType->EnclosingType();
        resolved = classType->GetProperty(checker, name, searchFlags, use);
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
        return node != nullptr && node->IsClassProperty() && node->AsClassProperty()->ImplementsProperty();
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
        if (util::Helpers::IsStaticMemberUse(ident)) {
            LogUnresolvedReferenceError(checker, ident);
            return;
        }
        checker->LogError(diagnostic::PROP_ACCESS_WITHOUT_THIS, {ident->Name()}, ident->Start());
    }
}

static void ExtraCheckForResolvedError(Checker *checker, ir::Identifier *const ident)
{
    const auto [class_var, class_type] =
        FindVariableInClassOrEnclosing(checker, ident->Name(), util::Helpers::GetContainingObjectType(ident));
    auto *parentClass = checker->FindAncestorGivenByType(ident, ir::AstNodeType::CLASS_DEFINITION);
    if (class_type != nullptr && parentClass != nullptr && parentClass->AsClassDefinition()->IsLocal() &&
        parentClass != class_type->GetDeclNode()) {
        checker->LogError(diagnostic::PROPERTY_CAPTURE,
                          {ident->Name(), class_type->Name(), parentClass->AsClassDefinition()->Ident()->Name()},
                          ident->Start());
    }
    NotResolvedError(checker, ident, class_var, class_type);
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
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION: {
            if (expr->Parent()->AsNewClassInstanceExpression()->GetTypeRef() == expr) {
                return PropertySearchFlags::SEARCH_DECL;
            }
            break;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            if (expr->Parent()->AsMemberExpression()->Object() == expr) {
                return PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL | GETTER_FLAGS;
            }
            break;
        }
        case ir::AstNodeType::UPDATE_EXPRESSION: {
            return PropertySearchFlags::SEARCH_FIELD | GETTER_FLAGS | SETTER_FLAGS;
        }
        case ir::AstNodeType::DESTRUCTURING: {
            auto *use = expr->Parent()->Parent();
            if (use != nullptr && use->IsAssignmentExpression()) {
                return PropertySearchFlags::SEARCH_FIELD | SETTER_FLAGS;
            }
            break;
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

static Type *GetIdentifierReferenceType(Checker *checker, ir::Identifier *ident, Type *extracted)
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
        auto *use = extracted == nullptr ? ident->Parent()->AsExpression() : ident;
        setter = ResolveOrdinarySetter(checker, method, GetStoreOperand(ident, extracted), use);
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

static Type *GetIdentifierReadType(Checker *checker, ir::Identifier *ident, Type *type)
{
    auto *parent = ident->Parent();
    if (parent == nullptr || !ident->IsReference()) {
        return type;
    }
    auto *write = ir::BindingWrite(ident);
    if (write != nullptr && !write->IsUpdateExpression() && !parent->IsTSNonNullExpression()) {
        return type;
    }
    auto *refined = checker->Analyzer().State().GetSmartCast(ident);
    if (refined == nullptr) {
        return type;
    }
    auto *declared = checker->GetNormalizedType(type);
    refined = checker->GetNormalizedType(refined);
    return checker->Relation()->IsIdenticalTo(declared, refined) ? declared : refined;
}

static constexpr auto VALUE_BINDINGS = varbinder::ResolveBindingOptions::ALL_VARIABLES |
                                       varbinder::ResolveBindingOptions::ALL_METHOD |
                                       varbinder::ResolveBindingOptions::ALL_DECLARATION;

varbinder::Variable *FindLocalBinding(const ir::Identifier *use)
{
    if (use->Variable() != nullptr) {
        return use->Variable();
    }
    // A signature query can reach a reference in a body skipped by the binder.
    auto *scope = ir::EnclosingScope(use);
    return scope == nullptr ? nullptr : scope->FindInFunctionScope(use->Name(), VALUE_BINDINGS).variable;
}

Type *Checker::ResolveIdentifier(ir::Identifier *ident, Type *extracted)
{
    auto *resolved = ident->Variable();
    if (resolved != nullptr && !resolved->HasFlag(varbinder::VariableFlags::LOCAL)) {
        return GetIdentifierReadType(this, ident, GetIdentifierReferenceType(this, ident, extracted));
    }

    resolved = FindLocalBinding(ident);
    if (resolved == nullptr) {
        if (auto *scope = ir::EnclosingScope(ident); scope != nullptr) {
            resolved = scope->FindInGlobal(ident->Name(), VALUE_BINDINGS).variable;
        }
    }

    if (resolved == nullptr) {
        ExtraCheckForResolvedError(this, ident);
        return ident->SetTsType(GlobalTypeError());
    }

    ident->SetVariable(resolved);
    auto *type = GetIdentifierReadType(this, ident, GetIdentifierReferenceType(this, ident, extracted));
    ValidateResolvedIdentifier(ident, type);
    ValidatePropertyAccess(resolved, util::Helpers::GetContainingObjectType(ident), ident);
    return type;
}

Type *Checker::ApplyUnaryOperatorPromotion(Type *type, bool isCondExpr)
{
    Type *unboxedType = isCondExpr ? MaybeUnboxConditionalInRelation(type) : MaybeUnboxInRelation(type);

    if (type != nullptr && type->IsNumericEnumType()) {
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

checker::Type *Checker::FixOptionalVariableType(varbinder::Variable *const bindingVar, ir::ModifierFlags flags)
{
    ES2PANDA_ASSERT(bindingVar != nullptr);
    if ((flags & ir::ModifierFlags::OPTIONAL) != 0) {
        // An optional field annotation already includes undefined. Preserve
        // its resolved type and constituent order.
        auto *type = bindingVar->TsType();
        if (type == nullptr) {
            bindingVar->SetTsType(GlobalTypeError());
        } else if (!type->IsTypeError() && !Relation()->IsSubtypeOf(GlobalUndefinedType(), type)) {
            bindingVar->SetTsType(checker::CreateUnionType(this, {GlobalUndefinedType(), type}));
        }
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

    if (annotationType != nullptr && annotationType->IsTypeError()) {
        // Non-empty arrays can still be checked without a contextual element type.
        return init->IsArrayExpression() && !init->AsArrayExpression()->Elements().empty();
    }

    if (annotationType == nullptr) {
        return true;
    }
    if (init->IsMemberExpression()) {
        SetArrayPreferredTypeForNestedMemberExpressions(init->AsMemberExpression(), annotationType);
    } else if (init->IsArrayExpression()) {
        if (annotationType->IsTupleType() &&
            !IsArrayExprSizeValidForTuple(init->AsArrayExpression(), annotationType->AsTupleType())) {
            return false;
        }
        Expect(init, annotationType);
    } else if (init->IsObjectExpression()) {
        Expect(init, PreferredObjectTypeFromAnnotation(annotationType));
    } else if (init->IsConditionalExpression() || init->IsArrowFunctionExpression() ||
               init->IsNewMultiDimArrayInstanceExpression()) {
        // Use the resolved annotation so callbacks see applied alias arguments.
        Expect(init, annotationType);
    } else if (init->IsNumberLiteral() && !init->AsNumberLiteral()->Number().IsReal()) {
        // Assignment-like context sizes integers. Real literals keep their written precision.
        Expect(init, annotationType);
    } else if (init->IsBinaryExpression() &&
               init->AsBinaryExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
        auto *binary = init->AsBinaryExpression();
        if (!binary->Right()->IsLiteral()) {
            Expect(binary->Right(), annotationType);
        }
    } else if ((init->IsBinaryExpression() || init->IsUnaryExpression() || init->IsTSAsExpression() ||
                init->IsIdentifier()) && CheckIfNumeric(annotationType)) {
        // A computed integer can take assignment context after evaluating its operands.
        Expect(init, annotationType);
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
        if (init->IsNewMultiDimArrayInstanceExpression()) {
            auto multiArray = init->AsNewMultiDimArrayInstanceExpression();
            annotationType = checker::TypeResolver(this).Resolve(multiArray->TypeReference());
            annotationType = CreateMultiDimResizableArrayType(annotationType, multiArray->Dimensions().size());
        } else if (init->IsObjectExpression()) {
            auto name = ident->Name() == compiler::Signatures::REEXPORT_DEFAULT_ANONYMOUSLY
                            ? util::StringView("the default export")
                            : ident->Name();
            LogError(diagnostic::CANNOT_INFER_OBJ_LIT, {name}, ident->Start());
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
                auto *sigInfo = checker::ComposeSignatureInfo(this, lambda, lambda->TypeParams(), lambda->Params());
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
            const AssignmentContext context(Relation(), init, initType, annotationType, init->Start(),
                                            {{diagnostic::INVALID_ASSIGNMNENT, {initType, annotationType}}});
            if (!context.IsAssignable()) {
                return GlobalTypeError();
            }
        }
    } else {
        CheckEnumType(this, init, initType, ident->Name());

        bindingVar->SetTsType(initType);
    }

    return FixOptionalVariableType(bindingVar, flags);
}

void Checker::SetArrayPreferredTypeForNestedMemberExpressions(ir::MemberExpression *expr, Type *annotationType)
{
    if (expr == nullptr || annotationType == nullptr) {
        return;
    }
    ir::Expression *base = expr;
    size_t dimensions = 0;
    while (base->IsMemberExpression()) {
        auto *member = base->AsMemberExpression();
        if (member->Kind() != ir::MemberExpressionKind::ELEMENT_ACCESS) {
            return;
        }
        ++dimensions;
        base = member->Object();
    }
    if (!base->IsArrayExpression()) {
        return;
    }

    // The result context constrains the indexed element. Each enclosing
    // literal still has the ordinary resizable array type.
    auto *type = MaybeBoxType(annotationType);
    for (size_t i = 0; i < dimensions; ++i) {
        type = CreateResizableArrayType(type);
    }
    Expect(base, type);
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
        return typeParams->Params()[idx];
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
        case ir::AstNodeType::TS_TYPE_PARAMETER: {
            auto const *parameter = refVar->Declaration()->Node();
            ES2PANDA_ASSERT(parameter->IsTSTypeParameter());
            auto const *owner = parameter->Parent()->Parent();
            if ((owner->IsClassDefinition() || owner->IsTSInterfaceDeclaration()) &&
                util::Helpers::IsStaticMemberUse(name)) {
                checker->LogError(diagnostic::STATIC_REF_TO_NONSTATIC, {refVar->Name()}, name->Start());
                return checker->GlobalTypeError();
            }
            return refVar->TsType();
        }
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
        type = type->AsTypeAliasType()->GetTargetType();
    }

    return type == nullptr ? GlobalTypeError() : type;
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

static Signature const *FindZeroArgSignature(MethodType *functionType, ObjectType const *owner)
{
    if (functionType == nullptr) {
        return nullptr;
    }

    for (auto *const signature : functionType->CallSignatures()) {
        if (signature->Params().empty() && IsSignatureAccessible(signature, owner)) {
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

static Signature const *GetIteratorMethodSignature(Checker *checker, Type *methodType, ObjectType const *owner,
                                                   const lexer::SourcePosition &position, bool reportDiagnostics)
{
    auto *const methodFunctionType = methodType->AsMethodType();
    if (methodFunctionType == nullptr) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
        }
        return nullptr;
    }

    auto *const signature = FindZeroArgSignature(methodFunctionType, owner);
    if (signature == nullptr && reportDiagnostics) {
        checker->LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
    }
    return signature;
}

static IteratorProtocol ResolveIteratorNext(Checker *checker, Type *returnType, PropertySearchFlags searchFlags,
                                            ObjectType const *owner, const lexer::SourcePosition &position,
                                            bool reportDiagnostics)
{
    if (returnType == nullptr || !returnType->IsObjectType()) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::ITERATOR_DOESNT_RETURN_ITERABLE, {}, position);
        }
        return {checker->GlobalTypeError()};
    }

    auto *const nextMethod = returnType->AsObjectType()->GetProperty(
        checker, ir::ITERATOR_INTERFACE_METHOD, searchFlags, owner == nullptr ? nullptr : owner->GetDeclNode());
    if (nextMethod == nullptr || !nextMethod->HasFlag(varbinder::VariableFlags::METHOD)) {
        if (reportDiagnostics) {
            checker->LogError(diagnostic::ITERATOR_MISSING_NEXT, {}, position);
        }
        return {checker->GlobalTypeError()};
    }

    auto *const nextMethodType = checker->GetTypeOfVariable(nextMethod);
    if (nextMethodType == nullptr || !nextMethodType->IsMethodType()) {
        return {checker->GlobalTypeError()};
    }

    auto const *const nextSignature = FindZeroArgSignature(nextMethodType->AsMethodType(), owner);
    if (nextSignature != nullptr && nextSignature->ReturnType()->IsObjectType()) {
        auto *const resultType = nextSignature->ReturnType()->AsObjectType();
        if (IsSameBuiltinObject(resultType, checker->GlobalBuiltinIteratorResultType())) {
            auto *done = resultType->GetOwnProperty(checker, PropertyType::INSTANCE_FIELD, "done");
            auto *value = resultType->GetOwnProperty(checker, PropertyType::INSTANCE_FIELD, "value");
            if (done != nullptr && value != nullptr) {
                return {resultType->TypeArguments()[0], nullptr, nextSignature, done, value};
            }
        }
    }

    return {checker->GlobalTypeError()};
}

IteratorProtocol Checker::ResolveIterator(ObjectType *sourceType, const ir::Expression *expr, bool reportDiagnostics)
{
    auto const position = expr->Start();
    auto const *owner = util::Helpers::GetContainingObjectType(expr);
    auto const searchFlags = BuildIteratorMethodSearchFlags(sourceType);

    auto *const method = sourceType->GetProperty(this, compiler::Signatures::ITERATOR_METHOD, searchFlags, expr);
    if (method == nullptr || !method->HasFlag(varbinder::VariableFlags::METHOD)) {
        if (reportDiagnostics) {
            LogError(diagnostic::MISSING_ITERATOR_METHOD, {}, position);
        }
        return {GlobalTypeError()};
    }

    if (method->TsType() != nullptr && method->TsType()->IsMethodType()) {
        auto *const functionType = method->TsType()->AsMethodType();
        auto const &callSignatures = functionType->CallSignatures();
        if (callSignatures.empty() || callSignatures[0] == nullptr || callSignatures[0]->Owner() == nullptr) {
            if (reportDiagnostics) {
                LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
            }
            return {GlobalTypeError()};
        }
        sourceType = callSignatures[0]->Owner();
    }

    auto *const methodType = GetTypeOfVariable(method);
    if (methodType == nullptr || !methodType->IsMethodType()) {
        if (reportDiagnostics) {
            LogError(diagnostic::MISSING_ITERATOR_METHOD_WITH_SIG, {}, position);
        }
        return {GlobalTypeError()};
    }

    auto *signature = GetIteratorMethodSignature(this, methodType, owner, position, reportDiagnostics);
    if (signature == nullptr) {
        return {GlobalTypeError()};
    }

    ES2PANDA_ASSERT(signature->Function() != nullptr);
    if (IsClassStaticMethod(sourceType, signature)) {
        if (reportDiagnostics) {
            LogError(diagnostic::PROP_IS_STATIC, {compiler::Signatures::ITERATOR_METHOD, sourceType->Name()}, position);
        }
        return {GlobalTypeError()};
    }

    signature = ResolveInferredReturnType(this, signature);
    if (!CheckReturnTypeOfIteratorMethod(this, signature, position, reportDiagnostics)) {
        return {GlobalTypeError()};
    }

    auto protocol = ResolveIteratorNext(this, signature->ReturnType(), searchFlags, owner, position, reportDiagnostics);
    protocol.open = protocol.next == nullptr ? nullptr : signature;
    return protocol;
}

IteratorProtocol SelectCommonIterator(Checker *checker, Type *receiver, Type *element, ir::Expression const *use)
{
    if (receiver->IsUnionType()) {
        auto const &members = receiver->AsUnionType()->ConstituentTypes();
        std::vector<Type *> objects;
        std::copy_if(members.begin(), members.end(), std::back_inserter(objects),
                     [](auto *member) { return !member->IsArrayType(); });
        if (objects.empty()) {
            return {element};
        }
        if (objects.size() != members.size()) {
            receiver = CreateUnionType(checker, std::move(objects));
        }
    }
    ArenaVector<Type *> arguments({element}, checker->Allocator()->Adapter());
    auto *iterable = checker->GlobalBuiltinIterableType()->SubstituteArguments(checker->Relation(), arguments);
    if (!checker->Relation()->IsSubtypeOf(receiver, iterable)) {
        return {element};
    }
    auto protocol = checker->ResolveIterator(iterable, use, false);
    if (protocol.open == nullptr) {
        return {element};
    }
    protocol.receiverView = iterable;
    return protocol;
}

IteratorProtocol SelectUnionIterator(Checker *checker, Type *receiver, Type *element, Span<IteratorEntry const> entries,
                                     ir::Expression const *use)
{
    if (entries.Empty()) {
        return {element};
    }
    auto common = SelectCommonIterator(checker, receiver, element, use);
    if (common.open != nullptr) {
        return common;
    }
    auto *iterator = checker->GlobalBuiltinIteratorType()->SubstituteArguments(
        checker->Relation(), ArenaVector<Type *>({element}, checker->Allocator()->Adapter()));
    auto protocol =
        ResolveIteratorNext(checker, iterator, BuildIteratorMethodSearchFlags(iterator), nullptr, use->Start(), false);
    std::vector<Type *> objects;
    objects.reserve(entries.Size());
    for (auto const &entry : entries) {
        objects.push_back(entry.receiver);
    }
    protocol.receiverView = CreateUnionType(checker, std::move(objects));
    // Planning copies the selected signatures into the arms, so the temporary
    // overload bindings need no arena storage.
    std::vector<SignatureMatch> methods;
    std::vector<ir::MemberExpression::ComponentAccessorView::value_type> bindings;
    methods.reserve(entries.size());
    bindings.reserve(entries.size());
    for (auto const &entry : entries) {
        methods.push_back({entry.open->Function()->Signature(), entry.open});
        bindings.emplace_back(entry.receiver, &methods.back());
    }
    protocol.dispatch = PlanUnionDispatch(checker, protocol.receiverView, {bindings.data(), bindings.size()}, false);
    if (protocol.dispatch.empty()) {
        checker->LogError(diagnostic::UNRESOLVED_UNION_MEMBER,
                          {compiler::Signatures::ITERATOR_METHOD, protocol.receiverView}, use->Start());
        return {checker->GlobalTypeError()};
    }
    return protocol;
}

static bool CollectSpreadElements(Checker *checker, Type *type, ir::Expression const *use,
                                  std::vector<Type *> &elements, bool allowTuple, IteratorProtocol *direct)
{
    type = checker->NormalizeSpreadType(type);
    if (type->IsTypeError()) {
        return false;
    }
    if (type->IsUnionType()) {
        auto const &members = type->AsUnionType()->ConstituentTypes();
        return !members.empty() && std::all_of(members.begin(), members.end(), [&](auto *member) {
            return CollectSpreadElements(checker, member, use, elements, false, nullptr);
        });
    }
    if (type->IsStringType()) {
        elements.push_back(checker->GlobalBuiltinStringType());
        return true;
    }
    if (type->IsTupleType()) {
        if (!allowTuple) {
            return false;
        }
        auto const &types = type->AsTupleType()->GetTupleTypesList();
        if (types.empty()) {
            elements.push_back(checker->GlobalNeverType());
        } else {
            elements.insert(elements.end(), types.begin(), types.end());
        }
        return true;
    }
    if (util::Helpers::IsArrayType(type)) {
        elements.push_back(checker->GetElementTypeOfArray(type));
        return true;
    }
    if (!type->IsObjectType() || !checker->HasStandardLibraryIterableInterface(type->AsObjectType())) {
        return false;
    }
    auto protocol = checker->ResolveIterator(type->AsObjectType(), use, false);
    if (protocol.element->IsTypeError()) {
        return false;
    }
    if (direct != nullptr) {
        *direct = protocol;
    }
    elements.push_back(protocol.element);
    return true;
}

SpreadInfo Checker::ResolveSpread(Type *type, ir::Expression const *use)
{
    std::vector<Type *> elements;
    IteratorProtocol iterator;
    if (!CollectSpreadElements(this, type, use, elements, true, &iterator) || elements.empty()) {
        return {GlobalTypeError()};
    }
    if (elements.size() == 1U) {
        return {elements.front(), iterator};
    }
    return {GetNormalizedType(checker::CreateUnionType(this, std::move(elements)))};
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

Type *Checker::MaybeBoxExpression(ir::Expression *expr)
{
    auto *promoted = MaybeBoxType(expr->TsType());
    return promoted;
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

void Checker::ModifyPreferredType(ir::ArrayExpression *const arrayExpr, Type *const newPreferredType)
{
    // After modifying the preferred type of an array expression, it needs to be rechecked at the call site
    Expect(arrayExpr, newPreferredType);
    arrayExpr->SetTsType(nullptr);

    for (auto *const element : arrayExpr->Elements()) {
        if (element->IsArrayExpression()) {
            ModifyPreferredType(element->AsArrayExpression(), nullptr);
        }
    }
}

Type *Checker::GetImportNamespaceType(ir::ResolvedImportDeclaration *importDecl, ir::Identifier *ident)
{
    auto *program = Binder()->GetExternalProgram(importDecl);
    if (program == nullptr) {
        return GlobalTypeError();
    }
    auto name = program->ModuleName();
    auto *type = Allocator()->New<ObjectType>(Types(), Allocator(), name, name, ident, ObjectFlags::CLASS);
    type->SetSuperType(GlobalObjectType());
    if (auto *binding = ident->Variable()) {
        binding->SetTsType(type);
    }
    for (auto [exported, variable] : Binder()->GetNamedExports(program)) {
        auto *node = variable->Declaration()->Node();
        auto kind = PropertyType::STATIC_DECL;
        if (node->IsMethodDefinition()) {
            kind = PropertyType::STATIC_METHOD;
        } else if (node->IsClassProperty()) {
            kind = PropertyType::STATIC_FIELD;
        }
        ObjectMemberQuery(this).Insert(type, kind, variable->AsLocalVariable(), exported);
    }
    return type;
}

using Variance = TypeParameter::Variance;

static Variance ComposeVariance(Variance outer, Variance inner)
{
    if (outer == Variance::INVARIANT || inner == Variance::INVARIANT) {
        return Variance::INVARIANT;
    }
    if (inner == Variance::OUT) {
        return outer;
    }
    return outer == Variance::OUT ? Variance::IN : Variance::OUT;
}

static void CheckParameterVariance(Checker *checker, ObjectType const *owner, TypeParameter const *parameter,
                                   Variance variance, const ir::Expression *source)
{
    auto *declaration = parameter->GetDeclNode();
    auto declaredVariance = parameter->GetVariance();
    if (declaredVariance == Variance::INVARIANT || declaredVariance == variance || parameter->AllowsUnsafeVariance()) {
        return;
    }
    const auto &parameters = owner->TypeArguments();
    if (std::none_of(parameters.begin(), parameters.end(), [parameter](Type const *candidate) {
            return candidate->AsTypeParameter()->GetOriginal()->GetDeclNode() ==
                   parameter->GetOriginal()->GetDeclNode();
        })) {
        return;
    }
    if (variance == Variance::INVARIANT) {
        checker->LogError(diagnostic::VARIANT_PARAM_INVARIAN_USE,
                          {declaration->Name()->Name(), declaredVariance == Variance::OUT ? " 'out'" : " 'in'"},
                          source->Start());
    } else if (variance == Variance::OUT) {
        checker->LogError(diagnostic::VARIANCE_TPARAM_IN_OUT, {declaration->Name()->Name()}, source->Start());
    } else {
        checker->LogError(diagnostic::VARIANCE_TPARAM_OUT_IN, {declaration->Name()->Name()}, source->Start());
    }
}

static void CheckVariance(Checker *checker, ObjectType const *owner, Type const *type, Variance variance,
                          const ir::Expression *source, std::vector<std::pair<Type const *, Variance>> &active);

static void CheckSignatureVariance(Checker *checker, ObjectType const *owner, Signature const *signature,
                                   Variance variance, const ir::Expression *source,
                                   std::vector<std::pair<Type const *, Variance>> &active)
{
    auto *function = signature->HasFunction() ? signature->Function() : nullptr;
    if (signature->HasSignatureFlag(SignatureFlags::SETTER)) {
        ES2PANDA_ASSERT(function != nullptr);
        auto *original = function->OriginalNode();
        if (original != nullptr && original->IsClassProperty() &&
            original->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY)) {
            return;
        }
    }
    auto *returnSource =
        function != nullptr && function->ReturnTypeAnnotation() != nullptr ? function->ReturnTypeAnnotation() : source;
    CheckVariance(checker, owner, signature->ReturnType(), variance, returnSource, active);
    auto input = ComposeVariance(variance, Variance::IN);
    for (auto *type : signature->TypeParams()) {
        if (!type->IsTypeParameter()) {
            continue;
        }
        auto *parameter = type->AsTypeParameter();
        auto *decl = parameter->GetDeclNode();
        auto *boundSource = decl != nullptr && decl->Constraint() != nullptr ? decl->Constraint() : source;
        // The caller chooses any argument admitted by this bound.
        CheckVariance(checker, owner, parameter->GetConstraintType(), input, boundSource, active);
    }
    if (signature->HasRestParameter()) {
        auto *restSource = function != nullptr ? function->Params().at(signature->Params().size()) : source;
        // Rest is an input position just like a fixed formal. Keep the container's
        // ordinary variance: only its outer call packet is copied. Nested mutable
        // arrays stay shared, and even a fresh FixedArray has a reified component
        // type. Repacking alone therefore does not justify covariant storage.
        CheckVariance(checker, owner, signature->RestVar()->TsType(), input, restSource, active);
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
        CheckVariance(checker, owner, parameter->TsType(), input, parameterSource, active);
    }
}

static void CheckVariance(Checker *checker, ObjectType const *owner, Type const *type, Variance variance,
                          const ir::Expression *source, std::vector<std::pair<Type const *, Variance>> &active)
{
    checker->Types().CheckType(type);
    auto key = std::make_pair(type, variance);
    if (std::find(active.begin(), active.end(), key) != active.end()) {
        return;
    }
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
        if (target != nullptr) {
            CheckVariance(checker, owner, target, variance, source, active);
        }
        return;
    }
    if (type->IsTypeParameter()) {
        return CheckParameterVariance(checker, owner, type->AsTypeParameter(), variance, source);
    }
    if (type->IsArrowType()) {
        return CheckSignatureVariance(checker, owner, type->AsArrowType()->ArrowSignature(), variance, source, active);
    }
    if (type->IsMethodType()) {
        for (auto *signature : type->AsMethodType()->CallSignatures()) {
            CheckSignatureVariance(checker, owner, signature, variance, source, active);
        }
        return;
    }
    if (type->IsObjectType()) {
        auto *object = type->AsObjectType();
        const auto &arguments = object->TypeArguments();
        const auto &parameters = object->GetConstOriginalBaseType()->TypeArguments();
        ES2PANDA_ASSERT(arguments.size() == parameters.size());
        for (size_t i = 0; i < arguments.size(); ++i) {
            auto position = parameters[i]->AsTypeParameter()->GetVariance();
            CheckVariance(checker, owner, arguments[i], ComposeVariance(variance, position), source, active);
        }
    } else if (type->IsDifferenceType()) {
        auto *difference = type->AsDifferenceType();
        CheckVariance(checker, owner, difference->Minuend(), variance, source, active);
        CheckVariance(checker, owner, difference->Subtrahend(), ComposeVariance(variance, Variance::IN), source,
                      active);
    } else if (type->IsArrayType() || type->IsTupleType() || type->IsUnionType() || type->IsIntersectionType() ||
               type->IsAwaitedType() || type->IsReturnTypeUtilityType()) {
        auto nested = type->IsArrayType() || type->IsTupleType() ? Variance::INVARIANT : variance;
        type->Iterate([&](const Type *child) { CheckVariance(checker, owner, child, nested, source, active); });
    }
}

static void CheckMemberVariance(Checker *checker, ObjectType const *owner, ir::AstNode *member,
                                std::vector<std::pair<Type const *, Variance>> &active)
{
    if (member->IsClassProperty()) {
        auto *field = member->AsClassProperty();
        const ir::Expression *source = field->TypeAnnotation();
        auto position = field->HasAnyModifier(ir::ModifierFlags::READONLY) ? Variance::OUT : Variance::INVARIANT;
        CheckVariance(checker, owner, field->TsType(), position, source != nullptr ? source : field->Key(), active);
    } else if (member->IsMethodDefinition() && !member->AsMethodDefinition()->IsConstructor()) {
        auto *method = member->AsMethodDefinition();
        CheckVariance(checker, owner, method->TsType(), Variance::OUT, method->Id(), active);
    }
}

void Checker::CheckTypeParameterVariance(ir::ClassDefinition *classDef)
{
    if (classDef->TypeParams() == nullptr) {
        return;
    }
    auto *owner = classDef->TsType()->AsObjectType();
    std::vector<std::pair<Type const *, Variance>> active;
    for (auto *member : classDef->Body()) {
        CheckMemberVariance(this, owner, member, active);
    }
    if (auto *super = classDef->Super(); super != nullptr) {
        CheckVariance(this, owner, super->TsType(), Variance::OUT, super, active);
    }
    for (auto *base : classDef->Implements()) {
        CheckVariance(this, owner, base->Expr()->TsType(), Variance::OUT, base, active);
    }
}

void Checker::CheckTypeParameterVariance(ir::TSInterfaceDeclaration *ifaceDecl)
{
    if (ifaceDecl->TypeParams() == nullptr) {
        return;
    }
    auto *owner = ifaceDecl->TsType()->AsObjectType();
    std::vector<std::pair<Type const *, Variance>> active;
    for (auto *member : ifaceDecl->Body()->Body()) {
        if (member->IsIdentifier() && member->AsIdentifier()->IsErrorPlaceHolder()) {
            continue;
        }
        ES2PANDA_ASSERT(member->IsMethodDefinition());
        CheckMemberVariance(this, owner, member, active);
    }
    for (auto *base : ifaceDecl->Extends()) {
        CheckVariance(this, owner, base->Expr()->TsType(), Variance::OUT, base, active);
    }
}

}  // namespace ark::es2panda::checker
