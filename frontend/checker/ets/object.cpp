/**
 * Copyright (c) 2021-2026 - Huawei Device Co., Ltd.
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
#include "lexer/token/number.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/ets/etsModule.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/statement.h"
#include "ir/typeNode.h"
#include <functional>
#include <iterator>
#include <string_view>
#include "checker/ETSchecker.h"
#include "checker/checkerContext.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/types/ets/etsEnumType.h"
#include "checker/types/ets/etsFunctionType.h"
#include "checker/types/ets/etsObjectType.h"
#include "checker/types/ets/etsTupleType.h"
#include "checker/types/ets/etsNonNullishType.h"
#include "checker/types/ets/etsPartialTypeParameter.h"
#include "checker/types/ets/etsAwaitedType.h"
#include "checker/types/signature.h"
#include "compiler/lowering/phase.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classElement.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/etsNewClassInstanceExpression.h"
#include "ir/ets/etsTypeReference.h"
#include "ir/ets/etsTypeReferencePart.h"
#include "ir/ets/etsUnionType.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "util/diagnostic.h"
#include "varbinder/declaration.h"
#include "varbinder/variableFlags.h"
#include "generated/signatures.h"
#include "generated/diagnostic.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {

static constexpr std::string_view SET_PROTOTYPE_OF = "setPrototypeOf";

enum class TypeParameterVisitState : uint8_t { WHITE, GRAY, BLACK };
using TypeParameterSet = std::unordered_set<varbinder::Variable *>;
using TypeParameterNodeMap = std::unordered_map<varbinder::Variable *, ir::TSTypeParameter *>;
using TypeParameterDependencyGraph = std::unordered_map<varbinder::Variable *, TypeParameterSet>;
using TypeParameterVisitStateMap = std::unordered_map<varbinder::Variable *, TypeParameterVisitState>;

static const ir::AstNode *FindThisOrSuperInExplicitConstructorArg(const ir::AstNode *node)
{
    const ir::AstNode *found = nullptr;
    std::function<void(const ir::AstNode *, bool)> visit = [&found, &visit](const ir::AstNode *current,
                                                                            bool enterScriptFunction) {
        if (current == nullptr || found != nullptr) {
            return;
        }

        if (current->IsThisExpression() || current->IsSuperExpression()) {
            found = current;
            return;
        }

        if (current->IsClassDefinition() || (current->IsScriptFunction() && !enterScriptFunction)) {
            return;
        }

        if (current->IsArrowFunctionExpression()) {
            visit(current->AsArrowFunctionExpression()->Function(), true);
            return;
        }

        current->Iterate([&visit](ir::AstNode *child) { visit(child, false); });
    };

    visit(node, false);
    return found;
}

static varbinder::Variable *GetDirectConstraintDependency(const ir::TypeNode *constraint,
                                                          const TypeParameterSet &localTypeParams)
{
    if (constraint == nullptr || !constraint->IsETSTypeReference()) {
        return nullptr;
    }

    auto *const referencePart = constraint->AsETSTypeReference()->Part();
    if (referencePart->Previous() != nullptr || !referencePart->Name()->IsIdentifier()) {
        return nullptr;
    }

    auto *const variable = referencePart->Name()->AsIdentifier()->Variable();
    if (variable == nullptr || localTypeParams.count(variable) == 0U) {
        return nullptr;
    }

    return variable;
}

static void CollectConstraintDependencies(const ir::TypeNode *constraint, const TypeParameterSet &localTypeParams,
                                          TypeParameterSet &dependencies)
{
    if (constraint == nullptr) {
        return;
    }

    if (auto *const dependencyVar = GetDirectConstraintDependency(constraint, localTypeParams);
        dependencyVar != nullptr) {
        dependencies.emplace(dependencyVar);
        return;
    }

    if (constraint->IsETSUnionType()) {
        for (auto *const type : constraint->AsETSUnionType()->Types()) {
            CollectConstraintDependencies(type, localTypeParams, dependencies);
        }
    }
}

static void InitializeTypeParameterDependencyGraph(const ir::TSTypeParameterDeclaration *typeParams,
                                                   TypeParameterNodeMap &paramByVar,
                                                   TypeParameterDependencyGraph &dependencyGraph)
{
    for (auto *const typeParam : typeParams->Params()) {
        auto *const typeParamVar = typeParam->Name()->Variable();
        paramByVar.emplace(typeParamVar, typeParam);
        dependencyGraph.try_emplace(typeParamVar);
    }
}

static void CollectSyntacticConstraintDependencies(const ir::TSTypeParameterDeclaration *typeParams,
                                                   const TypeParameterSet &localTypeParams,
                                                   TypeParameterDependencyGraph &dependencyGraph)
{
    for (auto *const typeParam : typeParams->Params()) {
        auto *const typeParamVariable = typeParam->Name()->Variable();
        auto dependencyGraphIt = dependencyGraph.find(typeParamVariable);
        if (dependencyGraphIt == dependencyGraph.end() || typeParam->Constraint() == nullptr) {
            continue;
        }

        CollectConstraintDependencies(typeParam->Constraint(), localTypeParams, dependencyGraphIt->second);
    }
}

static void CollectSemanticConstraintDependencies(const Type *constraintType, const TypeParameterSet &localTypeParams,
                                                  TypeParameterSet &dependencies)
{
    if (constraintType == nullptr) {
        return;
    }

    constraintType->IterateRecursivelyPreorder([&dependencies, &localTypeParams](const Type *type) {
        if (type == nullptr || !type->IsETSTypeParameter()) {
            return;
        }

        auto *const dependencyVar = const_cast<varbinder::Variable *>(type->Variable());
        if (dependencyVar != nullptr && localTypeParams.count(dependencyVar) != 0U) {
            dependencies.emplace(dependencyVar);
        }
    });
}

static TypeParameterSet CollectLocalTypeParameters(const ir::TSTypeParameterDeclaration *typeParams)
{
    TypeParameterSet localTypeParams {};
    for (auto *const typeParam : typeParams->Params()) {
        localTypeParams.emplace(typeParam->Name()->Variable());
    }
    return localTypeParams;
}

struct TypeParameterCycleDetectionContext {
    ETSChecker *checker;
    const TypeParameterDependencyGraph &dependencyGraph;
    const TypeParameterNodeMap &paramByVar;
    TypeParameterVisitStateMap visitStateByVariable {};
    TypeParameterSet diagnosedCycleVariables {};
    bool isValid {true};
};

static void ReportConstraintCycle(TypeParameterCycleDetectionContext &context, varbinder::Variable *typeParamVariable)
{
    if (!context.diagnosedCycleVariables.emplace(typeParamVariable).second) {
        return;
    }

    auto *const typeParam = context.paramByVar.at(typeParamVariable);
    context.checker->LogError(diagnostic::TYPE_PARAM_CIRCULAR_CONSTRAINT, {typeParam->Name()->Name().Utf8()},
                              typeParam->Constraint()->Start());
    context.isValid = false;
}

static void DetectConstraintCycleForTypeParameter(TypeParameterCycleDetectionContext &context,
                                                  varbinder::Variable *typeParamVariable);

static void DetectConstraintCycleForDependency(TypeParameterCycleDetectionContext &context,
                                               varbinder::Variable *typeParamVariable,
                                               varbinder::Variable *dependencyVariable)
{
    auto dependencyVisitStateIt = context.visitStateByVariable.find(dependencyVariable);
    if (dependencyVisitStateIt == context.visitStateByVariable.end()) {
        return;
    }

    if (dependencyVisitStateIt->second == TypeParameterVisitState::GRAY) {
        ReportConstraintCycle(context, typeParamVariable);
        return;
    }

    if (dependencyVisitStateIt->second == TypeParameterVisitState::WHITE) {
        DetectConstraintCycleForTypeParameter(context, dependencyVariable);
    }
}

static void DetectConstraintCycleForTypeParameter(TypeParameterCycleDetectionContext &context,
                                                  varbinder::Variable *typeParamVariable)
{
    context.visitStateByVariable[typeParamVariable] = TypeParameterVisitState::GRAY;

    if (auto dependencyGraphIt = context.dependencyGraph.find(typeParamVariable);
        dependencyGraphIt != context.dependencyGraph.end()) {
        for (auto *const dependencyVariable : dependencyGraphIt->second) {
            DetectConstraintCycleForDependency(context, typeParamVariable, dependencyVariable);
        }
    }

    context.visitStateByVariable[typeParamVariable] = TypeParameterVisitState::BLACK;
}

static bool DetectConstraintCycles(ETSChecker *checker, const ir::TSTypeParameterDeclaration *typeParams,
                                   const TypeParameterDependencyGraph &dependencyGraph,
                                   const TypeParameterNodeMap &paramByVar)
{
    TypeParameterCycleDetectionContext context {checker, dependencyGraph, paramByVar};
    for (const auto &[typeParamVariable, _] : dependencyGraph) {
        context.visitStateByVariable.emplace(typeParamVariable, TypeParameterVisitState::WHITE);
    }

    for (auto *const typeParam : typeParams->Params()) {
        auto *const typeParamVariable = typeParam->Name()->Variable();
        if (context.visitStateByVariable[typeParamVariable] == TypeParameterVisitState::WHITE) {
            DetectConstraintCycleForTypeParameter(context, typeParamVariable);
        }
    }

    return context.isValid;
}

static void CheckGetterSetterOverride(varbinder::LocalVariable const *child, varbinder::LocalVariable const *parent,
                                      ETSChecker *checker)
{
    auto childDeclNode = child->Declaration()->Node();
    auto parentDeclNode = parent->Declaration()->Node();
    if (!childDeclNode->Parent()->IsClassDefinition() || !parentDeclNode->Parent()->IsClassDefinition()) {
        return;
    }

    auto *subClass = childDeclNode->Parent()->AsClassDefinition();
    auto *superClass = parentDeclNode->Parent()->AsClassDefinition();
    // Because in the LambdaConversion Phase, lambda expressions are converted into classes,
    // this results in conflicts between the generated fields and the custom fields.
    if (subClass->IsFromLambda()) {
        return;
    }
    auto pos = child->Declaration()->Node()->Start();
    if (checker->IsVariableGetterSetter(child) && !checker->IsVariableGetterSetterClassProperty(parent) &&
        childDeclNode->OriginalNode() == nullptr) {
        checker->LogError(diagnostic::ACCESSOR_OVERRIDE_PROP,
                          {child->Name(), superClass->Ident()->Name(), subClass->Ident()->Name()}, pos);
        return;
    }
    // If the getter or setter methods are generated due to "class implements interface", then skip the check.
    if ((!checker->IsVariableGetterSetter(parent) && checker->IsVariableGetterSetter(child) &&
         parentDeclNode->Parent()->IsClassDefinition()) ||
        (checker->IsVariableGetterSetter(parent) && !checker->IsVariableGetterSetter(child))) {
        if (childDeclNode->OriginalNode() != nullptr) {
            return;
        }
        checker->LogError(diagnostic::PROP_OVERRIDE_ACCESSOR,
                          {child->Name(), superClass->Ident()->Name(), subClass->Ident()->Name()}, pos);
    }
}

static bool CheckGetterSetterDecl(varbinder::LocalVariable const *child, varbinder::LocalVariable const *parent,
                                  ETSChecker *checker)
{
    auto readonlyCheck = [](varbinder::LocalVariable const *var, bool isParent, bool isReadonly,
                            varbinder::LocalVariable const *counterpart) {
        if (!var->TsType()->IsETSMethodType()) {
            return true;
        }

        auto *functionType = var->TsType()->AsETSFunctionType();
        auto getter = functionType->FindGetter();
        auto setter = functionType->FindSetter();
        if (getter == nullptr && setter == nullptr) {
            return false;
        }

        if (!isParent && setter == nullptr && !isReadonly) {
            // Accessor-only rules apply when the counterpart is also an accessor (method type). A getter-only member
            // may override a plain field (e.g. subclass getter over super field that implements an interface accessor).
            if (counterpart->TsType() == nullptr || !counterpart->TsType()->IsETSMethodType()) {
                return true;
            }
            return false;
        }

        if (isParent && setter != nullptr && isReadonly) {
            return false;
        }

        return true;
    };

    CheckGetterSetterOverride(child, parent, checker);
    bool checkChild =
        readonlyCheck(child, false, parent->Declaration()->Type() == varbinder::DeclType::READONLY, parent);
    bool checkParent =
        readonlyCheck(parent, true, child->Declaration()->Type() == varbinder::DeclType::READONLY, child);
    return checkChild && checkParent && (child->TsType()->IsETSFunctionType() || parent->TsType()->IsETSFunctionType());
}

bool ETSChecker::ReportInterfaceAccessorTypeMismatchIfNeeded(ETSFunctionType *propType, util::StringView propName,
                                                             const lexer::SourcePosition &errorPos)
{
    if (propType == nullptr) {
        return false;
    }

    auto *const getter = propType->FindGetter();
    auto *const setter = propType->FindSetter();
    if (getter == nullptr || setter == nullptr || setter->Params().empty()) {
        return false;
    }

    auto *const getterType = getter->ReturnType();
    auto *const setterType = setter->Params().front()->TsType();
    if (getterType == nullptr || setterType == nullptr) {
        return false;
    }

    if (Relation()->IsIdenticalTo(getterType, setterType)) {
        return false;
    }

    LogError(diagnostic::PROP_INCOMPAT, {getterType, setterType, propName}, errorPos);
    return true;
}

static bool CheckOverloadDecl(varbinder::LocalVariable *child, varbinder::LocalVariable *parent)
{
    if (!child->Declaration()->Node()->IsOverloadDeclaration() &&
        !parent->Declaration()->Node()->IsOverloadDeclaration()) {
        return false;
    }

    if (!child->Declaration()->Node()->IsOverloadDeclaration() ||
        !parent->Declaration()->Node()->IsOverloadDeclaration()) {
        return true;
    }

    auto *childOverload = child->Declaration()->Node()->AsOverloadDeclaration();
    auto *parentOverload = parent->Declaration()->Node()->AsOverloadDeclaration();
    for (auto *baseMethodName : parentOverload->OverloadedList()) {
        ES2PANDA_ASSERT(baseMethodName->IsIdentifier());
        auto res = std::find_if(childOverload->OverloadedList().begin(), childOverload->OverloadedList().end(),
                                [baseMethodName](ir::Expression *subMethodName) {
                                    return subMethodName->IsIdentifier() && subMethodName->AsIdentifier()->Name() ==
                                                                                baseMethodName->AsIdentifier()->Name();
                                });
        if (res == childOverload->OverloadedList().end()) {
            return false;
        }
    }
    return true;
}

static bool CheckFunctionDecl(varbinder::LocalVariable *child, varbinder::LocalVariable *parent)
{
    if (child->Declaration()->Node()->IsOverloadDeclaration() ||
        parent->Declaration()->Node()->IsOverloadDeclaration()) {
        return false;
    }
    ES2PANDA_ASSERT(child->Declaration()->Type() == parent->Declaration()->Type());
    if (!child->TsType()->IsETSMethodType() || !parent->TsType()->IsETSMethodType()) {
        return true;
    }

    const auto *childType = child->TsType()->AsETSFunctionType();
    const auto *parentType = parent->TsType()->AsETSFunctionType();
    bool childIsField = (childType->FindGetter() != nullptr) || (childType->FindSetter() != nullptr);
    bool parentIsField = (parentType->FindGetter() != nullptr) || (parentType->FindSetter() != nullptr);
    return childIsField == parentIsField;
}

static bool CheckCompatibleDifferentDeclaration(ETSChecker *checker, varbinder::LocalVariable *it,
                                                varbinder::LocalVariable *found)
{
    if (it->Declaration()->Type() == varbinder::DeclType::LET &&
        found->Declaration()->Type() == varbinder::DeclType::READONLY) {
        return true;
    }

    return CheckGetterSetterDecl(it, found, checker);
}

static const char *ResolveInheritedMemberTargetType(varbinder::LocalVariable *it)
{
    if (it->HasFlag(varbinder::VariableFlags::PROPERTY)) {
        return "field";
    }
    if (it->HasFlag(varbinder::VariableFlags::METHOD)) {
        return "method";
    }
    if (it->HasFlag(varbinder::VariableFlags::CLASS)) {
        return "class";
    }
    if (it->HasFlag(varbinder::VariableFlags::INTERFACE)) {
        return "interface";
    }
    if (it->HasFlag(varbinder::VariableFlags::NAMESPACE)) {
        return "namespace";
    }
    if (it->HasFlag(varbinder::VariableFlags::ENUM_LITERAL)) {
        return "enum";
    }
    if (it->HasFlag(varbinder::VariableFlags::OVERLOAD)) {
        return "overload";
    }

    ES2PANDA_UNREACHABLE();
}

static bool CheckObjectTypeAndSuperType(ETSChecker *checker, ETSObjectType *type)
{
    if (type->HasObjectFlag(ETSObjectFlags::RESOLVED_SUPER)) {
        return true;
    }

    ES2PANDA_ASSERT(type->Variable() && type->GetDeclNode()->IsClassDefinition());
    auto *classDef = type->GetDeclNode()->AsClassDefinition();
    auto cName = classDef->Ident()->Name();
    if (cName == compiler::Signatures::PARTIAL_TYPE_NAME || cName == compiler::Signatures::READONLY_TYPE_NAME ||
        cName == compiler::Signatures::REQUIRED_TYPE_NAME || cName == compiler::Signatures::FIXED_ARRAY_TYPE_NAME ||
        cName == compiler::Signatures::VALUE_ARRAY_TYPE_NAME || cName == compiler::Signatures::AWAITED_TYPE_NAME ||
        cName == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        checker->LogError(diagnostic::USING_RESERVED_NAME_AS_VARIABLE_OR_TYPE_NAME, {cName},
                          type->GetDeclNode()->Start());
        type->SetSuperType(checker->GlobalETSObjectType());
        return true;
    }

    if (classDef->Super() == nullptr || !classDef->Super()->IsTypeNode()) {
        type->AddObjectFlag(ETSObjectFlags::RESOLVED_SUPER);
        if (type != checker->GlobalETSObjectType() && !type->IsGradual() && !type->IsNotBaseObject()) {
            type->SetSuperType(checker->GlobalETSObjectType());
        }
        return true;
    }

    return false;
}

static bool CheckUtilityTypeInheritance(ir::ClassDefinition *classDef, ETSChecker *checker)
{
    if (!classDef->Super()->IsETSTypeReference()) {
        return true;
    }

    auto typeAnnotation = util::Helpers::DerefETSTypeReference(classDef->Super());
    if (typeAnnotation->IsETSTypeReference()) {
        const std::string_view &utilityType = typeAnnotation->AsETSTypeReference()->Part()->GetIdent()->Name().Utf8();
        if (utilityType == compiler::Signatures::PARTIAL_TYPE_NAME ||
            utilityType == compiler::Signatures::READONLY_TYPE_NAME ||
            utilityType == compiler::Signatures::REQUIRED_TYPE_NAME ||
            utilityType == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
            checker->LogError(diagnostic::EXTENDING_UTILITY_TYPE, {classDef->Ident()->Name()},
                              classDef->Super()->Start());
            return false;
        }
    }
    return true;
}

static bool ComputeSuperType(ETSChecker *checker, ETSObjectType *type)
{
    if (CheckObjectTypeAndSuperType(checker, type)) {
        return true;
    }
    auto *classDef = type->GetDeclNode()->AsClassDefinition();

    TypeStackElement tse(checker, type, {{diagnostic::CYCLIC_INHERITANCE, {type->Name()}}}, classDef->Ident()->Start());
    if (tse.HasTypeError()) {
        type->AddObjectFlag(ETSObjectFlags::RESOLVED_SUPER);
        return false;
    }

    if (!CheckUtilityTypeInheritance(classDef, checker)) {
        return false;
    }

    auto *superType = classDef->Super()->AsTypeNode()->GetType(checker);
    if (superType == nullptr) {
        return true;
    }
    if (!superType->IsETSObjectType() || !superType->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::CLASS) ||
        superType->AsETSObjectType()->HasTypeFlag(TypeFlag::ETS_ENUM)) {
        checker->LogError(diagnostic::EXTENDING_UTILITY_TYPE, {classDef->Ident()->Name()}, classDef->Super()->Start());
        type->SetSuperType(checker->GlobalETSObjectType());
        return true;
    }

    ETSObjectType *superObj = superType->AsETSObjectType();

    // struct node has class definition, too
    if (superObj->GetDeclNode()->Parent()->IsETSStructDeclaration()) {
        checker->LogError(diagnostic::EXTENDING_STRUCT, {classDef->Ident()->Name()}, classDef->Super()->Start());
    }

    if (superObj->GetDeclNode()->IsFinal()) {
        checker->LogError(diagnostic::EXTENDING_FINAL, {}, classDef->Super()->Start());
        /* It still makes sense to treat superObj as the supertype in future checking */
    }
    if (checker->GetSuperType(superObj) == nullptr && !superObj->IsGradual()) {
        superObj = checker->GlobalETSObjectType();
    }
    type->SetSuperType(superObj);
    type->AddObjectFlag(ETSObjectFlags::RESOLVED_SUPER);
    return true;
}

ETSObjectType *ETSChecker::GetSuperType(ETSObjectType *type)
{
    ComputeSuperType(this, type);
    if (type == GlobalETSObjectType()) {
        return GlobalETSObjectType();
    }
    return type->SuperType();
}

static bool ProcessTypeArguments(ETSObjectType *currentInterface, std::unordered_set<Type *> *extendsSet)
{
    bool isTypeArgumentsDiff = false;
    for (auto *typeArgument : currentInterface->TypeArguments()) {
        if (!typeArgument->IsETSAnyType()) {
            isTypeArgumentsDiff = extendsSet->insert(typeArgument).second || isTypeArgumentsDiff;
        }
    }
    return isTypeArgumentsDiff;
}

static bool ProcessInterfaceBaseTypesRecursively(ETSObjectType *currentInterface,
                                                 std::unordered_set<Type *> *extendsSet, ETSObjectType *&baseType,
                                                 bool isBaseTypeSame)
{
    auto const interfaceList = currentInterface->AsETSObjectType()->Interfaces();
    if (!interfaceList.empty()) {
        for (auto *interface : interfaceList) {
            auto *originalBaseType = interface->GetOriginalBaseType();
            bool flag = !extendsSet->insert(originalBaseType).second;
            if (baseType == nullptr && flag) {
                baseType = originalBaseType;
            }
            isBaseTypeSame = ProcessInterfaceBaseTypesRecursively(interface, extendsSet, baseType, isBaseTypeSame) &&
                             isBaseTypeSame && flag;
        }
    }
    return isBaseTypeSame;
}

ETSObjectType *ETSObjectType::ProcessInterfaceBaseType(std::unordered_set<Type *> *extendsSet)
{
    auto const interfaceList = this->AsETSObjectType()->Interfaces();
    bool isBaseTypeSame = true;
    bool isTypeArgumentsDiff = false;
    ETSObjectType *baseType = nullptr;
    if (interfaceList.empty()) {
        auto *originalBaseType = this->GetOriginalBaseType();
        isBaseTypeSame = isBaseTypeSame && !extendsSet->insert(originalBaseType).second;
        baseType = originalBaseType->AsETSObjectType();
    } else {
        isBaseTypeSame = ProcessInterfaceBaseTypesRecursively(this, extendsSet, baseType, isBaseTypeSame);
    }
    extendsSet->insert(this);
    if (this->GetBaseType() != nullptr) {
        isTypeArgumentsDiff = ProcessTypeArguments(this, extendsSet) || isTypeArgumentsDiff;
    }
    for (auto *interface : interfaceList) {
        isTypeArgumentsDiff = ProcessTypeArguments(interface, extendsSet) || isTypeArgumentsDiff;
    }
    extendsSet->erase(this);
    return isTypeArgumentsDiff && isBaseTypeSame ? baseType : nullptr;
}

void ETSChecker::ValidateImplementedInterface(ETSObjectType *type, Type *interface,
                                              std::unordered_set<Type *> *extendsSet, const lexer::SourcePosition &pos,
                                              bool isImplementsClause)
{
    ES2PANDA_ASSERT(interface != nullptr);
    if (interface->IsETSObjectType() && interface->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::CLASS)) {
        LogError(isImplementsClause ? diagnostic::NOT_INTERFACE : diagnostic::INTERFACE_EXTENDS_CLASS, {}, pos);
        return;
    }
    if (!interface->IsETSObjectType() || !interface->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::INTERFACE)) {
        LogError(diagnostic::NOT_INTERFACE, {}, pos);
        return;
    }
    ETSObjectType *baseType = interface->AsETSObjectType()->ProcessInterfaceBaseType(extendsSet);
    if (baseType != nullptr) {
        LogError(diagnostic::CONFLICTING_GENERIC_INTERFACE_IMPLS, {baseType}, pos);
        return;
    }

    GetInterfaces(interface->AsETSObjectType());
    auto *declNode = interface->AsETSObjectType()->GetDeclNode()->AsTSInterfaceDeclaration();
    if (declNode->TsType() != nullptr && declNode->TsType()->IsTypeError()) {
        return;
    }
    type->AddInterface(interface->AsETSObjectType());
}

void ETSChecker::GetInterfacesOfClass(ETSObjectType *type)
{
    if (type->HasObjectFlag(ETSObjectFlags::RESOLVED_INTERFACES)) {
        return;
    }

    const auto *declNode = type->GetDeclNode()->AsClassDefinition();

    std::unordered_set<Type *> extendsSet;
    for (auto *it : declNode->Implements()) {
        ValidateImplementedInterface(type, it->Expr()->AsTypeNode()->GetType(this), &extendsSet, it->Start(), true);
    }
    type->AddObjectFlag(ETSObjectFlags::RESOLVED_INTERFACES);
}

void ETSChecker::GetInterfacesOfInterface(ETSObjectType *type)
{
    if (type->HasObjectFlag(ETSObjectFlags::RESOLVED_INTERFACES)) {
        return;
    }

    auto *declNode = type->GetDeclNode()->AsTSInterfaceDeclaration();

    TypeStackElement tse(this, type, {{diagnostic::CYCLIC_INHERITANCE, {type->Name()}}}, declNode->Id()->Start());
    if (tse.HasTypeError()) {
        type->AddObjectFlag(ETSObjectFlags::RESOLVED_INTERFACES);
        declNode->SetTsType(GlobalTypeError());
        return;
    }

    std::unordered_set<Type *> extendsSet;
    for (auto *it : declNode->Extends()) {
        ValidateImplementedInterface(type, it->Expr()->AsTypeNode()->GetType(this), &extendsSet, it->Start(), false);
    }
    type->AddObjectFlag(ETSObjectFlags::RESOLVED_INTERFACES);
}

ArenaVector<ETSObjectType *> const &ETSChecker::GetInterfaces(ETSObjectType *type)
{
    ES2PANDA_ASSERT(type->GetDeclNode()->IsClassDefinition() || type->GetDeclNode()->IsTSInterfaceDeclaration());

    if (type->GetDeclNode()->IsClassDefinition()) {
        GetInterfacesOfClass(type);
    } else {
        GetInterfacesOfInterface(type);
    }

    return type->Interfaces();
}

std::pair<ArenaVector<Type *>, bool> ETSChecker::CreateUnconstrainedTypeParameters(
    ir::TSTypeParameterDeclaration const *typeParams)
{
    bool isValid = true;
    ArenaVector<Type *> result {ProgramAllocator()->Adapter()};
    checker::ScopeContext scopeCtx(this, typeParams->Scope());

    TypeSet typeParameterDecls {};

    for (auto *const typeParam : typeParams->Params()) {
        isValid &= CheckDefaultTypeParameter(typeParam, typeParameterDecls);
        result.emplace_back(SetUpParameterType(typeParam));
    }

    return {result, isValid};
}

bool ETSChecker::ValidateTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams)
{
    bool isValid = true;
    checker::ScopeContext scopeCtx(this, typeParams->Scope());
    if (!PrecheckTypeParameterConstraintCycles(typeParams)) {
        return false;
    }

    auto const localTypeParams = CollectLocalTypeParameters(typeParams);
    TypeParameterNodeMap paramByVar {};
    TypeParameterDependencyGraph dependencyGraph {};
    InitializeTypeParameterDependencyGraph(typeParams, paramByVar, dependencyGraph);

    for (auto *const typeParam : typeParams->Params()) {
        auto *const typeParamVariable = typeParam->Name()->Variable();
        auto dependencyGraphIt = dependencyGraph.find(typeParamVariable);
        if (dependencyGraphIt == dependencyGraph.end() || typeParam->Constraint() == nullptr) {
            continue;
        }

        CheckerStatus status = CheckerStatus::IN_INSTANCEOF_CONTEXT;
        status &= this->Context().Status();
        this->Context().Status() &= ~CheckerStatus::IN_INSTANCEOF_CONTEXT;
        auto *const constraintType = typeParam->Constraint()->GetType(this);
        this->Context().Status() |= status;
        // Validation should not leave partially resolved constraint types cached on the AST.
        // The real constraint setup runs later and must recompute types after dependency ordering
        // has been established.
        typeParam->Constraint()->CleanCheckInformation();

        if (constraintType != nullptr && constraintType->IsTypeError()) {
            isValid = false;
            continue;
        }

        CollectSemanticConstraintDependencies(constraintType, localTypeParams, dependencyGraphIt->second);
    }

    return DetectConstraintCycles(this, typeParams, dependencyGraph, paramByVar) && isValid;
}

bool ETSChecker::PrecheckTypeParameterConstraintCycles(ir::TSTypeParameterDeclaration const *typeParams)
{
    checker::ScopeContext scopeCtx(this, typeParams->Scope());
    auto const localTypeParams = CollectLocalTypeParameters(typeParams);
    TypeParameterNodeMap paramByVar {};
    TypeParameterDependencyGraph dependencyGraph {};
    InitializeTypeParameterDependencyGraph(typeParams, paramByVar, dependencyGraph);

    // Guard semantic validation and constraint setup with a lightweight AST-level cycle precheck first.
    // Self/indirect self dependencies must not be resolved via GetType(), otherwise
    // we can recurse before the later semantic validation gets a chance to report them.
    CollectSyntacticConstraintDependencies(typeParams, localTypeParams, dependencyGraph);
    return DetectConstraintCycles(this, typeParams, dependencyGraph, paramByVar);
}

void ETSChecker::AssignTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams)
{
    ConstraintCheckScope ctScope(this);
    // The type parameter might be used in the constraint, like 'K extend Comparable<K>',
    // so we need to create their type first, then set up the constraint
    for (auto *const param : typeParams->Params()) {
        SetUpTypeParameterConstraint(param);
    }
    ctScope.TryCheckConstraints();
}

bool ETSChecker::CheckDefaultTypeParameter(const ir::TSTypeParameter *param, TypeSet &typeParameterDecls)
{
    bool ok = true;
    const auto typeParamVar = param->Name()->Variable();
    if (typeParameterDecls.count(typeParamVar) != 0U) {
        LogError(diagnostic::DUPLICATE_TYPE_PARAM, {param->Name()->Name().Utf8()}, param->Start());
        return false;
    }

    std::function<void(ir::AstNode *)> checkDefault = [&typeParameterDecls, this, &checkDefault,
                                                       &ok](ir::AstNode *node) -> void {
        if (node->IsETSTypeReferencePart()) {
            ir::ETSTypeReferencePart *defaultTypePart = node->AsETSTypeReferencePart();
            if (defaultTypePart->Name()->IsTSQualifiedName()) {
                defaultTypePart->Name()->Check(this);
            }
            if (IsFixedArray(defaultTypePart) || IsValueArray(defaultTypePart)) {
                defaultTypePart->Check(this);
            }
            auto *const variable = defaultTypePart->GetIdent()->Variable();
            auto defaultType = variable == nullptr ? defaultTypePart->TsType() : variable->TsType();
            if (defaultType == nullptr && variable != nullptr &&
                (variable->Flags() & varbinder::VariableFlags::TYPE_PARAMETER) != 0U &&
                typeParameterDecls.count(variable) == 0U) {
                LogError(diagnostic::TYPE_PARAM_USE_BEFORE_DEFINE,
                         {defaultTypePart->Name()->AsIdentifier()->Name().Utf8()}, node->Start());
                variable->SetTsType(GlobalTypeError());
                ok = false;
            } else if (defaultType != nullptr && defaultType->IsTypeError()) {
                ok = false;
            }
        }
        node->Iterate(checkDefault);
    };

    if (param->DefaultType() != nullptr) {
        TypeStackElement tse(this, param->DefaultType(), {{diagnostic::TYPE_PARAM_CIRCULAR_DEFAULT_TYPE}},
                             param->DefaultType()->Start());
        if (tse.HasTypeError()) {
            return false;
        }

        param->DefaultType()->Iterate(checkDefault);
    }

    typeParameterDecls.emplace(typeParamVar);
    return ok;
}

void ETSChecker::SetUpReferencedTypeParameterConstraints(ir::TSTypeParameter *const param, ir::TypeNode *typeNode,
                                                         varbinder::Scope *paramScope, const TypeSet &localTypeParams)
{
    TypeParameterSet dependencies {};
    CollectConstraintDependencies(typeNode, localTypeParams, dependencies);
    for (auto *const dependencyVariable : dependencies) {
        if (dependencyVariable == param->Name()->Variable()) {
            continue;
        }

        auto *const found =
            paramScope->FindLocal(dependencyVariable->Name(), varbinder::ResolveBindingOptions::BINDINGS);
        if (found != nullptr && found->Declaration() != nullptr && found->Declaration()->Node()->IsTSTypeParameter()) {
            SetUpTypeParameterConstraint(found->Declaration()->Node()->AsTSTypeParameter());
        }
    }
}

void ETSChecker::SetUpDefaultTypeDependenciesIfNeeded(ir::TSTypeParameter *const param, ir::TypeNode *defaultType,
                                                      varbinder::Scope *paramScope, const TypeSet &localTypeParams)
{
    if (defaultType->IsETSTypeReference()) {
        const auto typeName = defaultType->AsETSTypeReference()->Part()->GetIdent()->Name();
        auto *found = paramScope->FindLocal(typeName, varbinder::ResolveBindingOptions::BINDINGS);
        if (found == nullptr) {
            SetUpReferencedTypeParameterConstraints(param, defaultType, paramScope, localTypeParams);
        }
        return;
    }

    SetUpReferencedTypeParameterConstraints(param, defaultType, paramScope, localTypeParams);
}

void ETSChecker::SetUpTypeParameterConstraint(ir::TSTypeParameter *const param)
{
    ETSTypeParameter *const paramType = param->Name()->Variable()->TsType()->AsETSTypeParameter();
    auto *const typeParamDecl = param->Parent()->AsTSTypeParameterDeclaration();
    auto *const paramScope = typeParamDecl->Scope();
    auto const localTypeParams = CollectLocalTypeParameters(typeParamDecl);

    if (param->Constraint() != nullptr) {
        SetUpReferencedTypeParameterConstraints(param, param->Constraint(), paramScope, localTypeParams);
        CheckerStatus status = CheckerStatus::IN_INSTANCEOF_CONTEXT;
        status &= this->Context().Status();
        this->Context().Status() &= ~CheckerStatus::IN_INSTANCEOF_CONTEXT;
        auto *constraintType = param->Constraint()->GetType(this);
        this->Context().Status() |= status;
        if (constraintType == paramType) {
            LogError(diagnostic::TYPE_PARAM_CIRCULAR_CONSTRAINT, {param->Name()->Name().Utf8()},
                     param->Constraint()->Start());
            constraintType = GlobalTypeError();
        }
        paramType->SetConstraintType(constraintType);
    } else {
        paramType->SetConstraintType(GlobalETSAnyType());
    }

    if (param->DefaultType() != nullptr) {
        SetUpDefaultTypeDependenciesIfNeeded(param, param->DefaultType(), paramScope, localTypeParams);
        // NOTE: #14993 ensure default matches constraint
        paramType->SetDefaultType(param->DefaultType()->GetType(this));
    }
}

ETSTypeParameter *ETSChecker::SetUpParameterType(ir::TSTypeParameter *const param)
{
    auto *const var = param->Name()->Variable();
    ES2PANDA_ASSERT(var != nullptr);

    if (var->TsType() != nullptr) {
        return var->TsType()->AsETSTypeParameter();
    }

    auto *const paramType = CreateTypeParameter();
    ES2PANDA_ASSERT(paramType != nullptr);
    paramType->AddTypeFlag(TypeFlag::GENERIC);
    paramType->SetDeclNode(param);
    paramType->SetVariable(param->Variable());
    // NOTE: #15026 recursive type parameter workaround
    paramType->SetConstraintType(GlobalETSAnyType());
    var->SetTsType(paramType);
    return paramType;
}

void ETSChecker::CreateTypeForClassOrInterfaceTypeParameters(ETSObjectType *type)
{
    if (type->HasObjectFlag(ETSObjectFlags::RESOLVED_TYPE_PARAMS)) {
        return;
    }

    ir::TSTypeParameterDeclaration *typeParams = type->GetDeclNode()->IsClassDefinition()
                                                     ? type->GetDeclNode()->AsClassDefinition()->TypeParams()
                                                     : type->GetDeclNode()->AsTSInterfaceDeclaration()->TypeParams();
    auto [typeParamTypes, ok] = CreateUnconstrainedTypeParameters(typeParams);
    type->SetTypeArguments(std::move(typeParamTypes));
    if (ok) {
        ok = ValidateTypeParameterConstraints(typeParams);
    }
    if (ok) {
        AssignTypeParameterConstraints(typeParams);
    }
    type->AddObjectFlag(ETSObjectFlags::RESOLVED_TYPE_PARAMS);
    type->AddObjectFlag(ETSObjectFlags::INCOMPLETE_INSTANTIATION);
}

static bool IsInInteropDeclProgram(ir::AstNode *node)
{
    while (node->Parent() != nullptr) {
        node = node->Parent();
    }
    return node->AsETSModule()->Program()->IsDeclForDynamicStaticInterop();
}

Type *ETSChecker::BuildBasicInterfaceProperties(ir::TSInterfaceDeclaration *interfaceDecl)
{
    auto *var = interfaceDecl->Id()->Variable();
    if (var == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    checker::ETSObjectType *interfaceType {};
    if (var->TsType() == nullptr) {
        interfaceType = CreateETSObjectTypeOrBuiltin(interfaceDecl, checker::ETSObjectFlags::INTERFACE);
        interfaceType->SetVariable(var);
        var->SetTsType(interfaceType);
        if (IsInInteropDeclProgram(interfaceDecl)) {
            interfaceType->AddObjectFlag(checker::ETSObjectFlags::GRADUAL);
        }
    } else if (var->TsType()->IsETSObjectType()) {
        interfaceType = var->TsType()->AsETSObjectType();
    } else {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }
    // NOTE(vpukhov): #31391 node type is not set

    // Save before we mess with savedContext.
    bool builtinsInitialized = HasStatus(CheckerStatus::BUILTINS_INITIALIZED);

    auto *enclosingClass = Context().ContainingClass();
    interfaceType->SetEnclosingType(enclosingClass);
    CheckerStatus newStatus = CheckerStatus::IN_INTERFACE;
    auto savedContext = checker::SavedCheckerContext(this, newStatus, interfaceType);
    ConstraintCheckScope ctScope(this);
    if (interfaceDecl->TypeParams() != nullptr) {
        interfaceType->AddTypeFlag(TypeFlag::GENERIC);
        CreateTypeForClassOrInterfaceTypeParameters(interfaceType);
    }

    GetInterfaces(interfaceType);
    if (!interfaceType->IsGradual()) {
        interfaceType->SetSuperType(GlobalETSObjectType());
    }
    ctScope.TryCheckConstraints();

    // Skip this check if the builtins are not initialized.
    // They will be initialized in different order,
    // and it is possible that the FunctionType interface is not yet created.
    if (builtinsInitialized) {  // NOTE(vpukhov): #31391
        CheckInterfaceFunctions(interfaceType);
        CheckInheritedExplicitOverloadRedeclarationRequirement(interfaceType);
    }
    CheckInterfaceAnnotations(interfaceDecl);

    return interfaceType;
}

void ETSChecker::CheckDynamicInheritanceAndImplement(ETSObjectType *const interfaceOrClassType)
{
    auto getTypeString = [](ETSObjectType *type) { return type->IsInterface() ? "interface" : "class"; };
    auto extendsOrImplements = [](ETSObjectType *type) { return type->IsInterface() ? "extends" : "implements"; };
    auto isFromDynamicDecl = [](ETSObjectType *type) {
        auto declNode = type->GetDeclNode();
        if (declNode->IsTSInterfaceDeclaration()) {
            return declNode->AsTSInterfaceDeclaration()->Language().IsDynamic();
        }
        if (declNode->IsClassDefinition()) {
            return declNode->AsClassDefinition()->Language().IsDynamic();
        }
        return false;
    };
    if (isFromDynamicDecl(interfaceOrClassType)) {
        return;
    }
    for (ETSObjectType *interType : interfaceOrClassType->Interfaces()) {
        if (isFromDynamicDecl(interType)) {
            LogError(diagnostic::INTERFACE_OR_CLASS_CANNOT_IMPL_OR_EXTEND_DYNAMIC,
                     {getTypeString(interfaceOrClassType), interfaceOrClassType->Name(),
                      extendsOrImplements(interfaceOrClassType), getTypeString(interType), interType->Name()},
                     interfaceOrClassType->GetDeclNode()->Start());
        }
    }
    if (interfaceOrClassType->SuperType() != nullptr && isFromDynamicDecl(interfaceOrClassType->SuperType())) {
        LogError(diagnostic::INTERFACE_OR_CLASS_CANNOT_IMPL_OR_EXTEND_DYNAMIC,
                 {getTypeString(interfaceOrClassType), interfaceOrClassType->Name(), "extends",
                  getTypeString(interfaceOrClassType->SuperType()), interfaceOrClassType->SuperType()->Name()},
                 interfaceOrClassType->GetDeclNode()->Start());
    }
}

Type *ETSChecker::BuildBasicClassProperties(ir::ClassDefinition *classDef)
{
    if (classDef->IsFinal() && classDef->IsAbstract()) {
        LogError(diagnostic::ABSTRACT_IS_FINAL, {}, classDef->Start());
    }

    auto *var = classDef->Ident()->Variable();
    if (var == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    checker::ETSObjectType *classType {};
    if (var->TsType() == nullptr) {
        classType = CreateETSObjectTypeOrBuiltin(classDef, checker::ETSObjectFlags::CLASS);
        classType->SetVariable(var);
        var->SetTsType(classType);
        if (classDef->IsAbstract()) {
            classType->AddObjectFlag(checker::ETSObjectFlags::ABSTRACT);
        }
        if (IsInInteropDeclProgram(classDef)) {
            classType->AddObjectFlag(checker::ETSObjectFlags::GRADUAL);
        }
    } else if (var->TsType()->IsETSObjectType()) {
        classType = var->TsType()->AsETSObjectType();
    } else {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    classDef->SetTsType(classType);  // NOTE(vpukhov): #31391 type is set

    ConstraintCheckScope ctScope(this);
    if (classDef->TypeParams() != nullptr) {
        classType->AddTypeFlag(TypeFlag::GENERIC);
        CreateTypeForClassOrInterfaceTypeParameters(classType);
    }

    auto *enclosingClass = Context().ContainingClass();
    classType->SetEnclosingType(enclosingClass);
    CheckerStatus newStatus = CheckerStatus::IN_CLASS;

    if (classDef->IsInner()) {
        newStatus |= CheckerStatus::INNER_CLASS;
        classType->AddObjectFlag(checker::ETSObjectFlags::INNER);
    }

    auto savedContext = checker::SavedCheckerContext(this, newStatus, classType);

    if (!classType->HasObjectFlag(ETSObjectFlags::RESOLVED_SUPER)) {
        GetSuperType(classType);
        GetInterfaces(classType);
    }
    ctScope.TryCheckConstraints();
    CheckClassAnnotations(classDef);
    return classType;
}

static void ResolveDeclaredFieldsOfObject(ETSChecker *checker, const ETSObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceFieldScope()->Bindings()) {
        (void)_;
        ES2PANDA_ASSERT(it->Declaration()->Node()->IsClassProperty());
        auto *classProp = it->Declaration()->Node()->AsClassProperty();
        it->AddFlag(checker->GetAccessFlagFromNode(classProp));
        type->AddProperty<PropertyType::INSTANCE_FIELD>(it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticFieldScope()->Bindings()) {
        (void)_;
        ES2PANDA_ASSERT(it->Declaration()->Node()->IsClassProperty());
        auto *classProp = it->Declaration()->Node()->AsClassProperty();
        it->AddFlag(checker->GetAccessFlagFromNode(classProp));
        type->AddProperty<PropertyType::STATIC_FIELD>(it->AsLocalVariable());
    }
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
static void ResolveDeclaredMethodsOfObject(ETSChecker *checker, const ETSObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceMethodScope()->Bindings()) {
        (void)_;
        if (it->Declaration()->Node()->IsMethodDefinition()) {
            auto *method = it->Declaration()->Node()->AsMethodDefinition();
            auto *function = method->Function();
            ES2PANDA_ASSERT(function != nullptr);
            if (function->IsProxy()) {
                continue;
            }

            it->AddFlag(checker->GetAccessFlagFromNode(method));
            auto *funcType = checker->BuildMethodSignature(method);
            if (!funcType->IsTypeError()) {
                funcType->SetVariable(it);
            }
            it->SetTsType(funcType);
            method->SetTsType(funcType);
            type->AddProperty<PropertyType::INSTANCE_METHOD>(it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            type->AddProperty<PropertyType::INSTANCE_METHOD>(it->AsLocalVariable());
        } else {
            ES2PANDA_UNREACHABLE();
        }
    }

    for (auto &[_, it] : scope->StaticMethodScope()->Bindings()) {
        (void)_;
        if (it->Declaration()->Node()->IsMethodDefinition()) {
            auto *method = it->Declaration()->Node()->AsMethodDefinition();
            auto *function = method->Function();
            ES2PANDA_ASSERT(function != nullptr);
            if (function->IsProxy()) {
                continue;
            }

            it->AddFlag(checker->GetAccessFlagFromNode(method));
            auto *funcType = checker->BuildMethodSignature(method);
            if (!funcType->IsTypeError()) {
                funcType->SetVariable(it);
            }
            it->SetTsType(funcType);
            method->SetTsType(funcType);

            if (method->IsConstructor() && funcType->IsETSFunctionType()) {
                type->AddConstructSignature(funcType->AsETSFunctionType()->CallSignatures());
                continue;
            }

            type->AddProperty<PropertyType::STATIC_METHOD>(it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            type->AddProperty<PropertyType::STATIC_METHOD>(it->AsLocalVariable());
        } else {
            continue;
        }
    }
}

static void ResolveDeclaredDeclsOfObject(ETSChecker *checker, const ETSObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceDeclScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        type->AddProperty<PropertyType::INSTANCE_DECL>(it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticDeclScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        type->AddProperty<PropertyType::STATIC_DECL>(it->AsLocalVariable());
    }
    for (auto &[_, it] : scope->TypeAliasScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        type->AddProperty<PropertyType::STATIC_DECL>(it->AsLocalVariable());
    }
}

void ETSChecker::ResolveDeclaredMembersOfObject(const Type *type)
{
    if (!type->IsETSObjectType() || type->AsETSObjectType()->IsPropertiesInstantiated()) {
        return;
    }

    auto *objectType = type->AsETSObjectType();
    auto *declNode = objectType->GetDeclNode();

    // Note: the DeclNode of ETSStringLiteralType is totally the same as its super type: `ETSObjectType-String`.
    if (objectType->IsETSStringLiteralType() || declNode == nullptr ||
        !(declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration())) {
        return;
    }

    if (objectType->IsGeneric() && objectType != objectType->GetOriginalBaseType()) {
        const auto *baseType = objectType->GetOriginalBaseType();
        auto *baseDeclNode = baseType->GetDeclNode();
        checker::CheckerStatus baseStatus = baseDeclNode->IsTSInterfaceDeclaration()
                                                ? checker::CheckerStatus::IN_INTERFACE
                                                : checker::CheckerStatus::IN_CLASS;
        auto baseScope = baseDeclNode->IsTSInterfaceDeclaration() ? baseDeclNode->AsTSInterfaceDeclaration()->Scope()
                                                                  : baseDeclNode->AsClassDefinition()->Scope();
        auto savedContext = checker::SavedCheckerContext(this, baseStatus, baseType);
        checker::ScopeContext scopeCtx(this, baseScope);
        ResolveDeclaredMembersOfObject(baseType);
        return;
    }

    checker::CheckerStatus status =
        declNode->IsTSInterfaceDeclaration() ? checker::CheckerStatus::IN_INTERFACE : checker::CheckerStatus::IN_CLASS;
    auto *scope = declNode->IsTSInterfaceDeclaration() ? declNode->AsTSInterfaceDeclaration()->Scope()
                                                       : declNode->AsClassDefinition()->Scope();
    auto savedContext = checker::SavedCheckerContext(this, status, objectType);
    checker::ScopeContext scopeCtx(this, scope);

    ResolveDeclaredDeclsOfObject(this, objectType, scope->AsClassScope());
    ResolveDeclaredFieldsOfObject(this, objectType, scope->AsClassScope());
    ResolveDeclaredMethodsOfObject(this, objectType, scope->AsClassScope());
}

std::vector<Signature *> ETSChecker::CollectAbstractSignaturesFromObject(const ETSObjectType *objType)
{
    std::vector<Signature *> abstracts;
    for (const auto &prop : objType->Methods()) {
        if (prop->Declaration()->Node()->IsOverloadDeclaration()) {
            continue;
        }

        GetTypeOfVariable(prop);

        if (!prop->TsType()->IsETSFunctionType()) {
            continue;
        }

        for (auto *sig : prop->TsType()->AsETSFunctionType()->CallSignatures()) {
            if (sig->HasSignatureFlag(SignatureFlags::ABSTRACT) && !sig->HasSignatureFlag(SignatureFlags::PRIVATE)) {
                abstracts.push_back(sig);
            }
        }
    }

    return abstracts;
}

void ETSChecker::CreateFunctionTypesFromAbstracts(const std::vector<Signature *> &abstracts,
                                                  std::vector<ETSFunctionType *> *target)
{
    for (auto *it : abstracts) {
        auto name = it->Function()->Id()->Name();
        auto *found = FindFunctionInVectorGivenByName(name, *target);
        if (found != nullptr) {
            found->AddCallSignature(it);
        } else {
            target->push_back(CreateETSMethodType(name, {{it}, ProgramAllocator()->Adapter()}));
        }
    }
}

void ETSChecker::ComputeAbstractsFromInterface(ETSObjectType *interfaceType)
{
    auto &cachedComputedAbstracts = GetCachedComputedAbstracts();
    auto cached = cachedComputedAbstracts.find(interfaceType);
    if (cached != cachedComputedAbstracts.end()) {
        return;
    }

    for (auto *it : interfaceType->Interfaces()) {
        ComputeAbstractsFromInterface(it);
    }

    std::vector<ETSFunctionType *> merged;
    CreateFunctionTypesFromAbstracts(CollectAbstractSignaturesFromObject(interfaceType), &merged);
    std::unordered_set<ETSObjectType *> abstractInheritanceTarget;

    for (auto *interface : interfaceType->Interfaces()) {
        auto found = cachedComputedAbstracts.find(interface);
        ES2PANDA_ASSERT(found != cachedComputedAbstracts.end());

        if (!abstractInheritanceTarget.insert(found->first).second) {
            continue;
        }

        MergeComputedAbstracts(merged, found->second.first);

        for (auto *base : found->second.second) {
            abstractInheritanceTarget.insert(base);
        }
    }

    cachedComputedAbstracts.insert({interfaceType, {merged, abstractInheritanceTarget}});
}

std::vector<ETSFunctionType *> &ETSChecker::GetAbstractsForClass(ETSObjectType *classType)
{
    std::vector<ETSFunctionType *> merged;
    CreateFunctionTypesFromAbstracts(CollectAbstractSignaturesFromObject(classType), &merged);

    std::unordered_set<ETSObjectType *> abstractInheritanceTarget;
    if (classType->SuperType() != nullptr) {
        auto base = GetCachedComputedAbstracts().find(classType->SuperType());
        ES2PANDA_ASSERT(base != GetCachedComputedAbstracts().end());
        MergeComputedAbstracts(merged, base->second.first);

        abstractInheritanceTarget.insert(base->first);
        for (auto *it : base->second.second) {
            abstractInheritanceTarget.insert(it);
        }
    }

    for (auto *it : classType->Interfaces()) {
        ComputeAbstractsFromInterface(it);
        auto found = GetCachedComputedAbstracts().find(it);
        ES2PANDA_ASSERT(found != GetCachedComputedAbstracts().end());

        if (!abstractInheritanceTarget.insert(found->first).second) {
            continue;
        }

        MergeComputedAbstracts(merged, found->second.first);

        for (auto *interface : found->second.second) {
            abstractInheritanceTarget.insert(interface);
        }
    }

    return GetCachedComputedAbstracts().insert({classType, {merged, abstractInheritanceTarget}}).first->second.first;
}

static bool DoObjectImplementInterface(const ETSObjectType *interfaceType, const ETSObjectType *target,
                                       const ETSChecker *checker)
{
    auto &interfaces = interfaceType->Interfaces();
    return std::any_of(interfaces.begin(), interfaces.end(), [&target, checker](auto *it) {
        return it->IsSameBasedGeneric(checker->Relation(), target) || DoObjectImplementInterface(it, target, checker);
    });
}

static bool CheckIfInterfaceCanBeFoundOnDifferentPaths(const ETSObjectType *classType,
                                                       const ETSObjectType *interfaceType, const ETSChecker *checker)
{
    return std::count_if(classType->Interfaces().begin(), classType->Interfaces().end(),
                         [&interfaceType, checker](auto *it) {
                             return DoObjectImplementInterface(it, interfaceType, checker);
                         }) == 1;
}

void ETSChecker::GetInterfacesOfClass(ETSObjectType *type, ArenaVector<ETSObjectType *> &interfaces)
{
    for (auto &classInterface : type->Interfaces()) {
        if (std::find(interfaces.begin(), interfaces.end(), classInterface) == interfaces.end()) {
            interfaces.emplace_back(classInterface);
            GetInterfacesOfClass(classInterface, interfaces);
        }
    }
}

static bool AreOverrideCompatible(ETSChecker *checker, Signature *const s1, Signature *const s2)
{
    // Two functions, methods or constructors M and N have the same signature if
    // their names and type parameters (if any) are the same, and their formal parameter
    // types are also the same (after the formal parameter types of N are adapted to the type parameters of M).
    // Signatures s1 and s2 are override-equivalent only if s1 and s2 are the same.
    if (s1->Function()->Id()->Name() != s2->Function()->Id()->Name()) {
        return false;
    }

    SavedTypeRelationFlagsContext savedFlagsCtx(checker->Relation(), TypeRelationFlag::OVERRIDING_CONTEXT);
    return checker->Relation()->SignatureIsSupertypeOf(s1, s2);
}

void ETSChecker::CheckIfOverrideIsValidInInterface(ETSObjectType *classType, Signature *sig, Signature *sigFunc)
{
    bool throwError = false;
    if (AreOverrideCompatible(this, sigFunc, sig) && sigFunc->Function()->IsStatic() == sig->Function()->IsStatic()) {
        SavedTypeRelationFlagsContext const savedFlags(Relation(), TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
        // optional property has no ABSTRACT flag, and abstract method may not has GETTER_OR_SETTER flag
        if (sig->HasSignatureFlag(SignatureFlags::ABSTRACT | SignatureFlags::GETTER_OR_SETTER) ||
            sigFunc->HasSignatureFlag(SignatureFlags::ABSTRACT | SignatureFlags::GETTER_OR_SETTER)) {
            return;
        }
        if (CheckIfInterfaceCanBeFoundOnDifferentPaths(classType, sigFunc->Owner(), this) &&
            (Relation()->IsSupertypeOf(sigFunc->Owner(), sig->Owner()) ||
             Relation()->IsSupertypeOf(sig->Owner(), sigFunc->Owner()))) {
            return;
        }
        throwError = true;
    } else if (sigFunc->Function()->IsStatic() == sig->Function()->IsStatic()) {
        Relation()->Result(false);
        SavedTypeRelationFlagsContext savedFlagsCtx(Relation(), TypeRelationFlag::NO_RETURN_TYPE_CHECK);

        Relation()->SignatureIsIdenticalTo(sig, sigFunc);
        if ((Relation()->IsTrue() &&
             (sig->GetSignatureInfo()->restVar == nullptr) == (sigFunc->GetSignatureInfo()->restVar == nullptr)) ||
            (HasSameAssemblySignature(sigFunc, sig))) {
            throwError = true;
        }
    }
    if (throwError) {
        if (sigFunc->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) &&
            sig->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
            LogError(diagnostic::INTERFACE_PROPERTY_COLLISION,
                     {sig->Function()->Id()->Name(), sig->Owner()->Name(), sigFunc->Owner()->Name()},
                     classType->GetDeclNode()->Start());
        } else {
            DiagnosticEngine().LogDiagnostic(diagnostic::INTERFACE_METHOD_COLLISION,
                                             util::DiagnosticMessageParams {sig->Function()->Id()->Name(),
                                                                            sig->Owner()->Name(),
                                                                            sigFunc->Owner()->Name()},
                                             classType->GetDeclNode()->Start());
        }
    }
}

void ETSChecker::CheckFunctionRedeclarationInInterface(ETSObjectType *classType,
                                                       ArenaVector<Signature *> &similarSignatures, Signature *sigFunc)
{
    for (auto *const sig : similarSignatures) {
        if (sig == sigFunc) {
            return;
        }
        ES2PANDA_ASSERT(sigFunc != nullptr);
        if (sigFunc->Function()->Id()->Name() == sig->Function()->Id()->Name()) {
            bool isSigFuncProp = sigFunc->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
            bool isSigProp = sig->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
            if (isSigFuncProp != isSigProp) {
                auto prop = isSigFuncProp ? sigFunc : sig;
                auto method = isSigFuncProp ? sig : sigFunc;
                LogError(diagnostic::METHOD_OVERLOAD_PROPERTY,
                         {method->Function()->Id()->Name(), method->Owner()->Name(), prop->Function()->Id()->Name(),
                          prop->Owner()->Name()},
                         classType->GetDeclNode()->Start());
                continue;
            }
            if (classType->IsSameBasedGeneric(Relation(), sig->Owner())) {
                return;
            }
            if (Relation()->IsIdenticalTo(sig->Owner(), sigFunc->Owner())) {
                continue;
            }
            CheckIfOverrideIsValidInInterface(classType, sig, sigFunc);
        }
    }

    similarSignatures.push_back(sigFunc);
}

static void CallRedeclarationCheckForCorrectSignature(ir::MethodDefinition *method, ETSFunctionType *funcType,
                                                      ArenaVector<Signature *> &similarSignatures,
                                                      ETSObjectType *classType, ETSChecker *checker)
{
    ir::ScriptFunction *func = method->Function();
    ES2PANDA_ASSERT(func != nullptr);
    if (!func->IsAbstract() && !func->IsSetter() && !func->IsGetter()) {
        auto *sigFunc = funcType->FindSignature(func);
        checker->CheckFunctionRedeclarationInInterface(classType, similarSignatures, sigFunc);
    } else if (!classType->IsPartial() && classType->IsInterface() && !func->IsExternal()) {
        auto *sigFunc = funcType->FindSignature(func);
        checker->CheckFunctionRedeclarationInInterface(classType, similarSignatures, sigFunc);
    }
}

void ETSChecker::CheckInterfaceFunctions(ETSObjectType *classType)
{
    ArenaVector<ETSObjectType *> interfaces(ProgramAllocator()->Adapter());
    ArenaVector<Signature *> similarSignatures(ProgramAllocator()->Adapter());
    interfaces.emplace_back(classType);
    GetInterfacesOfClass(classType, interfaces);

    for (auto *const &interface : interfaces) {
        for (auto *const &prop : interface->Methods()) {
            if (prop->Declaration()->Node()->IsOverloadDeclaration()) {
                continue;
            }

            ir::MethodDefinition *node = prop->Declaration()->Node()->AsMethodDefinition();
            AddAccessorFlagsForOptionalPropInterface(classType, interface, node);
            if (prop->TsType()->IsTypeError()) {
                continue;
            }
            auto *funcType = prop->TsType()->AsETSFunctionType();
            CallRedeclarationCheckForCorrectSignature(node, funcType, similarSignatures, classType, this);
            for (auto *const &overload : node->Overloads()) {
                CallRedeclarationCheckForCorrectSignature(overload, funcType, similarSignatures, classType, this);
            }
        }
    }
}

/// Traverse the interface inheritance tree and collects implemented methods
void ETSChecker::CollectImplementedMethodsFromInterfaces(ETSObjectType *classType,
                                                         std::vector<Signature *> *implementedSignatures,
                                                         std::vector<ETSFunctionType *> *optionalProps,
                                                         const std::vector<ETSFunctionType *> &abstractsToBeImplemented)
{
    std::vector<ETSObjectType *> collectedInterfaces;

    for (auto &classInterface : classType->Interfaces()) {
        collectedInterfaces.emplace_back(classInterface);
    }

    size_t index = 0;

    while (index < collectedInterfaces.size()) {
        for (const auto &prop : collectedInterfaces[index]->Methods()) {
            GetTypeOfVariable(prop);
            for (auto &it : abstractsToBeImplemented) {
                AddImplementedSignature(implementedSignatures, prop, it);
            }
            AddOptionalProps(optionalProps, prop);
        }

        for (auto &currentInterfaceChild : collectedInterfaces[index]->Interfaces()) {
            collectedInterfaces.emplace_back(currentInterfaceChild);
        }

        index++;
    }
}

void ETSChecker::ValidateAbstractSignature(std::vector<ETSFunctionType *>::iterator &it,
                                           std::vector<ETSFunctionType *> &abstractsToBeImplemented,
                                           const std::vector<Signature *> &implementedSignatures,
                                           bool &functionOverridden, Accessor &isGetSetExternal)
{
    for (auto abstractSignature = (*it)->CallSignatures().begin();
         abstractSignature != (*it)->CallSignatures().end();) {
        bool foundSignature = false;
        isGetSetExternal.isGetter = (*abstractSignature)->HasSignatureFlag(SignatureFlags::GETTER);
        isGetSetExternal.isSetter = (*abstractSignature)->HasSignatureFlag(SignatureFlags::SETTER);
        isGetSetExternal.isExternal = (*abstractSignature)->Function()->IsExternal();
        for (auto *const implemented : implementedSignatures) {
            if (implemented->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
                implemented->OwnerVar()->Declaration()->Node()->Check(this);
            }
            Signature *substImplemented = AdjustForTypeParameters(*abstractSignature, implemented);

            if (substImplemented == nullptr) {
                continue;
            }

            if (!AreOverrideCompatible(this, *abstractSignature, substImplemented) ||
                !IsReturnTypeSubstitutable(substImplemented, *abstractSignature)) {
                continue;
            }

            if ((*it)->CallSignatures().size() > 1) {
                abstractSignature = (*it)->CallSignatures().erase(abstractSignature);
                foundSignature = true;
            } else {
                it = abstractsToBeImplemented.erase(it);
                functionOverridden = true;
            }

            break;
        }

        if (functionOverridden) {
            break;
        }

        if (!foundSignature) {
            ++abstractSignature;
        }
    }
}

void ETSChecker::ValidateNonOverriddenFunction(ETSObjectType *classType, std::vector<ETSFunctionType *>::iterator &it,
                                               std::vector<ETSFunctionType *> &abstractsToBeImplemented,
                                               bool &functionOverridden, const Accessor &isGetSet)
{
    auto superClassType = classType->SuperType();
    while (!functionOverridden && superClassType != nullptr) {
        for (auto *field : superClassType->Fields()) {
            if (field->Declaration()->Node()->AsClassProperty()->IsStatic() || field->Name() != (*it)->Name() ||
                field->HasFlag(varbinder::VariableFlags::PRIVATE)) {
                continue;
            }

            if (ReportInterfaceAccessorTypeMismatchIfNeeded(*it, (*it)->Name(),
                                                            field->Declaration()->Node()->Start())) {
                it = abstractsToBeImplemented.erase(it);
                functionOverridden = true;
                break;
            }

            auto *newProp =
                field->Declaration()->Node()->Clone(ProgramAllocator(), classType->GetDeclNode())->AsClassProperty();
            newProp->AddModifier(ir::ModifierFlags::SUPER_OWNER);
            newProp->AddModifier(isGetSet.isGetter && isGetSet.isSetter ? ir::ModifierFlags::GETTER_SETTER
                                 : isGetSet.isGetter                    ? ir::ModifierFlags::GETTER
                                                                        : ir::ModifierFlags::SETTER);
            auto *newFieldDecl = ProgramAllocator()->New<varbinder::LetDecl>(newProp->Key()->AsIdentifier()->Name());
            newFieldDecl->BindNode(newProp);

            auto newFieldVar = classType->GetDeclNode()
                                   ->Scope()
                                   ->AsClassScope()
                                   ->InstanceFieldScope()
                                   ->AddDecl(ProgramAllocator(), newFieldDecl, ScriptExtension::ETS)
                                   ->AsLocalVariable();
            newFieldVar->AddFlag(varbinder::VariableFlags::PROPERTY);
            newFieldVar->AddFlag(varbinder::VariableFlags::PUBLIC);
            classType->AddProperty<PropertyType::INSTANCE_FIELD>(newFieldVar);
            it = abstractsToBeImplemented.erase(it);
            functionOverridden = true;
            break;
        }

        superClassType = superClassType->SuperType();
    }
}

void ETSChecker::ApplyModifiersAndRemoveImplementedAbstracts(std::vector<ETSFunctionType *>::iterator &it,
                                                             std::vector<ETSFunctionType *> &abstractsToBeImplemented,
                                                             ETSObjectType *classType, bool &functionOverridden,
                                                             const Accessor &isGetSetExternal)
{
    for (auto *field : classType->Fields()) {
        if (field->Declaration()->Node()->AsClassProperty()->IsStatic()) {
            continue;
        }

        if (field->Name() == (*it)->Name()) {
            if (ReportInterfaceAccessorTypeMismatchIfNeeded(*it, (*it)->Name(),
                                                            field->Declaration()->Node()->Start())) {
                // Spec 9.3.2: class field cannot implement interface property when getter/setter types differ.
                it = abstractsToBeImplemented.erase(it);
                functionOverridden = true;
                break;
            }

            field->Declaration()->Node()->AddModifier(isGetSetExternal.isGetter && isGetSetExternal.isSetter
                                                          ? ir::ModifierFlags::GETTER_SETTER
                                                      : isGetSetExternal.isGetter ? ir::ModifierFlags::GETTER
                                                                                  : ir::ModifierFlags::SETTER);
            it = abstractsToBeImplemented.erase(it);
            functionOverridden = true;
            break;
        }
    }
}

static bool IsPropertyOptional(ir::ClassProperty *prop)
{
    if (prop->IsOptionalDeclaration()) {
        return true;
    }

    // Check if property type includes undefined (indicating optional)
    auto typeAnno = prop->TypeAnnotation();
    if (typeAnno == nullptr || !typeAnno->IsETSUnionType()) {
        return false;
    }

    auto unionTypeAnno = typeAnno->AsETSUnionType();
    for (auto *typeNode : unionTypeAnno->Types()) {
        if (typeNode->IsETSUndefinedType()) {
            return true;
        }
    }
    return false;
}

void ETSChecker::ValidateOptionalPropOverriding(const std::vector<ETSFunctionType *> &optionalProps,
                                                ETSObjectType *classType)
{
    if (optionalProps.empty()) {
        return;
    }

    for (auto *prop : optionalProps) {
        for (auto *field : classType->Fields()) {
            auto classProp = field->Declaration()->Node()->AsClassProperty();
            if (classProp->IsStatic()) {
                continue;
            }

            if (field->Name() == prop->Name() && !IsPropertyOptional(classProp)) {
                LogError(diagnostic::IFACE_INVALID_OVERRIDE,
                         {field->Name(), classType->Name(),
                          util::Helpers::GetContainingObjectName(prop->Variable()->Declaration()->Node())},
                         field->Declaration()->Node()->Start());
                return;
            }
        }
    }
}

void ETSChecker::ValidateAbstractMethodsToBeImplemented(std::vector<ETSFunctionType *> &abstractsToBeImplemented,
                                                        ETSObjectType *classType,
                                                        const std::vector<Signature *> &implementedSignatures)
{
    SavedTypeRelationFlagsContext savedFlagsCtx(Relation(), TypeRelationFlag::NO_RETURN_TYPE_CHECK);
    for (auto it = abstractsToBeImplemented.begin(); it != abstractsToBeImplemented.end();) {
        bool functionOverridden = false;
        Accessor isGetSetExternal;

        ValidateAbstractSignature(it, abstractsToBeImplemented, implementedSignatures, functionOverridden,
                                  isGetSetExternal);

        if (functionOverridden) {
            continue;
        }

        if (!isGetSetExternal.isGetter && !isGetSetExternal.isSetter) {
            it++;
            continue;
        }

        ApplyModifiersAndRemoveImplementedAbstracts(it, abstractsToBeImplemented, classType, functionOverridden,
                                                    isGetSetExternal);

        if (functionOverridden) {
            continue;
        }

        ValidateNonOverriddenFunction(classType, it, abstractsToBeImplemented, functionOverridden, isGetSetExternal);

        if (!functionOverridden) {
            it++;
        }
    }
}

void ETSChecker::MaybeReportErrorsForOverridingValidation(std::vector<ETSFunctionType *> &abstractsToBeImplemented,
                                                          ETSObjectType *classType, const lexer::SourcePosition &pos,
                                                          bool reportError)
{
    if (!abstractsToBeImplemented.empty() && reportError) {
        auto unimplementedSignature = abstractsToBeImplemented.front()->CallSignatures().front();
        auto containingObjectName = GetContainingObjectNameFromSignature(unimplementedSignature);
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::DEFAULT)) {
            return;
        }
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::GETTER)) {
            LogError(diagnostic::GETTER_MISSING_IMPL,
                     {classType->Name(), unimplementedSignature->Function()->Id()->Name(), containingObjectName}, pos);
            return;
        }
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::SETTER)) {
            LogError(diagnostic::SETTER_MISSING_IMPL,
                     {classType->Name(), unimplementedSignature->Function()->Id()->Name(), containingObjectName}, pos);
            return;
        }
        LogError(diagnostic::MISSING_OVERRIDE_OF_ABSTRACT_METH,
                 {classType->Name(), unimplementedSignature->Function()->Id()->Name(), unimplementedSignature,
                  containingObjectName},
                 pos);
    }
}

void ETSChecker::AddAccessorFlagsForOptionalPropInterface(ETSObjectType *classType, ETSObjectType *interfaceType,
                                                          ir::MethodDefinition *ifaceMethod)
{
    // Since optional properties in interface have default implementation,
    // Getter/Setter flags need manually add to class field to ensure correct overriding.
    if (ifaceMethod->IsAbstract() || ifaceMethod->Function()->Body() == nullptr || classType == interfaceType) {
        return;
    }

    for (auto *field : classType->Fields()) {
        if (field->Declaration()->Node()->AsClassProperty()->IsStatic()) {
            continue;
        }

        if (field->Name() == ifaceMethod->Id()->Name()) {
            auto flags = ifaceMethod->IsGetter() ? ir::ModifierFlags::GETTER : ir::ModifierFlags::SETTER;
            field->Declaration()->Node()->AddModifier(flags);
            break;
        }
    }
}

void ETSChecker::ValidateOverriding(ETSObjectType *classType, const lexer::SourcePosition &pos)
{
    if (GetCachedComputedAbstracts().find(classType) != GetCachedComputedAbstracts().end()) {
        return;
    }

    bool throwError = true;
    if (classType->HasObjectFlag(ETSObjectFlags::ABSTRACT)) {
        throwError = false;
    }

    if (classType->SuperType() != nullptr) {
        ValidateOverriding(classType->SuperType(), classType->SuperType()->GetDeclNode()->Start());
    }

    auto &abstractsToBeImplemented = GetAbstractsForClass(classType);
    std::vector<Signature *> implementedSignatures;
    // Collect optional properties in interface to ensure correct overriding.
    std::vector<ETSFunctionType *> optionalProps;
    // Since interfaces can define function bodies we have to collect the implemented ones first
    CollectImplementedMethodsFromInterfaces(classType, &implementedSignatures, &optionalProps,
                                            abstractsToBeImplemented);
    CheckInterfaceFunctions(classType);

    auto *superIter = classType;
    do {
        for (auto &it : abstractsToBeImplemented) {
            for (const auto &prop : superIter->Methods()) {
                GetTypeOfVariable(prop);
                AddImplementedSignature(&implementedSignatures, prop, it);
            }
        }
        superIter = superIter->SuperType();
    } while (superIter != nullptr);
    ValidateAbstractMethodsToBeImplemented(abstractsToBeImplemented, classType, implementedSignatures);
    ValidateOptionalPropOverriding(optionalProps, classType);
    MaybeReportErrorsForOverridingValidation(abstractsToBeImplemented, classType, pos, throwError);
}

void ETSChecker::AddOptionalProps(std::vector<ETSFunctionType *> *optionalProps, varbinder::LocalVariable *function)
{
    if (!function->TsType()->IsETSFunctionType()) {
        return;
    }
    auto functionType = function->TsType()->AsETSFunctionType();
    for (auto signature : functionType->CallSignatures()) {
        if (signature->Function()->IsAbstract() || signature->Function()->IsStatic()) {
            continue;
        }

        // If getter or setter has implementation in interface, it must be transformed from optional properties.
        if (signature->Function()->IsGetter() || signature->Function()->IsSetter()) {
            optionalProps->emplace_back(functionType);
            break;
        }
    }
}

void ETSChecker::AddImplementedSignature(std::vector<Signature *> *implementedSignatures,
                                         varbinder::LocalVariable *function, ETSFunctionType *it)
{
    if (!function->TsType()->IsETSFunctionType()) {
        return;
    }

    for (auto signature : function->TsType()->AsETSFunctionType()->CallSignatures()) {
        if (signature->Function()->IsAbstract() || signature->Function()->IsStatic()) {
            continue;
        }

        if (signature->Function()->Id()->Name() == it->Name()) {
            implementedSignatures->emplace_back(signature);
        }
    }
}

void ETSChecker::CheckLocalClass(ir::ClassDefinition *classDef, CheckerStatus &checkerStatus)
{
    if (!classDef->IsLocal()) {
        return;
    }
    checkerStatus |= CheckerStatus::IN_LOCAL_CLASS;
    if (!classDef->Parent()->Parent()->IsBlockStatement()) {
        LogError(diagnostic::LOCAL_CLASS_INVALID_CTX, {}, classDef->Start());
    }
    // NOTE(dkofanov): Related to spec 17.9.3 expecting CTE (native methods in local classes).
    // Actually, if I'm not mistaken, the only reason to forbid this is problematic binding of native method to the
    // mangled local class method, which is not really a reason for such restrictions. The spec should be revisited in
    // the future.
    if (classDef->HasNativeMethod()) {
        LogError(diagnostic::LOCAL_CLASS_NATIVE_METHOD, {classDef->Ident()->Name()}, classDef->Start());
    }
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
void ETSChecker::CheckClassDefinition(ir::ClassDefinition *classDef)
{
    classDef->SetClassDefinitionChecked();

    if (classDef->TsType() == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        classDef->SetTsType(GlobalTypeError());
    }

    auto ident = classDef->Ident();
    if (ident != nullptr && !classDef->IsGlobal() && ident->Name().Is(compiler::Signatures::ETS_GLOBAL)) {
        classDef->SetTsType(GlobalTypeError());
        LogError(diagnostic::CONFLICTS_WITH_GLOBAL_IDENTIFIER, {ident->Name()}, ident->Start());
    }

    if (classDef->TsType()->IsTypeError()) {
        return;
    }

    auto *classType = classDef->TsType()->AsETSObjectType();
    if (classType->SuperType() != nullptr) {
        classType->SuperType()->GetDeclNode()->Check(this);
    }

    if (classType->GetDeclNode() != classDef) {
        ES2PANDA_ASSERT(IsAnyError());
        classDef->SetTsType(GlobalTypeError());
        return;
    }

    auto newStatus = checker::CheckerStatus::IN_CLASS;
    if (Context().ContainingClass() != classType) {
        classType->SetEnclosingType(Context().ContainingClass());
    }

    if (classDef->IsInner()) {
        newStatus |= CheckerStatus::INNER_CLASS;
        classType->AddObjectFlag(checker::ETSObjectFlags::INNER);
    }

    classDef->IsModule() ? classType->AddObjectFlag(checker::ETSObjectFlags::GLOBAL)
                         : CheckLocalClass(classDef, newStatus);

    checker::ScopeContext scopeCtx(this, classDef->Scope());
    auto savedContext = SavedCheckerContext(this, newStatus, classType);

    ResolveDeclaredMembersOfObject(classType);

    if (classDef->IsAbstract()) {
        AddStatus(checker::CheckerStatus::IN_ABSTRACT);
        classType->AddObjectFlag(checker::ETSObjectFlags::ABSTRACT);
    }

    if (classDef->IsStatic() && !Context().ContainingClass()->HasObjectFlag(ETSObjectFlags::GLOBAL)) {
        AddStatus(checker::CheckerStatus::IN_STATIC_CONTEXT);
    }

    // NOTE(gogabr): temporary, until we have proper bridges, see #16485
    // Don't check overriding for synthetic functional classes.
    if ((static_cast<ir::AstNode *>(classDef)->Modifiers() & ir::ModifierFlags::FUNCTIONAL) == 0) {
        ValidateOverriding(classType, classDef->Start());
    }

    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    TransformProperties(classType);
    CheckClassElement(classDef);

    if (classType->SuperType() == nullptr) {
        return;
    }

    CheckGetterSetterProperties(classType);

    if (classDef->IsGlobal()) {
        return;
    }

    CheckDynamicInheritanceAndImplement(classType);
    CheckConstructors(classDef, classType);
    CheckValidInheritance(classType, classDef);
    CheckConstFields(classType);
    CheckInvokeMethodsLegitimacy(classType);
    CheckTypeParameterVariance(classDef);
}

void ETSChecker::CheckClassElement(ir::ClassDefinition *classDef)
{
    for (auto *it : classDef->Body()) {
        if (!it->IsClassProperty()) {
            if (it->IsETSModule() && it->AsETSModule()->IsNamespace()) {
                ES2PANDA_ASSERT(IsAnyError());
                continue;
            }
        }
        it->Check(this);
    }
}

void ETSChecker::CheckClassAnnotations(ir::ClassDefinition *classDef)
{
    CheckAnnotations(classDef);
    if (classDef->TypeParams() != nullptr) {
        for (auto *param : classDef->TypeParams()->Params()) {
            CheckAnnotations(param);
        }
    }
}

void ETSChecker::CheckInterfaceAnnotations(ir::TSInterfaceDeclaration *interfaceDecl)
{
    CheckAnnotations(interfaceDecl);
    if (interfaceDecl->TypeParams() != nullptr) {
        for (auto *param : interfaceDecl->TypeParams()->Params()) {
            CheckAnnotations(param);
        }
    }
}

void ETSChecker::CheckConstructors(ir::ClassDefinition *classDef, ETSObjectType *classType)
{
    if (!classDef->IsDeclare()) {
        for (auto *it : classType->ConstructSignatures()) {
            if (it->Function()->Body() == nullptr) {
                continue;
            }
            CheckCyclicConstructorCall(it);
            CheckImplicitSuper(classType, it);
            CheckThisOrSuperCallInConstructor(classType, it);
        }
    }
}

static bool IsConstructorCall(const ir::Statement *stmt)
{
    if (!stmt->IsExpressionStatement()) {
        return false;
    }

    auto *expr = stmt->AsExpressionStatement()->GetExpression();
    if (!expr->IsCallExpression()) {
        return false;
    }

    auto *callee = expr->AsCallExpression()->Callee();
    return callee->IsThisExpression() || callee->IsSuperExpression();
}

void ETSChecker::CheckImplicitSuper(ETSObjectType *classType, Signature *ctorSig)
{
    if (classType == GlobalETSObjectType()) {
        return;
    }

    if (ctorSig->Function()->IsNative() && ctorSig->Function()->IsConstructor()) {
        return;
    }

    auto &stmts = ctorSig->Function()->Body()->AsBlockStatement()->Statements();
    auto firstCallIt =
        std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
    if (firstCallIt != stmts.end()) {
        auto nextCallIt = std::find_if(std::next(firstCallIt), stmts.end(),
                                       [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
        if (nextCallIt != stmts.end()) {
            LogError(diagnostic::DUPLICATE_SUPER_OR_THIS_CALL, {}, (*nextCallIt)->Start());
        }
        auto *callExpr = (*firstCallIt)->AsExpressionStatement()->GetExpression()->AsCallExpression();
        if (callExpr->Callee()->IsThisExpression()) {
            ctorSig->Function()->AddFlag(ir::ScriptFunctionFlags::EXPLICIT_THIS_CALL);
        } else {
            ctorSig->Function()->AddFlag(ir::ScriptFunctionFlags::EXPLICIT_SUPER_CALL);
        }
        return;
    }

    // There is no super expression
    const auto superTypeCtorSigs = classType->SuperType()->ConstructSignatures();
    const auto superTypeCtorSig = std::find_if(superTypeCtorSigs.begin(), superTypeCtorSigs.end(),
                                               [](const Signature *sig) { return sig->MinArgCount() == 0; });
    // Super type has no parameterless ctor
    if (superTypeCtorSig == superTypeCtorSigs.end()) {
        LogError(diagnostic::CTOR_MISSING_SUPER_CALL, {}, ctorSig->Function()->Start());
    }
    ctorSig->Function()->AddFlag(ir::ScriptFunctionFlags::IMPLICIT_SUPER_CALL_NEEDED);
}

void ETSChecker::CheckThisOrSuperCallInConstructor(ETSObjectType *classType, Signature *ctorSig)
{
    if (classType == GlobalETSObjectType()) {
        return;
    }

    if (ctorSig->Function()->IsNative() && ctorSig->Function()->IsConstructor()) {
        return;
    }

    for (auto it : ctorSig->Function()->Body()->AsBlockStatement()->Statements()) {
        if (it->IsExpressionStatement() && it->AsExpressionStatement()->GetExpression()->IsCallExpression() &&
            (it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Callee()->IsThisExpression() ||
             it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Callee()->IsSuperExpression())) {
            ArenaVector<const ir::Expression *> expressions =
                ArenaVector<const ir::Expression *>(ProgramAllocator()->Adapter());
            expressions.insert(expressions.end(),
                               it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Arguments().begin(),
                               it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Arguments().end());
            CheckExpressionsInConstructor(expressions);
        }
    }
}

void ETSChecker::CheckExpressionsInConstructor(const ArenaVector<const ir::Expression *> &arguments)
{
    for (auto *arg : arguments) {
        auto expressions = CheckMemberOrCallOrObjectExpressionInConstructor(arg);

        if (arg->IsETSNewClassInstanceExpression()) {
            expressions.insert(expressions.end(), arg->AsETSNewClassInstanceExpression()->GetArguments().begin(),
                               arg->AsETSNewClassInstanceExpression()->GetArguments().end());
        } else if (arg->IsArrayExpression()) {
            expressions.insert(expressions.end(), arg->AsArrayExpression()->Elements().begin(),
                               arg->AsArrayExpression()->Elements().end());
        } else if (arg->IsBinaryExpression()) {
            expressions.push_back(arg->AsBinaryExpression()->Left());
            expressions.push_back(arg->AsBinaryExpression()->Right());
        } else if (arg->IsAssignmentExpression()) {
            expressions.push_back(arg->AsAssignmentExpression()->Left());
            expressions.push_back(arg->AsAssignmentExpression()->Right());
        } else if (arg->IsTSAsExpression()) {
            expressions.push_back(arg->AsTSAsExpression()->Expr());
        } else if (arg->IsConditionalExpression()) {
            expressions.push_back(arg->AsConditionalExpression()->Test());
            expressions.push_back(arg->AsConditionalExpression()->Consequent());
            expressions.push_back(arg->AsConditionalExpression()->Alternate());
        } else if (arg->IsTypeofExpression()) {
            expressions.push_back(arg->AsTypeofExpression()->Argument());
        } else if (arg->IsTSNonNullExpression()) {
            expressions.push_back(arg->AsTSNonNullExpression()->Expr());
        } else if (arg->IsUnaryExpression()) {
            expressions.push_back(arg->AsUnaryExpression()->Argument());
        } else if (arg->IsUpdateExpression()) {
            expressions.push_back(arg->AsUpdateExpression()->Argument());
        }

        if (!expressions.empty()) {
            CheckExpressionsInConstructor(expressions);
        }
    }
}

ArenaVector<const ir::Expression *> ETSChecker::CheckMemberOrCallOrObjectExpressionInConstructor(
    const ir::Expression *arg)
{
    ArenaVector<const ir::Expression *> expressions =
        ArenaVector<const ir::Expression *>(ProgramAllocator()->Adapter());

    if (arg->IsThisExpression() || arg->IsSuperExpression()) {
        const auto what = (arg->IsSuperExpression() ? "super" : "this");
        LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
    } else if (arg->IsArrowFunctionExpression()) {
        if (auto *const found = FindThisOrSuperInExplicitConstructorArg(arg); found != nullptr) {
            const auto what = (found->IsSuperExpression() ? "super" : "this");
            LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, found->Start());
        }
    } else if (arg->IsMemberExpression()) {
        if ((arg->AsMemberExpression()->Object()->IsSuperExpression() ||
             arg->AsMemberExpression()->Object()->IsThisExpression())) {
            const auto what = (arg->AsMemberExpression()->Object()->IsSuperExpression() ? "super" : "this");
            LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
        }

        expressions.push_back(arg->AsMemberExpression()->Property());
        expressions.push_back(arg->AsMemberExpression()->Object());
    } else if (arg->IsCallExpression()) {
        expressions.insert(expressions.end(), arg->AsCallExpression()->Arguments().begin(),
                           arg->AsCallExpression()->Arguments().end());

        if (arg->AsCallExpression()->Callee()->IsMemberExpression() &&
            (arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsSuperExpression() ||
             arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsThisExpression()) &&
            !arg->AsCallExpression()->Callee()->AsMemberExpression()->Property()->IsStatic()) {
            const auto what =
                (arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsSuperExpression() ? "super"
                                                                                                        : "this");
            LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
        }
    } else if (arg->IsObjectExpression()) {
        for (auto *prop : arg->AsObjectExpression()->Properties()) {
            expressions.push_back(prop->AsProperty()->Value());
        }
    }

    return expressions;
}

void ETSChecker::CheckConstFields(const ETSObjectType *classType)
{
    for (const auto &prop : classType->Fields()) {
        if (!(prop->Declaration()->IsConstDecl() || prop->Declaration()->IsReadonlyDecl()) ||
            !prop->HasFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED)) {
            continue;
        }
        CheckConstFieldInitialized(classType, prop);
    }
}

void ETSChecker::CheckConstFieldInitialized(const ETSObjectType *classType, varbinder::LocalVariable *classVar)
{
    const bool classVarStatic = classVar->Declaration()->Node()->AsClassProperty()->IsStatic();
    for (const auto &prop : classType->Methods()) {
        if (!prop->TsType()->IsETSFunctionType()) {
            continue;
        }

        const auto &callSigs = prop->TsType()->AsETSFunctionType()->CallSignatures();
        for (const auto *signature : callSigs) {
            if ((signature->Function()->IsConstructor() && !classVarStatic) ||
                (signature->Function()->IsStaticBlock() && classVarStatic)) {
                CheckConstFieldInitialized(signature, classVar);
            }
        }
    }
}

void ETSChecker::FindAssignment(const ir::AstNode *node, const varbinder::LocalVariable *classVar, bool &initialized)
{
    if (node->IsAssignmentExpression() && node->AsAssignmentExpression()->Target() == classVar) {
        if (initialized) {
            // SUPPRESS_CSA_NEXTLINE(core.CallAndMessage)
            // NOLINTNEXTLINE(clang-analyzer-core.CallAndMessage)
            LogError(diagnostic::MAYBE_DOUBLE_INIT, {classVar->Declaration()->Name()}, node->Start());
        }

        initialized = true;
        return;
    }

    FindAssignments(node, classVar, initialized);
}

void ETSChecker::FindAssignments(const ir::AstNode *node, const varbinder::LocalVariable *classVar, bool &initialized)
{
    node->Iterate(
        [this, classVar, &initialized](ir::AstNode *childNode) { FindAssignment(childNode, classVar, initialized); });
}

void ETSChecker::CheckConstFieldInitialized(const Signature *signature, varbinder::LocalVariable *classVar)
{
    bool initialized = false;
    const auto &stmts = signature->Function()->Body()->AsBlockStatement()->Statements();
    auto firstCtorCallIt =
        std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
    if (firstCtorCallIt != stmts.end()) {
        auto *firstCtorCall = (*firstCtorCallIt)->AsExpressionStatement()->GetExpression()->AsCallExpression();
        initialized = firstCtorCall->Callee()->IsThisExpression();
    }

    // NOTE: szd. control flow
    FindAssignments(signature->Function()->Body(), classVar, initialized);
    if (!initialized) {
        LogError(diagnostic::MAYBE_MISSING_INIT, {classVar->Declaration()->Name()}, signature->Function()->End());
    }

    classVar->RemoveFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED);
}

void ETSChecker::CheckInnerClassMembers(const ETSObjectType *classType)
{
    for (const auto &[_, it] : classType->StaticMethods()) {
        (void)_;
        LogError(diagnostic::INNER_CLASS_WITH_STATIC_METH, {}, it->Declaration()->Node()->Start());
    }

    for (const auto &[_, it] : classType->StaticFields()) {
        (void)_;
        if (!it->Declaration()->IsReadonlyDecl()) {
            LogError(diagnostic::INNER_CLASS_MUTABLE_STATIC_PROP, {}, it->Declaration()->Node()->Start());
        }
    }
}

namespace {

bool ReportIfInvalidIntegralDimensionLiteral(ETSChecker *const checker, ir::Expression *const expr,
                                             Type *const expressionType)
{
    ES2PANDA_ASSERT(expr->IsNumberLiteral());
    lexer::Number const &num = expr->AsNumberLiteral()->Number();
    if (num.IsInteger()) {
        if (num.GetValue<int64_t>() < 0) {
            checker->LogError(diagnostic::NEGATIVE_INDEX, {}, expr->Start());
            return false;
        }
        return true;
    }
    if (num.IsReal()) {
        checker->LogError(diagnostic::INVALID_INDEX_TYPE, {expressionType->ToString()}, expr->Start());
        return false;
    }
    ES2PANDA_UNREACHABLE();
}

}  // namespace

bool ETSChecker::ValidateArrayIndex(ir::Expression *const expr, bool relaxed)
{
    auto const expressionType = expr->Check(this);
    if (expressionType->IsTypeError()) {
        return false;
    }

    if (!expressionType->IsETSObjectType() ||
        (!expressionType->AsETSObjectType()->HasObjectFlag(relaxed ? ETSObjectFlags::BUILTIN_ARRAY_NUMERIC
                                                                   : ETSObjectFlags::BUILTIN_ARRAY_INDEX) &&
         // CC-OFFNXT(G.FMT.02-CPP) project code style
         !expressionType->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::NUMERIC_ENUM_OBJECT))) {
        LogError(diagnostic::INVALID_INDEX_TYPE, {expressionType->ToString()}, expr->Start());
        return false;
    }

    if (expressionType->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::NUMERIC_ENUM_OBJECT)) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }

    if (!relaxed || !expressionType->IsConstantType() || !expr->IsNumberLiteral()) {
        return true;
    }

    ES2PANDA_ASSERT(expr->IsNumberLiteral());
    return ReportIfInvalidIntegralDimensionLiteral(this, expr, expressionType);
}

bool ETSChecker::ValidateResizableArrayDimension(ir::Expression *const expr, size_t const dimensionIndex)
{
    Type *expressionType = expr->Check(this);
    if (expressionType->IsTypeError()) {
        return false;
    }
    if (expr->IsAssignmentExpression()) {
        return false;
    }
    Type *const intType = GlobalIntBuiltinType();
    const auto assignCtx = AssignmentContext(
        Relation(), expr, expressionType, intType, expr->Start(),
        util::DiagnosticWithParams {diagnostic::TYPE_MISMATCH_AT_IDX, {expressionType, intType, dimensionIndex}});
    if (!assignCtx.IsAssignable()) {
        return false;
    }
    if (expressionType->IsETSEnumType()) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    } else if (expressionType->IsETSObjectType() &&
               expressionType->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::NUMERIC_ENUM_OBJECT)) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
    if (!expressionType->IsConstantType() || !expr->IsNumberLiteral()) {
        return true;
    }
    ES2PANDA_ASSERT(expr->IsNumberLiteral());
    return ReportIfInvalidIntegralDimensionLiteral(this, expr, expressionType);
}

std::optional<std::size_t> ETSChecker::GetTupleElementAccessValue(const ir::Expression *expr)
{
    auto checkLongValBounds = [this](int64_t val, const lexer::SourcePosition &p) -> std::optional<size_t> {
        if (val < 0) {
            LogError(diagnostic::TUPLE_INDEX_OOB, {}, p);
            return std::nullopt;
        }
        return static_cast<size_t>(val);
    };

    if (expr->IsNumberLiteral()) {
        auto num = expr->AsNumberLiteral()->Number();
        if (num.IsInteger()) {
            return checkLongValBounds(num.GetLong(), expr->Start());
        }
        ES2PANDA_UNREACHABLE();
    }

    // Below code should be unreachable after removing primitives
    // #29100: constantExpressionLowering may fail in some cases, and result in the `type` to be ETSObject.
    auto type = expr->TsType();

    ES2PANDA_ASSERT(type->HasTypeFlag(TypeFlag::CONSTANT | TypeFlag::ETS_CONVERTIBLE_TO_NUMERIC));

    switch (ETSType(type)) {
        case TypeFlag::BYTE: {
            return type->AsByteType()->GetValue();
        }
        case TypeFlag::SHORT: {
            return type->AsShortType()->GetValue();
        }
        case TypeFlag::INT: {
            return type->AsIntType()->GetValue();
        }
        case TypeFlag::LONG: {
            if (auto val = type->AsLongType()->GetValue();
                val <= std::numeric_limits<int32_t>::max() && val >= std::numeric_limits<int32_t>::min()) {
                return static_cast<std::size_t>(val);
            }
            return std::nullopt;
        }
        default: {
            return std::nullopt;
        }
    }
}

bool ETSChecker::ValidateTupleIndex(const ETSTupleType *const tuple, ir::MemberExpression *const expr,
                                    const bool reportError)
{
    auto *const property = expr->Property();
    if (!property->IsNumberLiteral()) {
        if (reportError) {
            LogError(diagnostic::TUPLE_INDEX_NONCONST, {}, property->Start());
        }
        return false;
    }

    if (!property->AsNumberLiteral()->Number().IsInteger()) {
        if (reportError) {
            LogError(diagnostic::TUPLE_INDEX_NOT_INT, {}, property->Start());
        }
        return false;
    }

    auto exprValue = GetTupleElementAccessValue(property);
    if (!exprValue.has_value() || (*exprValue >= tuple->GetTupleSize())) {
        if (reportError) {
            LogError(diagnostic::TUPLE_INDEX_OOB, {}, property->Start());
        }
        return false;
    }

    return true;
}

namespace {

bool IsNotInStruct(ir::AstNode const *node)
{
    for (ir::AstNode const *current = node; current != nullptr; current = current->Parent()) {
        if (current->IsClassDefinition() && current->AsClassDefinition()->IsFromStruct()) {
            return false;
        }
    }
    return true;
}

bool IsExpressionInClassProperty(ir::Expression const *expr)
{
    for (ir::AstNode const *node = expr; node != nullptr && !node->IsClassDefinition(); node = node->Parent()) {
        if (node->IsClassProperty() && IsNotInStruct(node)) {
            return true;
        }
    }
    return false;
}

}  // namespace

static Type *TryResolveTypeFromAncestors(ir::Expression *node, std::string_view msg, ETSChecker *checker)
{
    if (ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::OBJECT_EXPRESSION)) {
        ES2PANDA_ASSERT(ancestor->AsObjectExpression()->PreferredType() != nullptr &&
                        ancestor->AsObjectExpression()->PreferredType()->IsETSObjectType());
        return ancestor->AsObjectExpression()->PreferredType()->AsETSObjectType();
    }

    if (auto *containingClass = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::CLASS_DEFINITION);
        containingClass != nullptr && !containingClass->AsClassDefinition()->IsGlobal()) {
        ES2PANDA_ASSERT(containingClass->AsClassDefinition()->TsType() != nullptr &&
                        containingClass->AsClassDefinition()->TsType()->IsETSObjectType());
        return containingClass->AsClassDefinition()->TsType()->AsETSObjectType();
    }

    checker->LogError(diagnostic::CTOR_REF_INVALID_CTX_GLOBAL, {msg}, node->Start());
    return checker->GlobalTypeError();
}

static bool IsRootLevelConstructorCall(const ir::CallExpression *callExpr, const ir::BlockStatement *blockStmt)
{
    if (callExpr->Parent() == nullptr || !callExpr->Parent()->IsExpressionStatement()) {
        return false;
    }

    auto *exprStmt = callExpr->Parent()->AsExpressionStatement();
    if (exprStmt->Parent() == nullptr || !exprStmt->Parent()->IsBlockStatement()) {
        return false;
    }

    return exprStmt->Parent()->AsBlockStatement() == blockStmt;
}

static ir::Statement *FindContainingStatement(const ir::Expression *node, const ir::BlockStatement *blockStmt)
{
    const ir::AstNode *current = node;
    while (current != nullptr && current->Parent() != blockStmt) {
        current = current->Parent();
    }
    return current != nullptr ? const_cast<ir::AstNode *>(current)->AsStatement() : nullptr;
}

static bool CheckConstructorCallPosition(ir::Expression *node, std::string_view msg, ETSChecker *checker)
{
    if (node->Parent()->IsCallExpression() && node->Parent()->AsCallExpression()->Callee() == node) {
        if (checker->Context().ContainingSignature() == nullptr) {
            checker->LogError(diagnostic::CTOR_CLASS_NOT_FIRST, {msg}, node->Start());
            return false;
        }

        auto *sig = checker->Context().ContainingSignature();
        ES2PANDA_ASSERT(sig->Function()->Body() && sig->Function()->Body()->IsBlockStatement());

        if (!sig->HasSignatureFlag(SignatureFlags::CONSTRUCT)) {
            checker->LogError(diagnostic::CTOR_CLASS_NOT_FIRST, {msg}, node->Start());
            return false;
        }

        if (!IsRootLevelConstructorCall(node->Parent()->AsCallExpression(),
                                        sig->Function()->Body()->AsBlockStatement())) {
            checker->LogError(diagnostic::CTOR_CALL_NOT_ROOT_LEVEL, {msg}, node->Start());
            return false;
        }
    }

    return true;
}

static bool CheckReferenceBeforeCtorCall(const ir::Expression *node, std::string_view msg, ETSChecker *checker)
{
    auto *sig = checker->Context().ContainingSignature();
    if (sig == nullptr || !sig->HasSignatureFlag(SignatureFlags::CONSTRUCT) || sig->Function()->Body() == nullptr ||
        !sig->Function()->Body()->IsBlockStatement()) {
        return true;
    }

    auto *blockStmt = sig->Function()->Body()->AsBlockStatement();
    auto &stmts = blockStmt->Statements();

    auto firstCtorCallIt =
        std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
    auto *currentStmt = FindContainingStatement(node, blockStmt);
    if (firstCtorCallIt == stmts.end() || currentStmt == nullptr) {
        return true;
    }

    auto currentStmtIt = std::find(stmts.begin(), stmts.end(), currentStmt);
    if (currentStmtIt >= firstCtorCallIt) {
        return true;
    }
    checker->LogError(diagnostic::THIS_BEFORE_THIS_OR_SUPER, {msg}, node->Start());
    return false;
}

static bool CheckThisBeforeCtorCall(ir::Expression *node, ETSChecker *checker)
{
    if (!node->IsThisExpression()) {
        return true;
    }

    if (CheckReferenceBeforeCtorCall(node, "this", checker)) {
        return true;
    }

    return false;
}

Type *ETSChecker::CheckThisOrSuperAccess(ir::Expression *node, ETSObjectType *classType, std::string_view msg)
{
    if ((Context().Status() & CheckerStatus::IGNORE_VISIBILITY) != 0U) {
        return classType;
    }

    if (!CheckConstructorCallPosition(node, msg, this)) {
        return GlobalTypeError();
    }

    if (HasStatus(CheckerStatus::IN_STATIC_CONTEXT)) {
        if (ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::OBJECT_EXPRESSION);
            ancestor != nullptr) {
            ES2PANDA_ASSERT(ancestor->AsObjectExpression()->PreferredType() != nullptr &&
                            ancestor->AsObjectExpression()->PreferredType()->IsETSObjectType());
            return ancestor->AsObjectExpression()->PreferredType()->AsETSObjectType();
        }

        LogError(diagnostic::CTOR_REF_IN_STATIC_CTX, {msg}, node->Start());
        return GlobalTypeError();
    }

    if (node->IsThisExpression() && IsExpressionInClassProperty(node)) {
        LogDiagnostic(diagnostic::THIS_OR_SUPER_IN_FIELD_INITIALIZER, {"this"}, node->Start());
    }

    if (node->IsSuperExpression() && IsExpressionInClassProperty(node)) {
        LogDiagnostic(diagnostic::THIS_OR_SUPER_IN_FIELD_INITIALIZER, {"super"}, node->Start());
    }

    if (!CheckThisBeforeCtorCall(node, this)) {
        return GlobalTypeError();
    }

    if (classType == nullptr || util::Helpers::IsGlobalClass(classType->GetDeclNode())) {
        return TryResolveTypeFromAncestors(node, msg, this);
    }

    return classType;
}

bool ETSChecker::CheckSuperMemberBeforeCtorCall(const ir::MemberExpression *expr)
{
    if (!expr->Object()->IsSuperExpression()) {
        return true;
    }

    auto *propType = expr->PropVar() != nullptr
                         ? GetTypeOfVariable(const_cast<varbinder::LocalVariable *>(expr->PropVar()))
                         : expr->TsType();
    if (propType == nullptr || !propType->IsETSMethodType()) {
        return true;
    }

    return CheckReferenceBeforeCtorCall(expr, "super", this);
}

void ETSChecker::CheckCyclicConstructorCall(Signature *signature)
{
    ES2PANDA_ASSERT(signature->Function());

    if (signature->Function()->IsExternal()) {
        return;
    }

    // This is a condition set up to handle error scenarios.
    if (signature->Function()->Body() == nullptr) {
        return;
    }

    auto *funcBody = signature->Function()->Body()->AsBlockStatement();

    TypeStackElement tse(this, signature, {{diagnostic::RECURSIVE_CTOR}}, signature->Function()->Start());
    if (tse.HasTypeError()) {
        return;
    }

    for (auto *stmt : funcBody->Statements()) {
        if (!stmt->IsExpressionStatement()) {
            continue;
        }
        auto *expr = stmt->AsExpressionStatement()->GetExpression();
        if (!expr->IsCallExpression() || !expr->AsCallExpression()->Callee()->IsThisExpression()) {
            continue;
        }
        auto *constructorCall = expr->AsCallExpression();
        if (constructorCall->TsType() == nullptr || constructorCall->TsType()->HasTypeFlag(TypeFlag::TYPE_ERROR)) {
            LogError(diagnostic::NO_SUCH_CTOR_SIG, {}, constructorCall->Start());
            return;
        }
        ES2PANDA_ASSERT(constructorCall->Signature());
        CheckCyclicConstructorCall(constructorCall->Signature());
    }
}

bool ETSChecker::IsExceptionOrErrorType(checker::Type *type)
{
    if (type->IsETSObjectType()) {
        return Relation()->IsAssignableTo(type, GlobalBuiltinErrorType());
    }

    if (type->IsETSUnionType()) {
        auto *unionType = type->AsETSUnionType();
        return unionType->AllOfConstituentTypes([this](Type *constituent) {
            return constituent->IsETSObjectType() && Relation()->IsAssignableTo(constituent, GlobalBuiltinErrorType());
        });
    }

    return false;
}

ETSObjectType *ETSChecker::CheckExceptionOrErrorType(checker::Type *type, const lexer::SourcePosition pos)
{
    ES2PANDA_ASSERT(type != nullptr);

    if (!IsExceptionOrErrorType(type)) {
        LogError(diagnostic::CATCH_OR_THROW_OF_INVALID_TYPE,
                 {compiler::Signatures::BUILTIN_EXCEPTION_CLASS, compiler::Signatures::BUILTIN_ERROR_CLASS}, pos);
        return GlobalBuiltinErrorType();
    }

    if (type->IsETSUnionType()) {
        return GlobalBuiltinErrorType();
    }

    return type->AsETSObjectType();
}

Type *ETSChecker::TryToInstantiate(Type *const type, ArenaAllocator *const allocator, TypeRelation *const relation,
                                   GlobalTypesHolder *const globalTypes)
{
    // NOTE: Handle generic functions
    auto *returnType = type;
    const bool isIncomplete =
        type->IsETSObjectType() && type->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::INCOMPLETE_INSTANTIATION);
    if (const bool isFunctionType = type->IsETSFunctionType(); isFunctionType || isIncomplete) {
        returnType = type->Instantiate(allocator, relation, globalTypes);
    }

    return returnType;
}

void ETSChecker::ValidateNamespaceProperty(varbinder::Variable *property, const ETSObjectType *target,
                                           const ir::Identifier *ident)
{
    if (property->TsType() != nullptr && !property->TsType()->IsTypeError()) {
        if (property->TsType()->IsETSMethodType()) {
            auto funcType = property->TsType()->AsETSFunctionType();
            property = !property->HasFlag(varbinder::VariableFlags::OVERLOAD)
                           ? funcType->CallSignatures()[0]->OwnerVar()
                           : property;
            ES2PANDA_ASSERT(property != nullptr);
        } else if (auto *parent = ident->Parent();
                   parent->IsMemberExpression() && parent->AsMemberExpression()->Object()->IsSuperExpression()) {
            LogError(diagnostic::SUPER_NOT_ACCESSIBLE, {ident->Name()}, ident->Start());
            const_cast<ir::AstNode *>(parent)->AsMemberExpression()->SetPreferredType(GlobalTypeError());
            return;
        }
    }

    if (property->Declaration() == nullptr) {
        return;
    }

    auto node = property->Declaration()->Node();
    if (node == nullptr) {
        return;
    }

    ir::AstNode *parent = node->Parent();
    if (node->IsClassDefinition()) {
        parent = parent->Parent();
    }

    bool isExported = node->IsExported() || node->IsDefaultExported();
    if (parent != nullptr && parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed() &&
        !parent->AsClassDefinition()->IsDeclare() && !isExported) {
        LogError(diagnostic::NOT_EXPORTED, {ident->Name(), target->Name()}, ident->Start());
        if (auto *identParent = ident->Parent(); identParent->IsMemberExpression()) {
            const_cast<ir::AstNode *>(identParent)->AsMemberExpression()->SetPreferredType(GlobalTypeError());
        }
    }
}

static const ETSObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property);

void ETSChecker::ValidateResolvedProperty(varbinder::LocalVariable **property, const ETSObjectType *const target,
                                          const ir::Identifier *const ident, const PropertySearchFlags flags)
{
    if (*property != nullptr) {
        ValidateNamespaceProperty(*property, target, ident);
        return;
    }

    if (ident->Name().Is(ERROR_LITERAL)) {
        return;
    }

    using Utype = std::underlying_type_t<PropertySearchFlags>;
    static constexpr uint32_t CORRECT_PROPERTY_SEARCH_ORDER_INSTANCE = 7U;
    static_assert(static_cast<Utype>(PropertySearchFlags::SEARCH_INSTANCE) == CORRECT_PROPERTY_SEARCH_ORDER_INSTANCE,
                  "PropertySearchFlags order changed");
    static constexpr uint32_t CORRECT_PROPERTY_SEARCH_ORDER_STATIC = 56U;
    static_assert(static_cast<Utype>(PropertySearchFlags::SEARCH_STATIC) == CORRECT_PROPERTY_SEARCH_ORDER_STATIC,
                  "PropertySearchFlags order changed");
    const auto flagsNum = static_cast<Utype>(flags);
    // This algorithm swaps the first 3 bits of a number with it's consecutive 3 bits, example: 0b110001 -> 0b001110
    // Effectively it changes PropertySearchFlags to search for the appropriate declarations
    const Utype x = (flagsNum ^ (flagsNum >> 3U)) & 7U;
    const auto newFlags = PropertySearchFlags {flagsNum ^ (x | (x << 3U))};

    auto *newProp = target->GetProperty(ident->Name(), newFlags);
    if (newProp == nullptr) {
        if (ident->Name() == SET_PROTOTYPE_OF) {
            LogError(diagnostic::ERROR_ARKTS_NO_RUNTIME_PROTOTYPE_INHERITANCE, {}, ident->Start());
        } else {
            LogError(diagnostic::PROPERTY_NONEXISTENT, {ident->Name(), target->Name()}, ident->Start());
        }
        return;
    }

    *property = newProp;  // trying to recover as much as possible; log the error but treat the property as legal

    if (IsVariableStatic(newProp)) {
        const auto *declaringType =
            newProp->IsLocalVariable() ? GetStaticPropertyDeclType(newProp->AsLocalVariable()) : nullptr;
        LogError(diagnostic::PROP_IS_STATIC, {ident->Name(), declaringType != nullptr ? declaringType : target},
                 ident->Start());
        return;
    }

    LogError(diagnostic::PROP_NOT_STATIC, {ident->Name(), target->Name()}, ident->Start());
}

using VO = varbinder::ResolveBindingOptions;
varbinder::Variable *ETSChecker::ResolveInstanceExtension(const ir::MemberExpression *const memberExpr)
{
    auto propertyName = memberExpr->Property()->AsIdentifier()->Name();
    auto *globalFunctionVar = Scope()->FindInGlobal(propertyName, VO::STATIC_METHODS).variable;
    if (globalFunctionVar == nullptr) {
        return nullptr;
    }

    if (!IsExtensionETSFunctionType(GetTypeOfVariable(globalFunctionVar))) {
        return nullptr;
    }

    return globalFunctionVar;
}

PropertySearchFlags ETSChecker::GetInitialSearchFlags(const ir::Expression *const expr)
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
        case ir::AstNodeType::ETS_NEW_CLASS_INSTANCE_EXPRESSION: {
            if (expr->Parent()->AsETSNewClassInstanceExpression()->GetTypeRef() == expr) {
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

static bool ShouldRemoveStaticSearchFlag(const ir::MemberExpression *const memberExpr,
                                         const varbinder::Variable *targetRef)
{
    if ((targetRef != nullptr && targetRef->Declaration() != nullptr && targetRef->Declaration()->IsLetOrConstDecl()) ||
        !memberExpr->Object()->TsType()->IsETSEnumType()) {
        auto object = memberExpr->Object();
        if (object->IsMemberExpression()) {
            object = object->AsMemberExpression()->Property();
        }
        if (object->IsTypeNode()) {
            return false;
        }
        if (!object->IsIdentifier() || (object->AsIdentifier()->Variable() == nullptr) ||
            object->AsIdentifier()->Variable()->HasFlag(varbinder::VariableFlags::INITIALIZED) ||
            !object->AsIdentifier()->Variable()->TsType()->IsETSObjectType()) {
            return true;
        }
    }
    return false;
}

PropertySearchFlags ETSChecker::GetSearchFlags(const ir::MemberExpression *const memberExpr,
                                               const varbinder::Variable *targetRef)
{
    auto searchFlag = GetInitialSearchFlags(memberExpr);
    searchFlag |= PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES;
    if (targetRef != nullptr && targetRef->Declaration() != nullptr &&
        targetRef->Declaration()->Node()->IsClassDefinition() &&
        targetRef->Declaration()->Node()->AsClassDefinition()->IsNamespaceTransformed()) {
        return searchFlag;
    }

    if (targetRef != nullptr &&
        (targetRef->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM) ||
         //  NOTE (DZ):  need to investigate when and why `targetRef->TsType()->Variable()` can be `nullptr`
         //              (see ast/parser/ets/union_static_method.ets)
         (targetRef->HasFlag(varbinder::VariableFlags::TYPE_ALIAS) && targetRef->TsType()->Variable() != nullptr &&
          targetRef->TsType()->Variable()->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)))) {
        searchFlag &= ~PropertySearchFlags::SEARCH_INSTANCE;
    } else if (ShouldRemoveStaticSearchFlag(memberExpr, targetRef)) {
        searchFlag &= ~PropertySearchFlags::SEARCH_STATIC;
    }
    return searchFlag;
}

const varbinder::Variable *ETSChecker::GetTargetRef(const ir::MemberExpression *const memberExpr)
{
    if (memberExpr->Object()->IsIdentifier()) {
        return memberExpr->Object()->AsIdentifier()->Variable();
    }
    if (memberExpr->Object()->IsMemberExpression()) {
        return memberExpr->Object()->AsMemberExpression()->PropVar();
    }
    if (memberExpr->Object()->IsTypeNode() && memberExpr->Object()->TsType()->IsETSObjectType()) {
        return memberExpr->Object()->TsType()->Variable();
    }
    return nullptr;
}

void ETSChecker::ValidateReadonlyProperty(const ir::MemberExpression *const memberExpr, const ETSFunctionType *propType,
                                          const lexer::SourcePosition sourcePos)
{
    ir::ClassProperty *classProp = nullptr;
    ETSObjectType *currentObj = memberExpr->ObjType();
    bool foundInThis = false;
    while (classProp == nullptr && currentObj != nullptr) {
        classProp = FindClassProperty(currentObj, propType);
        if (classProp != nullptr && currentObj == memberExpr->ObjType()) {
            foundInThis = true;
        }

        currentObj = currentObj->SuperType();
    }

    if (classProp != nullptr && this->Context().ContainingSignature() != nullptr && classProp->IsReadonly()) {
        if (!foundInThis || (!this->Context().ContainingSignature()->Function()->IsConstructor())) {
            LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, sourcePos);
            return;
        }

        if (IsInitializedProperty(memberExpr->ObjType()->GetDeclNode()->AsClassDefinition(), classProp)) {
            LogError(diagnostic::READONLY_FIELD_MULTIPLE_INIT, {}, sourcePos);
        }
    }
}

ETSFunctionType *ETSChecker::ResolveAccessorTypeByFlag(ir::MemberExpression *const memberExpr,
                                                       ETSFunctionType *propType, ETSFunctionType *funcType,
                                                       PropertySearchFlags searchFlag)
{
    ETSFunctionType *finalRes = nullptr;
    auto const &sourcePos = memberExpr->Property()->Start();
    if ((searchFlag & PropertySearchFlags::IS_GETTER) != 0) {
        if (propType != nullptr && propType->HasTypeFlag(TypeFlag::GETTER)) {
            ValidateSignatureAccessibility(memberExpr->ObjType(), propType->FindGetter(), sourcePos);
            finalRes = propType;
        }

        if (funcType != nullptr && funcType->IsExtensionAccessorType() &&
            // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
            FindRelativeExtensionGetter(memberExpr, funcType) != nullptr) {
            finalRes = funcType;
        }

        if (finalRes == nullptr) {
            LogError(diagnostic::READ_FROM_WRITEONLY_PROP, {}, sourcePos);
            return finalRes;
        }
    }

    if ((searchFlag & PropertySearchFlags::IS_SETTER) != 0) {
        finalRes = nullptr;
        if (propType != nullptr) {
            ValidateReadonlyProperty(memberExpr, propType, sourcePos);
            if (propType->FindSetter() != nullptr) {
                ValidateSignatureAccessibility(memberExpr->ObjType(), propType->FindSetter(), sourcePos);
                finalRes = propType;
            }
        }

        if (funcType != nullptr && funcType->IsExtensionAccessorType() &&
            // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
            FindRelativeExtensionSetter(memberExpr, funcType) != nullptr) {
            finalRes = funcType;
        }

        if (finalRes == nullptr) {
            LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, sourcePos);
        }
    }

    return finalRes;
}

// Note: Need to validate extension Accessor and original Accessor.
std::vector<ResolveResult *> ETSChecker::ValidateAccessor(ir::MemberExpression *const memberExpr,
                                                          varbinder::LocalVariable *const oAcc,
                                                          varbinder::Variable *const eAcc,
                                                          PropertySearchFlags searchFlag)
{
    if ((eAcc != nullptr && !eAcc->TsType()->IsETSFunctionType()) ||
        (oAcc != nullptr && !oAcc->TsType()->IsETSFunctionType())) {
        memberExpr->SetTsType(GlobalTypeError());
        return {};
    }
    auto *funcType = eAcc != nullptr ? eAcc->TsType()->AsETSFunctionType() : nullptr;
    auto *propType = oAcc != nullptr ? oAcc->TsType()->AsETSFunctionType() : nullptr;
    searchFlag = memberExpr->Parent()->IsUpdateExpression() ? searchFlag | PropertySearchFlags::IS_SETTER : searchFlag;
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    ETSFunctionType *finalRes = ResolveAccessorTypeByFlag(memberExpr, propType, funcType, searchFlag);

    if (oAcc != nullptr && oAcc->Declaration() != nullptr && oAcc->Declaration()->Node() != nullptr) {
        auto node = oAcc->Declaration()->Node();
        auto parent = node->Parent();
        bool isExported = node->IsExported() || node->IsDefaultExported();
        if (parent != nullptr && parent->IsClassDefinition() && parent->AsClassDefinition()->IsNamespaceTransformed() &&
            !parent->AsClassDefinition()->IsDeclare() && !isExported) {
            LogError(diagnostic::NOT_EXPORTED,
                     {memberExpr->Property()->AsIdentifier()->Name(), memberExpr->ObjType()->Name()},
                     memberExpr->Property()->Start());
            memberExpr->SetTsType(GlobalTypeError());
            return {};
        }
    }

    std::vector<ResolveResult *> resolveRes = {};
    if (finalRes == nullptr) {
        return resolveRes;
    }

    if (finalRes == propType) {
        resolveRes.emplace_back(ProgramAllocator()->New<ResolveResult>(oAcc, ResolvedKind::PROPERTY));
        return resolveRes;
    }
    resolveRes.emplace_back(ProgramAllocator()->New<ResolveResult>(eAcc, ResolvedKind::EXTENSION_ACCESSOR));
    return resolveRes;
}

ir::ClassProperty *ETSChecker::FindClassProperty(const ETSObjectType *const objectType, const ETSFunctionType *propType)
{
    auto propName = propType->Name();

    ir::ClassProperty *classProp = nullptr;
    if (objectType->GetDeclNode()->IsClassDefinition()) {
        auto body = objectType->GetDeclNode()->AsClassDefinition()->Body();
        auto foundValue = std::find_if(body.begin(), body.end(), [propName](ir::AstNode *node) {
            return node->IsClassProperty() && node->AsClassProperty()->Key()->AsIdentifier()->Name() == propName;
        });
        if (foundValue != body.end()) {
            classProp = (*foundValue)->AsClassProperty();
        }
    }

    return classProp;
}

bool ETSChecker::IsInitializedProperty(const ir::ClassDefinition *classDefinition, const ir::ClassProperty *prop)
{
    std::string targetName = prop->Key()->AsIdentifier()->Name().Mutf8();

    for (auto *it : classDefinition->Body()) {
        if (it->IsClassProperty() && it->AsClassProperty()->Value() != nullptr) {
            return FindPropertyInAssignment(it, targetName);
        }
    }

    return false;
}

bool ETSChecker::FindPropertyInAssignment(const ir::AstNode *it, const std::string &targetName)
{
    return it->AsClassProperty()->Value()->FindChild([&targetName](ir::AstNode *node) {
        return node->IsIdentifier() && node->AsIdentifier()->Name().Is(targetName) && node->Parent() != nullptr &&
               node->Parent()->IsMemberExpression();
    }) != nullptr;
}

static bool IsExtensionAccessorCallUse(checker::ETSChecker *checker, const ir::MemberExpression *const memberExpr,
                                       ResolvedKind resolvedKind)
{
    return resolvedKind == ResolvedKind::EXTENSION_ACCESSOR &&
           !checker->HasStatus(CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK) &&
           memberExpr->Parent()->IsCallExpression() && memberExpr->Parent()->AsCallExpression()->Callee() == memberExpr;
}

static ResolvedKind DecideResolvedKind(Type *typeOfGlobalFunctionVar)
{
    ES2PANDA_ASSERT(typeOfGlobalFunctionVar != nullptr);
    ES2PANDA_ASSERT(typeOfGlobalFunctionVar->IsETSObjectType() || typeOfGlobalFunctionVar->IsETSFunctionType());
    if (typeOfGlobalFunctionVar->IsETSObjectType()) {
        return ResolvedKind::EXTENSION_FUNCTION;
    }

    if (typeOfGlobalFunctionVar->AsETSFunctionType()->IsExtensionAccessorType()) {
        return ResolvedKind::EXTENSION_ACCESSOR;
    }

    return ResolvedKind::EXTENSION_FUNCTION;
}

static varbinder::LocalVariable *PreferPartialInheritedField(ETSChecker *checker, ETSObjectType *target,
                                                             util::StringView searchName,
                                                             PropertySearchFlags searchFlag)
{
    auto *prop = target->GetProperty(searchName, searchFlag);
    if (prop == nullptr || !target->IsPartial() || !target->GetDeclNode()->IsClassDefinition() ||
        !checker->IsVariableGetterSetter(prop) || (searchFlag & PropertySearchFlags::SEARCH_FIELD) == 0) {
        return prop;
    }

    constexpr auto PARTIAL_FIELD_FLAGS =
        PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_DECL | PropertySearchFlags::SEARCH_IN_BASE;
    auto *fieldProp = target->GetProperty(searchName, PARTIAL_FIELD_FLAGS);
    if (fieldProp != nullptr && !checker->IsVariableGetterSetter(fieldProp)) {
        return fieldProp;
    }

    return prop;
}

void ETSChecker::CheckAnnotationReference(const ir::MemberExpression *memberExpr, const varbinder::LocalVariable *prop)
{
    // Note: there might be a better way to handle annotations
    if (prop != nullptr && prop->Declaration() != nullptr && prop->Declaration()->IsAnnotationDecl() &&
        memberExpr->Parent()->IsCallExpression()) {
        LogError(diagnostic::ANNOTATION_INSTANTIATION, {prop->Declaration()->Name()}, memberExpr->Start());
    }
}

std::vector<ResolveResult *> ETSChecker::HandlePropertyResolution(varbinder::LocalVariable *const prop,
                                                                  ir::MemberExpression *const memberExpr,
                                                                  varbinder::Variable *const globalFunctionVar,
                                                                  PropertySearchFlags searchFlag)
{
    std::vector<ResolveResult *> resolveRes {};

    if (prop != nullptr && IsVariableGetterSetter(prop) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0)) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return ValidateAccessor(memberExpr, prop, globalFunctionVar, searchFlag);
    }
    if (prop != nullptr) {
        resolveRes.emplace_back(ProgramAllocator()->New<ResolveResult>(prop, ResolvedKind::PROPERTY));
    }
    return resolveRes;
}

static bool IsClassStaticAccessTarget(const varbinder::Variable *targetRef)
{
    return targetRef != nullptr && (targetRef->HasFlag(varbinder::VariableFlags::CLASS) ||
                                    (targetRef->HasFlag(varbinder::VariableFlags::TYPE_ALIAS) &&
                                     targetRef->TsType() != nullptr && targetRef->TsType()->Variable() != nullptr &&
                                     targetRef->TsType()->Variable()->HasFlag(varbinder::VariableFlags::CLASS)));
}

static bool IsStaticInvokeOrInstantiate(const ir::Identifier *ident)
{
    return ident->Name().Is(compiler::Signatures::STATIC_INVOKE_METHOD) ||
           ident->Name().Is(compiler::Signatures::STATIC_INSTANTIATE_METHOD);
}

static const ETSObjectType *GetStaticPropertyDeclType(const varbinder::LocalVariable *property)
{
    if (!ETSChecker::IsVariableStatic(property)) {
        return nullptr;
    }
    if (property->TsType() != nullptr && property->TsType()->IsETSMethodType()) {
        auto *funcType = property->TsType()->AsETSFunctionType();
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
    if (ownerTsType == nullptr || !ownerTsType->IsETSObjectType()) {
        return nullptr;
    }
    return ownerTsType->AsETSObjectType();
}

static void CheckDerivedStaticMemberAccess(ETSChecker *checker, const varbinder::Variable *targetRef,
                                           const ETSObjectType *target, const varbinder::LocalVariable *prop,
                                           const ir::Identifier *ident)
{
    if (prop == nullptr || !IsClassStaticAccessTarget(targetRef) || !checker->IsVariableStatic(prop) ||
        IsStaticInvokeOrInstantiate(ident)) {
        return;
    }

    const auto *declaringType = GetStaticPropertyDeclType(prop);
    if (declaringType == nullptr || declaringType->IsSameBasedGeneric(checker->Relation(), target)) {
        return;
    }

    checker->LogDiagnostic(diagnostic::STATIC_PROP_INHERITANCE, {ident->Name(), declaringType}, ident->Start());
}

// NOLINTNEXTLINE(readability-function-size)
std::vector<ResolveResult *> ETSChecker::ResolveMemberReference(const ir::MemberExpression *const memberExpr,
                                                                ETSObjectType *const target)
{
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    ETSObjectTypeDeclNode(this, target);

    const auto *const targetRef = GetTargetRef(memberExpr);
    auto searchFlag = GetSearchFlags(memberExpr, targetRef);
    if (target->HasObjectFlag(ETSObjectFlags::LAZY_IMPORT_OBJECT)) {
        searchFlag |= PropertySearchFlags::SEARCH_INSTANCE;
    }
    auto searchName = target->GetReExportAliasValue(memberExpr->Property()->AsIdentifier()->Name());
    auto *prop = PreferPartialInheritedField(this, target, searchName, searchFlag);

    CheckAnnotationReference(memberExpr, prop);
    CheckDerivedStaticMemberAccess(this, targetRef, target, prop, memberExpr->Property()->AsIdentifier());

    varbinder::Variable *const globalFunctionVar = ResolveInstanceExtension(memberExpr);
    if (targetRef != nullptr && targetRef->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)) {
        // Note: extension function only for instance.
        ValidateResolvedProperty(&prop, target, memberExpr->Property()->AsIdentifier(), searchFlag);
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return HandlePropertyResolution(prop, const_cast<ir::MemberExpression *>(memberExpr), globalFunctionVar,
                                        searchFlag);
    }

    if (HasStatus(CheckerStatus::IN_GETTER)) {
        WarnForEndlessLoopInGetterSetter(memberExpr);
    }

    const bool preferClassPropertyAccessor = prop != nullptr && IsVariableGetterSetterClassProperty(prop);
    // Note: validate originalAccessor and extensionAccessor.
    if ((IsVariableGetterSetter(prop) || IsVariableExtensionAccessor(globalFunctionVar)) &&
        ((searchFlag & PropertySearchFlags::IS_GETTER) != 0 || (searchFlag & PropertySearchFlags::IS_SETTER) != 0) &&
        !preferClassPropertyAccessor) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return ValidateAccessor(const_cast<ir::MemberExpression *>(memberExpr), prop, globalFunctionVar, searchFlag);
    }

    std::vector<ResolveResult *> resolveRes {};
    if (globalFunctionVar != nullptr && !preferClassPropertyAccessor) {
        ResolvedKind resolvedKind = DecideResolvedKind(globalFunctionVar->TsType());
        if (IsExtensionAccessorCallUse(this, memberExpr, resolvedKind)) {
            LogError(diagnostic::EXTENSION_ACCESSOR_INVALID_CALL, {}, memberExpr->Start());
            return resolveRes;
        }
        if (resolvedKind == ResolvedKind::EXTENSION_FUNCTION && !memberExpr->Parent()->IsCallExpression()) {
            LogError(diagnostic::PROPERTY_NONEXISTENT,
                     {memberExpr->Property()->AsIdentifier()->Name(), memberExpr->ObjType()},
                     memberExpr->Property()->Start());
            return resolveRes;
        }
        resolveRes.emplace_back(ProgramAllocator()->New<ResolveResult>(globalFunctionVar, resolvedKind));
    } else {
        ValidateResolvedProperty(&prop, target, memberExpr->Property()->AsIdentifier(), searchFlag);
    }

    if (prop != nullptr) {
        resolveRes.emplace_back(ProgramAllocator()->New<ResolveResult>(prop, ResolvedKind::PROPERTY));
    }
    return resolveRes;
}

varbinder::LocalVariable *ETSChecker::ResolveOverloadReference(const ir::Identifier *ident, ETSObjectType *objType,
                                                               PropertySearchFlags searchFlags)
{
    auto *var = objType->GetProperty(ident->Name(), searchFlags);
    if (var == nullptr) {
        return nullptr;
    }
    if (var->HasFlag(varbinder::VariableFlags::PRIVATE)) {
        ES2PANDA_ASSERT(var->Declaration() != nullptr);
        ES2PANDA_ASSERT(var->Declaration()->Node()->Parent()->IsClassDefinition());

        auto *declaringType = var->Declaration()->Node()->Parent()->AsClassDefinition()->TsType()->AsETSObjectType();
        if (declaringType != objType) {
            return nullptr;
        }
    }
    ValidatePropertyAccess(var, objType, ident);
    return var;
}

namespace {

const ir::AstNode *FindEnclosingGetterOrSetterMethod(const ir::AstNode *node)
{
    while (node != nullptr && (!node->IsMethodDefinition() || node->AsMethodDefinition()->Function() == nullptr ||
                               (!node->AsMethodDefinition()->Function()->IsGetter() &&
                                !node->AsMethodDefinition()->Function()->IsSetter()))) {
        node = node->Parent();
    }
    return node;
}

varbinder::Variable *ResolveMemberAccessPropertyVariable(const ir::Identifier *ident, const ir::AstNode *accessorParent)
{
    if (ident->Variable() != nullptr) {
        return ident->Variable();
    }
    if (accessorParent == nullptr) {
        return nullptr;
    }
    auto *classDef = accessorParent->Parent();
    if (accessorParent->AsMethodDefinition()->Function() != nullptr &&
        accessorParent->AsMethodDefinition()->Function()->IsSetter() && classDef != nullptr) {
        classDef = classDef->Parent();
    }
    if (classDef == nullptr || !classDef->IsClassDefinition() || classDef->AsClassDefinition()->TsType() == nullptr) {
        return nullptr;
    }
    auto *classType = classDef->AsClassDefinition()->TsType()->AsETSObjectType();
    constexpr auto SEARCH_FLAGS = PropertySearchFlags::SEARCH_INSTANCE_FIELD | PropertySearchFlags::SEARCH_IN_BASE |
                                  PropertySearchFlags::SEARCH_IN_INTERFACES;
    return static_cast<varbinder::Variable *>(classType->GetProperty(ident->Name(), SEARCH_FLAGS));
}

}  // namespace

void ETSChecker::WarnForEndlessLoopInGetterSetter(const ir::MemberExpression *const memberExpr)
{
    if (!memberExpr->Object()->IsThisExpression() || memberExpr->Property() == nullptr ||
        !memberExpr->Property()->IsIdentifier()) {
        return;
    }
    auto *ident = memberExpr->Property()->AsIdentifier();
    auto *parent = FindEnclosingGetterOrSetterMethod(memberExpr->Parent());
    auto *resolved = ResolveMemberAccessPropertyVariable(ident, parent);
    // Skip loop warning for synthetic getter/setter class-property accesses generated from interface properties.
    if (IsVariableGetterSetterClassProperty(resolved)) {
        return;
    }
    if (parent != nullptr && parent->AsMethodDefinition()->Function() != nullptr &&
        ident->Name() == parent->AsMethodDefinition()->Function()->Id()->Name()) {
        if (parent->AsMethodDefinition()->Function()->IsGetter()) {
            LogDiagnostic(diagnostic::GETTER_LOOP, ident->Start());
        } else {
            LogDiagnostic(diagnostic::SETTER_LOOP, ident->Start());
        }
    }
}

static std::unordered_set<util::StringView> CollectInstancePropsTransitive(ETSObjectType *classType)
{
    std::unordered_set<util::StringView> transitivePropNames;
    for (auto const t : classType->TransitiveSupertypes()) {
        for (auto const p : t->InstanceMethods()) {
            transitivePropNames.insert(p.first);
        }
        for (auto const p : t->InstanceFields()) {
            transitivePropNames.insert(p.first);
        }
    }
    return transitivePropNames;
}

void ETSChecker::CheckSuperclassAccessibleDefaultCtor(ETSObjectType *classType, ETSObjectType *superType,
                                                      ir::ClassDefinition *classDef)
{
    // A compile-time error occurs if a class has a default constructor, but its superclass has no accessible
    // constructor without parameters (see Accessible).
    bool hasParamlessCtor =
        std::any_of(classType->ConstructSignatures().begin(), classType->ConstructSignatures().end(),
                    [](Signature *sig) { return sig->MinArgCount() == 0; });

    bool superHasParamlessCtor =
        std::any_of(superType->ConstructSignatures().begin(), superType->ConstructSignatures().end(),
                    [](Signature *sig) { return sig->MinArgCount() == 0; });
    if (!hasParamlessCtor || !superHasParamlessCtor) {
        return;
    }
    bool hasAccessibleParamlessCtor = std::any_of(
        superType->ConstructSignatures().begin(), superType->ConstructSignatures().end(),
        [](Signature *sig) { return sig->MinArgCount() == 0 && !sig->HasSignatureFlag(SignatureFlags::PRIVATE); });
    if (!hasAccessibleParamlessCtor) {
        LogError(diagnostic::EXTENDING_CLASS_WITH_PRIVATE_CTOR, {superType->Name()}, classDef->Super()->Start());
    }
}

void ETSChecker::CheckValidInheritance(ETSObjectType *classType, ir::ClassDefinition *classDef)
{
    if (classType->SuperType() == nullptr) {
        return;
    }
    auto *superType = classType->SuperType();
    CheckSuperclassAccessibleDefaultCtor(classType, superType, classDef);

    const auto &allProps = classType->GetAllProperties();
    auto const interfaceList = GetInterfaces(classType);
    CheckInheritedExplicitOverloadRedeclarationRequirement(classType);
    auto const instancePropNamesTransitive = CollectInstancePropsTransitive(classType);

    for (auto *it : allProps) {
        auto *node = it->Declaration()->Node();
        if (node->IsClassProperty() && node->AsClassProperty()->TsType() != nullptr &&
            node->AsClassProperty()->TsType()->IsTypeError()) {
            continue;
        }
        if (instancePropNamesTransitive.find(it->Name()) == instancePropNamesTransitive.end()) {
            continue;
        }

        const auto searchFlagsSuper = PropertySearchFlags::SEARCH_INSTANCE | PropertySearchFlags::SEARCH_IN_BASE |
                                      PropertySearchFlags::SEARCH_IN_INTERFACES |
                                      PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
        auto *foundInSuper = classType->SuperType()->GetProperty(it->Name(), searchFlagsSuper);

        ETSObjectType *interfaceFound = nullptr;
        if (foundInSuper != nullptr) {
            CheckProperties(classType, classDef, it, foundInSuper, interfaceFound);
        }

        varbinder::LocalVariable *foundInInterface = nullptr;
        for (auto *interface : interfaceList) {
            const auto searchFlagsInterfaces = PropertySearchFlags::SEARCH_INSTANCE_METHOD |
                                               PropertySearchFlags::SEARCH_IN_INTERFACES |
                                               PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
            auto *propertyFound = interface->GetProperty(it->Name(), searchFlagsInterfaces);
            if (propertyFound == nullptr) {
                continue;
            }
            foundInInterface = propertyFound;
            interfaceFound = interface;
            break;
        }
        if (foundInInterface == nullptr) {
            continue;
        }

        CheckProperties(classType, classDef, it, foundInInterface, interfaceFound);
    }
}

void ETSChecker::CheckProperties(ETSObjectType *classType, ir::ClassDefinition *classDef, varbinder::LocalVariable *it,
                                 varbinder::LocalVariable *found, ETSObjectType *interfaceFound)
{
    if (found->TsType() == nullptr) {
        GetTypeOfVariable(found);
    }

    if (IsVariableStatic(it) != IsVariableStatic(found)) {
        return;
    }

    if (!IsSameDeclarationType(it, found)) {
        if (CheckCompatibleDifferentDeclaration(this, it, found)) {
            return;
        }
    } else if (CheckOverloadDecl(it, found) || CheckFunctionDecl(it, found)) {
        return;
    }

    const char *targetType = ResolveInheritedMemberTargetType(it);

    if (interfaceFound != nullptr) {
        LogError(diagnostic::INHERITED_INTERFACE_TYPE_MISMATCH,
                 {classType->Name(), interfaceFound->Name(), targetType, it->Name()},
                 interfaceFound->GetDeclNode()->Start());
        return;
    }
    auto pos = classDef->Super() == nullptr ? classDef->Ident()->Start() : classDef->Super()->Start();
    LogError(it->HasFlag(varbinder::VariableFlags::READONLY) && !found->HasFlag(varbinder::VariableFlags::READONLY)
                 ? diagnostic::INHERITED_CLASS_MODIFIERS_MISMATCH
                 : diagnostic::INHERITED_CLASS_TYPE_MISMATCH,
             {classType->Name(), classType->SuperType()->Name(), targetType, it->Name()}, pos);
}

void ETSChecker::CheckReadonlyClassPropertyInImplementedInterface(ETSObjectType *classType,
                                                                  varbinder::LocalVariable *field)
{
    const auto searchFlag = PropertySearchFlags::SEARCH_ALL | PropertySearchFlags::SEARCH_IN_BASE |
                            PropertySearchFlags::SEARCH_IN_INTERFACES |
                            PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    const auto &interfaceList = GetInterfaces(classType);
    if (field == nullptr || field->Declaration() == nullptr || field->Declaration()->Node() == nullptr ||
        !field->Declaration()->Node()->IsClassProperty() ||
        !field->Declaration()->Node()->AsClassProperty()->IsReadonly()) {
        return;
    }

    for (auto *interface : interfaceList) {
        ES2PANDA_ASSERT(interface != nullptr);
        auto *propertyFound = interface->GetProperty(field->Name(), searchFlag);
        if (propertyFound == nullptr) {
            continue;
        }

        ES2PANDA_ASSERT(propertyFound->TsType() != nullptr);
        if (!propertyFound->TsType()->IsETSFunctionType()) {
            continue;
        }

        auto setter = propertyFound->TsType()->AsETSFunctionType()->FindSetter();
        if (setter != nullptr) {
            LogError(diagnostic::INTERFACE_PROPERTY_REQUIRES_SETTER, {interface->Name(), field->Name()},
                     field->Declaration()->Node()->Start());
        }
    }
}

// After Recheck/Rebind, OriginalNode() may not match field->Declaration()->Node() for the same logical property.
// Match by accessor name + ClassProperty in OriginalNode (pointer or same name with GETTER_SETTER); scan overloads.
static bool IsSyntheticAccessorForProperty(ir::MethodDefinition *method, util::StringView propName,
                                           ir::ClassProperty *prop)
{
    auto *func = method->Function();
    if (func == nullptr || (!func->IsGetter() && !func->IsSetter())) {
        return false;
    }
    if (!method->Key()->IsIdentifier() || method->Key()->AsIdentifier()->Name() != propName) {
        return false;
    }
    auto *on = method->OriginalNode();
    if (on == nullptr || !on->IsClassProperty()) {
        return false;
    }
    auto *onProp = on->AsClassProperty();
    if (onProp == prop) {
        return true;
    }
    if (!onProp->Key()->IsIdentifier() || onProp->Key()->AsIdentifier()->Name() != propName) {
        return false;
    }
    return (onProp->Modifiers() & ir::ModifierFlags::GETTER_SETTER) != 0U;
}

static bool MethodTreeHasGeneratedAccessor(ir::MethodDefinition *root, util::StringView propName,
                                           ir::ClassProperty *prop)
{
    if (root == nullptr) {
        return false;
    }
    if (IsSyntheticAccessorForProperty(root, propName, prop)) {
        return true;
    }
    for (auto *o : root->Overloads()) {
        if (MethodTreeHasGeneratedAccessor(o, propName, prop)) {
            return true;
        }
    }
    return false;
}

static bool HasGeneratedInterfaceFieldAccessors(ir::ClassDefinition *classDef, ir::ClassProperty *prop)
{
    if (classDef == nullptr || prop == nullptr || !prop->Key()->IsIdentifier()) {
        return false;
    }
    const util::StringView propName = prop->Key()->AsIdentifier()->Name();
    for (auto *node : classDef->Body()) {
        if (node->IsMethodDefinition() && MethodTreeHasGeneratedAccessor(node->AsMethodDefinition(), propName, prop)) {
            return true;
        }
    }
    return false;
}

void ETSChecker::TransformProperties(ETSObjectType *classType)
{
    auto propertyList = classType->Fields();
    auto *const classDef = classType->GetDeclNode()->AsClassDefinition();

    for (auto *const field : propertyList) {
        ES2PANDA_ASSERT(field->Declaration()->Node()->IsClassProperty());
        auto *const originalProp = field->Declaration()->Node()->AsClassProperty();

        if ((originalProp->Modifiers() & ir::ModifierFlags::GETTER_SETTER) == 0U) {
            continue;
        }

        // Recheck may run checker again for the same class. If accessors for this property were already generated,
        // skip transforming it again to keep class body/method scope stable.
        if (HasGeneratedInterfaceFieldAccessors(classDef, originalProp)) {
            continue;
        }

        if (!field->HasFlag(varbinder::VariableFlags::PUBLIC)) {
            LogError(diagnostic::INTERFACE_PROP_NOT_PUBLIC, {}, field->Declaration()->Node()->Start());
        }
        CheckReadonlyClassPropertyInImplementedInterface(classType, field);
        classType->RemoveProperty<checker::PropertyType::INSTANCE_FIELD>(field);
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        GenerateGetterSetterPropertyAndMethod(originalProp, classType);
    }
}

void ETSChecker::CheckGetterSetterProperties(ETSObjectType *classType)
{
    auto const checkGetterSetter = [this](varbinder::LocalVariable *var, util::StringView name) {
        auto const *type = var->TsType()->AsETSFunctionType();
        auto const *sigGetter = type->FindGetter();
        auto const *sigSetter = type->FindSetter();

        for (auto const *sig : type->CallSignatures()) {
            if (!sig->Function()->IsGetter() && !sig->Function()->IsSetter()) {
                LogError(diagnostic::METHOD_ACCESSOR_COLLISION, {name}, sig->Function()->Start());
                return;
            }
            // #31254 Check duplicate accessor for extension accessor
            if (sig != sigGetter && sig != sigSetter && !sig->IsExtensionAccessor()) {
                LogError(diagnostic::DUPLICATE_ACCESSOR, {}, sig->Function()->Start());
                return;
            }
        }
    };

    for (const auto &[name, var] : classType->InstanceMethods()) {
        if (IsVariableGetterSetter(var)) {
            checkGetterSetter(var, name);
        }
    }

    for (const auto &[name, var] : classType->StaticMethods()) {
        if (IsVariableGetterSetter(var)) {
            checkGetterSetter(var, name);
        }
    }
}

static Type *GetApparentTypeUtilityTypes(checker::ETSChecker *checker, Type *type)
{
    if (type->IsETSReadonlyType()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return checker->GetApparentType(type->AsETSReadonlyType()->GetUnderlying()->GetConstraintType());
    }
    if (type->IsETSAwaitedType()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return checker->GetApparentType(type->AsETSAwaitedType()->GetUnderlying()->GetConstraintType());
    }
    if (type->IsETSReturnTypeUtilityType()) {
        // When a ReturnType<T> was created for a type parameter, we don't know the return type of it when emitting the
        // functions. Using any type makes it possible to accept every possible type here in the bytecode.
        return checker->GlobalETSAnyType();
    }
    if (type->IsETSPartialTypeParameter()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return checker->CreatePartialType(
            // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
            checker->GetApparentType(type->AsETSPartialTypeParameter()->GetUnderlying()->GetConstraintType()));
    }
    if (type->IsETSNonNullishType()) {
        auto *underlying = type->AsETSNonNullishType()->GetConstraintOrUnderlying();
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return checker->GetApparentType(underlying);
    }
    return type;
}

static Type *ResolveApparentNonNullishForCache(ETSChecker *checker, ETSNonNullishType *nonNullishType)
{
    auto *underlying = nonNullishType->GetConstraintOrUnderlying();
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return checker->GetNonNullishType(checker->GetApparentType(underlying));
}

static Type *ResolveApparentUnionForCache(ETSChecker *checker, ETSUnionType *unionType)
{
    bool differ = false;
    std::vector<Type *> newConstituent;
    for (auto const &ct : unionType->ConstituentTypes()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        newConstituent.push_back(checker->GetApparentType(ct));
        differ |= (newConstituent.back() != ct);
    }

    if (!differ) {
        return unionType->NormalizedType();
    }
    auto *un = checker->CreateETSUnionType(std::move(newConstituent));
    return un->IsETSUnionType() ? un->AsETSUnionType()->NormalizedType() : un;
}

// This function computes effective runtime view of type
Type *ETSChecker::GetApparentType(Type *type)
{
    auto currChecker = compiler::GetPhaseManager()->Context()->GetChecker()->AsETSChecker();
    auto &apparentTypes = currChecker->apparentTypes_;

    if (auto it = apparentTypes.find(type); LIKELY(it != apparentTypes.end())) {
        return it->second;
    }

    auto cached = [&apparentTypes, type](Type *res) {
        if (type != res) {
            apparentTypes.insert({type, res});
        }
        return apparentTypes.insert({res, res}).first->second;
    };

    ES2PANDA_ASSERT(type != nullptr);
    if (type->IsETSTypeParameter()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return cached(GetApparentType(type->AsETSTypeParameter()->GetConstraintType()));
    }

    if (type->IsETSWildcardType()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return cached(GetApparentType(type->AsETSWildcardType()->GetUnderlying()->GetConstraintType()));
    }

    if (type->IsETSTypeAliasType()) {
        //  For the recursive type aliases its target type is not ready at the moment of union type creation
        //  (and assemblyLUB type constructing).
        if (auto *targetType = type->AsETSTypeAliasType()->GetTargetType(); targetType != nullptr) {
            // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
            return cached(GetApparentType(targetType));
        }
        return type;
    }
    if (type->IsETSNonNullishType()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return cached(ResolveApparentNonNullishForCache(this, type->AsETSNonNullishType()));
    }

    if (type->IsETSArrayType()) {
        return cached(type);
    }

    if (type->IsETSStringType()) {
        return GlobalBuiltinETSStringType();
    }
    if (type->IsETSUnionType()) {
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return cached(ResolveApparentUnionForCache(this, type->AsETSUnionType()));
    }
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return cached(GetApparentTypeUtilityTypes(this, type));
}

Type const *ETSChecker::GetApparentType(Type const *type) const
{
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return const_cast<Type const *>(const_cast<ETSChecker *>(this)->GetApparentType(const_cast<Type *>(type)));
}

void ETSChecker::ComputeApparentType(Type *type)
{
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    [[maybe_unused]] auto x = GetApparentType(type);
}

Type *ETSChecker::GetConstantBuiltinType(Type *type)
{
    ES2PANDA_ASSERT(type->IsETSObjectType() && type->AsETSObjectType()->HasObjectFlag(ETSObjectFlags::UNBOXABLE_TYPE));

    auto &cache = constantBuiltinTypesCache_;
    if (auto it = cache.find(type); it != cache.end()) {
        auto res = it->second;
        ES2PANDA_ASSERT(res->IsConstantType());
        return res;
    }

    auto cloned = type->Clone(this);
    cloned->AddTypeFlag(TypeFlag::CONSTANT);
    cache.insert({type, cloned});
    return cloned;
}

void ETSChecker::CheckInvokeMethodsLegitimacy(ETSObjectType *const classType)
{
    if (classType->HasObjectFlag(ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY)) {
        return;
    }

    auto searchFlag = PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::SEARCH_IN_BASE |
                      PropertySearchFlags::SEARCH_STATIC_METHOD |
                      PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;

    auto *const invokeMethod = classType->GetProperty(compiler::Signatures::STATIC_INVOKE_METHOD, searchFlag);
    if (invokeMethod == nullptr) {
        classType->AddObjectFlag(ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY);
        return;
    }

    auto *const instantiateMethod = classType->GetProperty(compiler::Signatures::STATIC_INSTANTIATE_METHOD, searchFlag);
    if (instantiateMethod != nullptr) {
        LogError(diagnostic::STATIC_METH_IN_CLASS_AND_INTERFACE,
                 {compiler::Signatures::STATIC_INVOKE_METHOD, compiler::Signatures::STATIC_INSTANTIATE_METHOD,
                  classType->Name()},
                 classType->GetDeclNode()->Start());
    }
    classType->AddObjectFlag(ETSObjectFlags::CHECKED_INVOKE_LEGITIMACY);
}

}  // namespace ark::es2panda::checker
