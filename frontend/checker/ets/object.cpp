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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/flowState.h"
#include "checker/objectMembers.h"
#include "checker/queryCacheScope.h"
#include "checker/scopeContext.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classElement.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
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
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include "lexer/token/number.h"
#include "util/diagnostic.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"
#include "varbinder/variableFlags.h"

#include <functional>
#include <iterator>
#include <string_view>

namespace ark::es2panda::checker {

using TypeSet = std::unordered_set<varbinder::Variable *>;

static bool CheckDefaultTypeParameter(Checker *checker, const ir::TSTypeParameter *param, TypeSet &typeParameterDecls);
static void SetUpTypeParameterConstraint(Checker *checker, ir::TSTypeParameter *param);

struct Accessor final {
    bool isGetter {false};
    bool isSetter {false};
    bool isExternal {false};
};

static void GetInterfacesOfClass(Checker *checker, ObjectType *type);
static void GetInterfacesOfClass(Checker *checker, ObjectType *type, ArenaVector<ObjectType *> &interfaces);
static void AddAccessorFlagsForOptionalPropInterface(Checker *checker, ObjectType *classType, ObjectType *interfaceType,
                                                     ir::MethodDefinition *ifaceMethod);
static void CheckInterfaceFunctions(Checker *checker, ObjectType *classType);
static bool CheckInheritedOverloadApplications(Checker *checker, ObjectType *type,
                                               const lexer::SourcePosition &pos);
static void AddImplementedSignature(std::vector<Signature const *> *implementedSignatures,
                                    varbinder::LocalVariable *function, MethodType *it);
static void AddOptionalProps(std::vector<MethodType *> *optionalPropSignatures, varbinder::LocalVariable *function);
static void CheckConstructors(Checker *checker, ir::ClassDefinition *classDef, ObjectType *classType);
static void FindAssignments(Checker *checker, const ir::AstNode *node, const varbinder::LocalVariable *classVar,
                            bool &initialized);
static void CheckConstFields(Checker *checker, const ObjectType *classType);
static void CheckConstFieldInitialized(Checker *checker, const ObjectType *classType,
                                       varbinder::LocalVariable *classVar);
static void CheckConstFieldInitialized(Checker *checker, Signature const *signature,
                                       varbinder::LocalVariable *classVar);
static void CheckCyclicConstructorCall(Checker *checker, Signature const *signature);
static void CheckImplicitSuper(Checker *checker, ObjectType *classType, Signature const *ctorSig);
static void CheckThisOrSuperCallInConstructor(Checker *checker, ObjectType *classType, Signature const *ctorSig);
static void CheckExpressionsInConstructor(Checker *checker, const ArenaVector<const ir::Expression *> &arguments);
static ArenaVector<const ir::Expression *> CheckMemberOrCallOrObjectExpressionInConstructor(Checker *checker,
                                                                                            const ir::Expression *arg);
static void CheckValidInheritance(Checker *checker, ObjectType *classType, ir::ClassDefinition *classDef);
static void CheckProperties(Checker *checker, ObjectType *classType, ir::ClassDefinition *classDef,
                            varbinder::LocalVariable *it, varbinder::LocalVariable *found, ObjectType *interfaceFound);
static void CheckGetterSetterProperties(Checker *checker, ObjectType *classType);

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
    if (constraint == nullptr || !constraint->IsTypeReference()) {
        return nullptr;
    }

    auto *const referencePart = constraint->AsTypeReference()->Part();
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

    if (constraint->IsUnionType()) {
        for (auto *const type : constraint->AsUnionType()->Types()) {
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
        if (type == nullptr || !type->IsTypeParameter()) {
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

struct TypeParameterCycleDetectionContext final {
    Checker *checker;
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

static bool DetectConstraintCycles(Checker *checker, const ir::TSTypeParameterDeclaration *typeParams,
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
                                      Checker *checker)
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
                                  Checker *checker)
{
    auto readonlyCheck = [](varbinder::LocalVariable const *var, bool isParent, bool isReadonly,
                            varbinder::LocalVariable const *counterpart) {
        if (!var->TsType()->IsMethodType()) {
            return true;
        }

        auto *functionType = var->TsType()->AsMethodType();
        bool getter = HasOrdinaryAccessor(functionType, AccessorKind::GETTER);
        bool setter = HasOrdinaryAccessor(functionType, AccessorKind::SETTER);
        if (!getter && !setter) {
            return false;
        }

        if (!isParent && !setter && !isReadonly) {
            // Accessor-only rules apply when the counterpart is also an accessor (method type). A getter-only member
            // may override a plain field (e.g. subclass getter over super field that implements an interface accessor).
            if (counterpart->TsType() == nullptr || !counterpart->TsType()->IsMethodType()) {
                return true;
            }
            return false;
        }

        if (isParent && setter && isReadonly) {
            return false;
        }

        return true;
    };

    CheckGetterSetterOverride(child, parent, checker);
    bool checkChild =
        readonlyCheck(child, false, parent->Declaration()->Type() == varbinder::DeclType::READONLY, parent);
    bool checkParent =
        readonlyCheck(parent, true, child->Declaration()->Type() == varbinder::DeclType::READONLY, child);
    return checkChild && checkParent && (child->TsType()->IsMethodType() || parent->TsType()->IsMethodType());
}

bool Checker::ReportInterfaceAccessorTypeMismatchIfNeeded(MethodType *propType, util::StringView propName,
                                                          const lexer::SourcePosition &errorPos)
{
    if (propType == nullptr) {
        return false;
    }

    // This validates one declaration's paired property types. An inherited
    // broader setter can coexist with a narrower setter as an overload; it is
    // not the write half of the descendant's getter declaration.
    for (auto *getter : propType->CallSignatures()) {
        if (!getter->HasSignatureFlag(SignatureFlags::GETTER) || getter->IsExtensionAccessor() ||
            getter->Owner() == nullptr || getter->Owner()->GetDeclNode() == nullptr) {
            continue;
        }
        getter = ResolveInferredReturnType(this, getter);
        for (auto *setter : propType->CallSignatures()) {
            if (!setter->HasSignatureFlag(SignatureFlags::SETTER) || setter->IsExtensionAccessor() ||
                setter->Params().size() != 1U || setter->Owner() == nullptr ||
                getter->Owner()->GetDeclNode() != setter->Owner()->GetDeclNode()) {
                continue;
            }
            auto *getterType = getter->ReturnType();
            auto *setterType = setter->Params()[0]->TsType();
            if (!Relation()->IsIdenticalTo(getterType, setterType)) {
                LogError(diagnostic::PROP_INCOMPAT, {getterType, setterType, propName}, errorPos);
                return true;
            }
        }
    }
    return false;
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
    if (!child->TsType()->IsMethodType() || !parent->TsType()->IsMethodType()) {
        return true;
    }

    const auto *childType = child->TsType()->AsMethodType();
    const auto *parentType = parent->TsType()->AsMethodType();
    bool childIsField = HasOrdinaryAccessor(childType, AccessorKind::GETTER) ||
                        HasOrdinaryAccessor(childType, AccessorKind::SETTER);
    bool parentIsField = HasOrdinaryAccessor(parentType, AccessorKind::GETTER) ||
                         HasOrdinaryAccessor(parentType, AccessorKind::SETTER);
    return childIsField == parentIsField;
}

static bool CheckCompatibleDifferentDeclaration(Checker *checker, varbinder::LocalVariable *it,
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

static bool CheckObjectTypeAndSuperType(Checker *checker, ObjectType *type)
{
    if (type->HasObjectFlag(ObjectFlags::RESOLVED_SUPER)) {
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
        type->SetSuperType(checker->GlobalObjectType());
        return true;
    }

    if (classDef->Super() == nullptr || !classDef->Super()->IsTypeNode()) {
        type->MarkHeaderResolved(ObjectFlags::RESOLVED_SUPER);
        if (type != checker->GlobalObjectType() && !type->IsNotBaseObject()) {
            type->SetSuperType(checker->GlobalObjectType());
        }
        return true;
    }

    return false;
}

static ir::AstNode *ResolveBaseTypeReference(ir::AstNode *node)
{
    ES2PANDA_ASSERT(node->IsTypeReference());
    do {
        auto *name = node->AsTypeReference()->Part()->GetIdent();

        ES2PANDA_ASSERT(name->IsIdentifier());
        if (varbinder::Binder::IsSpecialName(name->Name())) {
            return node;
        }
        auto *var = name->AsIdentifier()->Variable();
        if (var == nullptr) {
            return node;
        }
        auto *declNode = var->Declaration()->Node();
        if (!declNode->IsTSTypeAliasDeclaration()) {
            return declNode;
        }
        node = declNode->AsTSTypeAliasDeclaration()->TypeAnnotation();
    } while (node->IsTypeReference());
    return node;
}

static bool CheckUtilityTypeInheritance(ir::ClassDefinition *classDef, Checker *checker)
{
    if (!classDef->Super()->IsTypeReference()) {
        return true;
    }

    auto typeAnnotation = ResolveBaseTypeReference(classDef->Super());
    if (typeAnnotation->IsTypeReference()) {
        const std::string_view &utilityType = typeAnnotation->AsTypeReference()->Part()->GetIdent()->Name().Utf8();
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

static bool ComputeSuperType(Checker *checker, ObjectType *type)
{
    if (CheckObjectTypeAndSuperType(checker, type)) {
        return true;
    }
    auto *classDef = type->GetDeclNode()->AsClassDefinition();

    TypeStackElement tse(checker, type, {{diagnostic::CYCLIC_INHERITANCE, {type->Name()}}}, classDef->Ident()->Start());
    if (tse.HasTypeError()) {
        type->MarkHeaderResolved(ObjectFlags::RESOLVED_SUPER);
        return false;
    }

    if (!CheckUtilityTypeInheritance(classDef, checker)) {
        return false;
    }

    auto *superType = checker::TypeResolver(checker).Resolve(classDef->Super()->AsTypeNode());
    if (superType == nullptr) {
        return true;
    }
    if (!superType->IsObjectType() || !superType->AsObjectType()->HasObjectFlag(ObjectFlags::CLASS) ||
        superType->AsObjectType()->HasTypeFlag(TypeFlag::ENUM)) {
        checker->LogError(diagnostic::EXTENDING_UTILITY_TYPE, {classDef->Ident()->Name()}, classDef->Super()->Start());
        type->SetSuperType(checker->GlobalObjectType());
        return true;
    }

    ObjectType *superObj = superType->AsObjectType();

    // struct node has class definition, too
    if (superObj->GetDeclNode()->Parent()->IsStructDeclaration()) {
        checker->LogError(diagnostic::EXTENDING_STRUCT, {classDef->Ident()->Name()}, classDef->Super()->Start());
    }

    if (superObj->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        checker->LogError(diagnostic::EXTENDING_FINAL, {}, classDef->Super()->Start());
        /* It still makes sense to treat superObj as the supertype in future checking */
    }
    if (checker->GetSuperType(superObj->GetOriginalBaseType()) == nullptr) {
        superObj = checker->GlobalObjectType();
    }
    type->SetSuperType(superObj);
    type->MarkHeaderResolved(ObjectFlags::RESOLVED_SUPER);
    return true;
}

ObjectType *Checker::GetSuperType(ObjectType *type)
{
    if (type->GetBaseType() != nullptr) {
        ResolveApplicationHeader(this, type);
        return type->SuperType();
    }
    ComputeSuperType(this, type);
    if (type == GlobalObjectType()) {
        return GlobalObjectType();
    }
    return type->SuperType();
}

static bool ProcessTypeArguments(ObjectType *currentInterface, std::unordered_set<Type *> *extendsSet)
{
    bool isTypeArgumentsDiff = false;
    for (auto *typeArgument : currentInterface->TypeArguments()) {
        if (!typeArgument->IsAnyType()) {
            isTypeArgumentsDiff = extendsSet->insert(typeArgument).second || isTypeArgumentsDiff;
        }
    }
    return isTypeArgumentsDiff;
}

static bool ProcessInterfaceBaseTypesRecursively(ObjectType *currentInterface, std::unordered_set<Type *> *extendsSet,
                                                 ObjectType *&baseType, bool isBaseTypeSame)
{
    auto const interfaceList = currentInterface->AsObjectType()->Interfaces();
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

ObjectType *ObjectType::ProcessInterfaceBaseType(std::unordered_set<Type *> *extendsSet)
{
    auto const interfaceList = this->AsObjectType()->Interfaces();
    bool isBaseTypeSame = true;
    bool isTypeArgumentsDiff = false;
    ObjectType *baseType = nullptr;
    if (interfaceList.empty()) {
        auto *originalBaseType = this->GetOriginalBaseType();
        isBaseTypeSame = isBaseTypeSame && !extendsSet->insert(originalBaseType).second;
        baseType = originalBaseType->AsObjectType();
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

static void ValidateImplementedInterface(Checker *checker, ObjectType *type, Type *interface,
                                         std::unordered_set<Type *> *extendsSet, const lexer::SourcePosition &pos,
                                         bool isImplementsClause)
{
    ES2PANDA_ASSERT_POS(interface != nullptr, checker->GetPositionForDiagnostic());
    if (interface->IsObjectType() && interface->AsObjectType()->HasObjectFlag(ObjectFlags::CLASS)) {
        checker->LogError(isImplementsClause ? diagnostic::NOT_INTERFACE : diagnostic::INTERFACE_EXTENDS_CLASS, {},
                          pos);
        return;
    }
    if (!interface->IsObjectType() || !interface->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE)) {
        checker->LogError(diagnostic::NOT_INTERFACE, {}, pos);
        return;
    }
    auto *applied = interface->AsObjectType();
    ObjectType *baseType = applied->ProcessInterfaceBaseType(extendsSet);
    if (baseType != nullptr) {
        checker->LogError(diagnostic::CONFLICTING_GENERIC_INTERFACE_IMPLS, {baseType}, pos);
        return;
    }

    checker->GetInterfaces(applied->GetOriginalBaseType());
    auto *declNode = applied->GetDeclNode()->AsTSInterfaceDeclaration();
    if (declNode->TsType() != nullptr && declNode->TsType()->IsTypeError()) {
        return;
    }
    type->AddInterface(applied);
}

static void GetInterfacesOfClass(Checker *checker, ObjectType *type)
{
    if (type->HasObjectFlag(ObjectFlags::RESOLVED_INTERFACES)) {
        return;
    }

    const auto *declNode = type->GetDeclNode()->AsClassDefinition();

    std::unordered_set<Type *> extendsSet;
    for (auto *it : declNode->Implements()) {
        ValidateImplementedInterface(checker, type, checker::TypeResolver(checker).Resolve(it->Expr()->AsTypeNode()),
                                     &extendsSet, it->Start(), true);
    }
    type->MarkHeaderResolved(ObjectFlags::RESOLVED_INTERFACES);
}

static void GetInterfacesOfInterface(Checker *checker, ObjectType *type)
{
    if (type->HasObjectFlag(ObjectFlags::RESOLVED_INTERFACES)) {
        return;
    }

    auto *declNode = type->GetDeclNode()->AsTSInterfaceDeclaration();
    if (declNode->TsType() != nullptr && declNode->TsType()->IsTypeError()) {
        return;
    }

    TypeStackElement tse(checker, type, {{diagnostic::CYCLIC_INHERITANCE, {type->Name()}}}, declNode->Id()->Start());
    if (tse.HasTypeError()) {
        declNode->SetTsType(checker->GlobalTypeError());
        return;
    }

    std::unordered_set<Type *> extendsSet;
    for (auto *it : declNode->Extends()) {
        ValidateImplementedInterface(checker, type, checker::TypeResolver(checker).Resolve(it->Expr()->AsTypeNode()),
                                     &extendsSet, it->Start(), false);
    }
    if (declNode->TsType() == nullptr || !declNode->TsType()->IsTypeError()) {
        type->MarkHeaderResolved(ObjectFlags::RESOLVED_INTERFACES);
    }
}

ArenaVector<ObjectType *> const &Checker::GetInterfaces(ObjectType *type)
{
    if (type->GetBaseType() != nullptr) {
        ResolveApplicationHeader(this, type);
        return type->Interfaces();
    }
    ES2PANDA_ASSERT(type->GetDeclNode()->IsClassDefinition() || type->GetDeclNode()->IsTSInterfaceDeclaration());

    if (type->GetDeclNode()->IsClassDefinition()) {
        GetInterfacesOfClass(this, type);
    } else {
        GetInterfacesOfInterface(this, type);
    }

    return type->Interfaces();
}

std::pair<ArenaVector<Type *>, bool> Checker::CreateUnconstrainedTypeParameters(
    ir::TSTypeParameterDeclaration const *typeParams)
{
    bool isValid = true;
    ArenaVector<Type *> result {Allocator()->Adapter()};
    checker::ScopeContext scopeCtx(this, typeParams->Scope());

    TypeSet typeParameterDecls {};

    for (auto *const typeParam : typeParams->Params()) {
        isValid &= CheckDefaultTypeParameter(this, typeParam, typeParameterDecls);
        result.emplace_back(SetUpParameterType(typeParam));
    }

    return {result, isValid};
}

bool Checker::ValidateTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams)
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

        auto *const constraintType = checker::TypeResolver(this).Resolve(typeParam->Constraint());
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

bool Checker::PrecheckTypeParameterConstraintCycles(ir::TSTypeParameterDeclaration const *typeParams)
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

void Checker::AssignTypeParameterConstraints(ir::TSTypeParameterDeclaration const *typeParams)
{
    ConstraintCheckScope ctScope(this);
    // The type parameter might be used in the constraint, like 'K extend Comparable<K>',
    // so we need to create their type first, then set up the constraint
    for (auto *const param : typeParams->Params()) {
        SetUpTypeParameterConstraint(this, param);
    }
    ctScope.TryCheckConstraints();
}

static bool CheckDefaultTypeParameter(Checker *checker, const ir::TSTypeParameter *param, TypeSet &typeParameterDecls)
{
    bool ok = true;
    const auto typeParamVar = param->Name()->Variable();
    if (typeParameterDecls.count(typeParamVar) != 0U) {
        checker->LogError(diagnostic::DUPLICATE_TYPE_PARAM, {param->Name()->Name().Utf8()}, param->Start());
        return false;
    }

    std::function<void(ir::AstNode *)> checkDefault = [&typeParameterDecls, checker, &checkDefault,
                                                       &ok](ir::AstNode *node) -> void {
        if (node->IsTypeReferencePart()) {
            ir::TypeReferencePart *defaultTypePart = node->AsTypeReferencePart();
            if (defaultTypePart->Name()->IsTSQualifiedName()) {
                checker->Analyzer().CheckNode(defaultTypePart->Name());
            }
            if (checker->IsFixedArray(defaultTypePart) || checker->IsValueArray(defaultTypePart)) {
                checker->Analyzer().CheckNode(defaultTypePart);
            }
            auto *const variable = defaultTypePart->GetIdent()->Variable();
            auto defaultType = variable == nullptr ? defaultTypePart->TsType() : variable->TsType();
            if (defaultType == nullptr && variable != nullptr &&
                (variable->Flags() & varbinder::VariableFlags::TYPE_PARAMETER) != 0U &&
                typeParameterDecls.count(variable) == 0U) {
                checker->LogError(diagnostic::TYPE_PARAM_USE_BEFORE_DEFINE,
                                  {defaultTypePart->Name()->AsIdentifier()->Name().Utf8()}, node->Start());
                variable->SetTsType(checker->GlobalTypeError());
                ok = false;
            } else if (defaultType != nullptr && defaultType->IsTypeError()) {
                ok = false;
            }
        }
        node->Iterate(checkDefault);
    };

    if (param->DefaultType() != nullptr) {
        TypeStackElement tse(checker, param->DefaultType(), {{diagnostic::TYPE_PARAM_CIRCULAR_DEFAULT_TYPE}},
                             param->DefaultType()->Start());
        if (tse.HasTypeError()) {
            return false;
        }

        param->DefaultType()->Iterate(checkDefault);
    }

    typeParameterDecls.emplace(typeParamVar);
    return ok;
}

static void SetUpReferencedTypeParameterConstraints(Checker *checker, ir::TSTypeParameter *const param,
                                                    ir::TypeNode *typeNode, varbinder::Scope *paramScope,
                                                    const TypeSet &localTypeParams)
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
            SetUpTypeParameterConstraint(checker, found->Declaration()->Node()->AsTSTypeParameter());
        }
    }
}

static void SetUpDefaultTypeDependenciesIfNeeded(Checker *checker, ir::TSTypeParameter *const param,
                                                 ir::TypeNode *defaultType, varbinder::Scope *paramScope,
                                                 const TypeSet &localTypeParams)
{
    if (defaultType->IsTypeReference()) {
        const auto typeName = defaultType->AsTypeReference()->Part()->GetIdent()->Name();
        auto *found = paramScope->FindLocal(typeName, varbinder::ResolveBindingOptions::BINDINGS);
        if (found == nullptr) {
            SetUpReferencedTypeParameterConstraints(checker, param, defaultType, paramScope, localTypeParams);
        }
        return;
    }

    SetUpReferencedTypeParameterConstraints(checker, param, defaultType, paramScope, localTypeParams);
}

static void SetUpTypeParameterConstraint(Checker *checker, ir::TSTypeParameter *const param)
{
    TypeParameter *const paramType = param->Name()->Variable()->TsType()->AsTypeParameter();
    if (paramType->GetConstraintType() != nullptr) {
        return;
    }
    auto *const typeParamDecl = param->Parent()->AsTSTypeParameterDeclaration();
    auto *const paramScope = typeParamDecl->Scope();
    auto const localTypeParams = CollectLocalTypeParameters(typeParamDecl);

    if (param->Constraint() != nullptr) {
        SetUpReferencedTypeParameterConstraints(checker, param, param->Constraint(), paramScope, localTypeParams);
        auto *constraintType = checker::TypeResolver(checker).Resolve(param->Constraint());
        if (constraintType == paramType) {
            checker->LogError(diagnostic::TYPE_PARAM_CIRCULAR_CONSTRAINT, {param->Name()->Name().Utf8()},
                              param->Constraint()->Start());
            constraintType = checker->GlobalTypeError();
        }
        paramType->SetConstraintType(constraintType);
    } else {
        paramType->SetConstraintType(checker->GlobalAnyType());
    }

    if (param->DefaultType() != nullptr) {
        SetUpDefaultTypeDependenciesIfNeeded(checker, param, param->DefaultType(), paramScope, localTypeParams);
        // NOTE: #14993 ensure default matches constraint
        paramType->SetDefaultType(checker::TypeResolver(checker).Resolve(param->DefaultType()));
    }
}

TypeParameter *Checker::SetUpParameterType(ir::TSTypeParameter *const param)
{
    auto *const var = param->Name()->Variable();
    ES2PANDA_ASSERT(var != nullptr);

    if (var->TsType() != nullptr) {
        return var->TsType()->AsTypeParameter();
    }

    auto variance = param->HasAnyModifier(ir::ModifierFlags::OUT)  ? TypeParameter::Variance::OUT
                    : param->HasAnyModifier(ir::ModifierFlags::IN) ? TypeParameter::Variance::IN
                                                                   : TypeParameter::Variance::INVARIANT;
    auto *const paramType = Allocator()->New<TypeParameter>(Types(), param, false, variance);
    ES2PANDA_ASSERT(paramType != nullptr);
    paramType->SetVariable(param->Variable());
    // Publish the binder identity before resolving recursive bounds. Missing
    // bounds remain a construction dependency; never store a provisional Any
    // that can escape into a completed relation or runtime projection cache.
    var->SetTsType(paramType);
    return paramType;
}

static void CreateTypeForClassOrInterfaceTypeParameters(Checker *checker, ObjectType *type)
{
    if (type->HasObjectFlag(ObjectFlags::RESOLVED_TYPE_PARAMS) || !type->TypeArguments().empty()) {
        return;
    }

    ir::TSTypeParameterDeclaration *typeParams = type->GetDeclNode()->IsClassDefinition()
                                                     ? type->GetDeclNode()->AsClassDefinition()->TypeParams()
                                                     : type->GetDeclNode()->AsTSInterfaceDeclaration()->TypeParams();
    if (typeParams == nullptr) {
        type->MarkHeaderResolved(ObjectFlags::RESOLVED_TYPE_PARAMS);
        return;
    }
    auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(typeParams);
    type->SetTypeArguments(std::move(typeParamTypes));
    if (ok) {
        ok = checker->ValidateTypeParameterConstraints(typeParams);
    }
    if (ok) {
        checker->AssignTypeParameterConstraints(typeParams);
    }
    type->MarkHeaderResolved(ObjectFlags::RESOLVED_TYPE_PARAMS);
}

Type *Checker::BuildBasicInterfaceProperties(ir::TSInterfaceDeclaration *interfaceDecl)
{
    auto *var = interfaceDecl->Id()->Variable();
    if (var == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    auto *interfaceType = ReserveObjectDeclaration(this, interfaceDecl);
    if (interfaceType == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }
    // NOTE(vpukhov): #31391 node type is not set

    FlowScope flow(Analyzer());
    ConstraintCheckScope ctScope(this);
    CreateTypeForClassOrInterfaceTypeParameters(this, interfaceType);

    GetInterfaces(interfaceType);
    if (interfaceDecl->TsType() != nullptr && interfaceDecl->TsType()->IsTypeError()) {
        ctScope.TryCheckConstraints();
        return GlobalTypeError();
    }
    interfaceType->SetSuperType(GlobalObjectType());
    interfaceType->MarkHeaderResolved(ObjectFlags::RESOLVED_SUPER);
    CompleteObjectHeaderApplications(this, interfaceType);

    ctScope.TryCheckConstraints();

    // Skip this check if the builtins are not initialized.
    // They will be initialized in different order,
    // and it is possible that the MethodType interface is not yet created.
    if (BuiltinsInitialized()) {  // NOTE(vpukhov): #31391
        CheckInheritedOverloadApplications(this, interfaceType, interfaceDecl->Id()->Start());
        CheckInterfaceFunctions(this, interfaceType);
        CheckInheritedExplicitOverloadRedeclarationRequirement(interfaceType);
    }
    CheckInterfaceAnnotations(interfaceDecl);

    return interfaceType;
}

Type *Checker::BuildBasicClassProperties(ir::ClassDefinition *classDef)
{
    if (classDef->HasAnyModifier(ir::ModifierFlags::FINAL) && classDef->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        LogError(diagnostic::ABSTRACT_IS_FINAL, {}, classDef->Start());
    }

    auto *var = classDef->Ident()->Variable();
    if (var == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    auto *classType = ReserveObjectDeclaration(this, classDef);
    if (classType == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        return GlobalTypeError();
    }

    classDef->SetTsType(classType);  // NOTE(vpukhov): #31391 type is set

    ConstraintCheckScope ctScope(this);
    CreateTypeForClassOrInterfaceTypeParameters(this, classType);

    FlowScope flow(Analyzer());

    GetSuperType(classType);
    GetInterfaces(classType);
    CompleteObjectHeaderApplications(this, classType);
    ctScope.TryCheckConstraints();
    CheckClassAnnotations(classDef);
    return classType;
}

static std::vector<Signature const *> CollectAbstractSignaturesFromObject(Checker *checker, const ObjectType *objType)
{
    std::vector<Signature const *> abstracts;
    for (const auto &prop : objType->Methods(checker)) {
        if (prop->Declaration()->Node()->IsOverloadDeclaration()) {
            continue;
        }

        checker->GetTypeOfVariable(prop);

        if (!prop->TsType()->IsMethodType()) {
            continue;
        }

        for (auto *sig : prop->TsType()->AsMethodType()->CallSignatures()) {
            if (sig->HasSignatureFlag(SignatureFlags::ABSTRACT) && !sig->HasSignatureFlag(SignatureFlags::PRIVATE)) {
                abstracts.push_back(sig);
            }
        }
    }

    return abstracts;
}

static void CreateFunctionTypesFromAbstracts(Checker *checker, const std::vector<Signature const *> &abstracts,
                                             std::vector<MethodType *> *target)
{
    for (auto *it : abstracts) {
        auto name = it->Function()->Id()->Name();
        auto *found = checker->FindFunctionInVectorGivenByName(name, *target);
        if (found != nullptr) {
            *std::find(target->begin(), target->end(), found) = found->WithAddedSignature(it);
        } else {
            target->push_back(checker->Allocator()->New<MethodType>(
                checker->Types(), name, ArenaVector<Signature const *> {{it}, checker->Allocator()->Adapter()}));
        }
    }
}

static void ComputeAbstractsFromInterface(Checker *checker, ComputedAbstracts &cachedComputedAbstracts,
                                          ObjectType *interfaceType)
{
    auto cached = cachedComputedAbstracts.find(interfaceType);
    if (cached != cachedComputedAbstracts.end()) {
        return;
    }

    for (auto *it : interfaceType->Interfaces()) {
        ComputeAbstractsFromInterface(checker, cachedComputedAbstracts, it);
    }

    std::vector<MethodType *> merged;
    CreateFunctionTypesFromAbstracts(checker, CollectAbstractSignaturesFromObject(checker, interfaceType), &merged);
    std::unordered_set<ObjectType *> abstractInheritanceTarget;

    for (auto *interface : interfaceType->Interfaces()) {
        auto found = cachedComputedAbstracts.find(interface);
        ES2PANDA_ASSERT_POS(found != cachedComputedAbstracts.end(), checker->GetPositionForDiagnostic());

        if (!abstractInheritanceTarget.insert(found->first).second) {
            continue;
        }

        checker->MergeComputedAbstracts(merged, found->second.first);

        for (auto *base : found->second.second) {
            abstractInheritanceTarget.insert(base);
        }
    }

    cachedComputedAbstracts.insert({interfaceType, {merged, abstractInheritanceTarget}});
}

static ComputedAbstracts::mapped_type ComputeAbstractsForClass(Checker *checker,
                                                               ComputedAbstracts &cachedComputedAbstracts,
                                                               ObjectType *classType)
{
    std::vector<MethodType *> merged;
    CreateFunctionTypesFromAbstracts(checker, CollectAbstractSignaturesFromObject(checker, classType), &merged);

    std::unordered_set<ObjectType *> abstractInheritanceTarget;
    if (classType->SuperType() != nullptr) {
        auto base = cachedComputedAbstracts.find(classType->SuperType());
        ES2PANDA_ASSERT_POS(base != cachedComputedAbstracts.end(), checker->GetPositionForDiagnostic());
        checker->MergeComputedAbstracts(merged, base->second.first);

        abstractInheritanceTarget.insert(base->first);
        for (auto *it : base->second.second) {
            abstractInheritanceTarget.insert(it);
        }
    }

    for (auto *it : classType->Interfaces()) {
        ComputeAbstractsFromInterface(checker, cachedComputedAbstracts, it);
        auto found = cachedComputedAbstracts.find(it);
        ES2PANDA_ASSERT_POS(found != cachedComputedAbstracts.end(), checker->GetPositionForDiagnostic());

        if (!abstractInheritanceTarget.insert(found->first).second) {
            continue;
        }

        checker->MergeComputedAbstracts(merged, found->second.first);

        for (auto *interface : found->second.second) {
            abstractInheritanceTarget.insert(interface);
        }
    }

    return {std::move(merged), std::move(abstractInheritanceTarget)};
}

static bool DoObjectImplementInterface(const ObjectType *interfaceType, const ObjectType *target,
                                       const Checker *checker)
{
    auto &interfaces = interfaceType->Interfaces();
    return std::any_of(interfaces.begin(), interfaces.end(), [&target, checker](auto *it) {
        return it->IsSameBasedGeneric(checker->Relation(), target) || DoObjectImplementInterface(it, target, checker);
    });
}

static bool CheckIfInterfaceCanBeFoundOnDifferentPaths(const ObjectType *classType, const ObjectType *interfaceType,
                                                       const Checker *checker)
{
    return std::count_if(classType->Interfaces().begin(), classType->Interfaces().end(),
                         [&interfaceType, checker](auto *it) {
                             return DoObjectImplementInterface(it, interfaceType, checker);
                         }) == 1;
}

static void GetInterfacesOfClass(Checker *checker, ObjectType *type, ArenaVector<ObjectType *> &interfaces)
{
    for (auto &classInterface : type->Interfaces()) {
        if (std::find(interfaces.begin(), interfaces.end(), classInterface) == interfaces.end()) {
            interfaces.emplace_back(classInterface);
            GetInterfacesOfClass(checker, classInterface, interfaces);
        }
    }
}

static bool AreOverrideCompatible(Checker *checker, Signature const *const s1, Signature const *const s2)
{
    // Two functions, methods or constructors M and N have the same signature if
    // their names and type parameters (if any) are the same, and their formal parameter
    // types are also the same (after the formal parameter types of N are adapted to the type parameters of M).
    // Signatures s1 and s2 are override-equivalent only if s1 and s2 are the same.
    if (s1->Function()->Id()->Name() != s2->Function()->Id()->Name()) {
        return false;
    }
    return checker::SignatureCanOverride(checker->Relation(), s1, s2);
}

static void CheckIfOverrideIsValidInInterface(Checker *checker, ObjectType *classType, Signature const *sig,
                                              Signature const *sigFunc)
{
    bool throwError = false;
    if (AreOverrideCompatible(checker, sigFunc, sig) &&
        sigFunc->Function()->HasAnyModifier(ir::ModifierFlags::STATIC) ==
            sig->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        // optional property has no ABSTRACT flag, and abstract method may not has GETTER_OR_SETTER flag
        if (sig->HasSignatureFlag(SignatureFlags::ABSTRACT | SignatureFlags::GETTER_OR_SETTER) ||
            sigFunc->HasSignatureFlag(SignatureFlags::ABSTRACT | SignatureFlags::GETTER_OR_SETTER)) {
            return;
        }
        if (CheckIfInterfaceCanBeFoundOnDifferentPaths(classType, sigFunc->Owner(), checker) &&
            (checker->Relation()->IsRuntimeSubtypeOf(sig->Owner(), sigFunc->Owner()) ||
             checker->Relation()->IsRuntimeSubtypeOf(sigFunc->Owner(), sig->Owner()))) {
            return;
        }
        throwError = true;
    } else if (sigFunc->Function()->HasAnyModifier(ir::ModifierFlags::STATIC) ==
               sig->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        // LEGACY: inherited-interface admission compares erased applied source
        // contracts, not keys in one emitted record. Keep the applied views
        // explicit until interface dispatch validation replaces this approximation.
        if ((checker::SignatureParametersIdentical(checker->Relation(), sig, sigFunc) &&
             (sig->GetSignatureInfo()->restVar == nullptr) == (sigFunc->GetSignatureInfo()->restVar == nullptr)) ||
            checker::RuntimeSignatureIsIdenticalTo(checker::RuntimeSignature(sigFunc, sigFunc),
                                                   checker::RuntimeSignature(sig, sig))) {
            throwError = true;
        }
    }
    if (throwError) {
        if (sigFunc->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) &&
            sig->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
            checker->LogError(diagnostic::INTERFACE_PROPERTY_COLLISION,
                              {sig->Function()->Id()->Name(), sig->Owner()->Name(), sigFunc->Owner()->Name()},
                              classType->GetDeclNode()->Start());
        } else {
            checker->DiagnosticEngine().LogDiagnostic(diagnostic::INTERFACE_METHOD_COLLISION,
                                                      util::DiagnosticMessageParams {sig->Function()->Id()->Name(),
                                                                                     sig->Owner()->Name(),
                                                                                     sigFunc->Owner()->Name()},
                                                      classType->GetDeclNode()->Start());
        }
    }
}

static void CheckFunctionRedeclarationInInterface(Checker *checker, ObjectType *classType,
                                                  ArenaVector<Signature const *> &similarSignatures,
                                                  Signature const *sigFunc)
{
    for (auto *const sig : similarSignatures) {
        if (sig == sigFunc) {
            return;
        }
        ES2PANDA_ASSERT_POS(sigFunc != nullptr, checker->GetPositionForDiagnostic());
        if (sigFunc->Function()->Id()->Name() == sig->Function()->Id()->Name()) {
            bool isSigFuncProp = sigFunc->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
            bool isSigProp = sig->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER);
            if (isSigFuncProp != isSigProp) {
                auto prop = isSigFuncProp ? sigFunc : sig;
                auto method = isSigFuncProp ? sig : sigFunc;
                checker->LogError(diagnostic::METHOD_OVERLOAD_PROPERTY,
                                  {method->Function()->Id()->Name(), method->Owner()->Name(),
                                   prop->Function()->Id()->Name(), prop->Owner()->Name()},
                                  classType->GetDeclNode()->Start());
                continue;
            }
            if (classType->IsSameBasedGeneric(checker->Relation(), sig->Owner())) {
                return;
            }
            if (checker->Relation()->IsIdenticalTo(sig->Owner(), sigFunc->Owner())) {
                continue;
            }
            CheckIfOverrideIsValidInInterface(checker, classType, sig, sigFunc);
        }
    }

    similarSignatures.push_back(sigFunc);
}

static void CallRedeclarationCheckForCorrectSignature(ir::MethodDefinition *method, MethodType *funcType,
                                                      ArenaVector<Signature const *> &similarSignatures,
                                                      ObjectType *classType, Checker *checker)
{
    ir::ScriptFunction *func = method->Function();
    ES2PANDA_ASSERT(func != nullptr);
    if ((func->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || func->IsSetter() || func->IsGetter()) &&
        (classType->IsPartial() || !classType->IsInterface() || func->IsExternal())) {
        return;
    }
    // Inspect every application of checker declaration in the inherited view. Its
    // ScriptFunction signature alone would discard substituted owner arguments.
    for (auto *signature : funcType->CallSignatures()) {
        if (signature->Function() == func) {
            CheckFunctionRedeclarationInInterface(checker, classType, similarSignatures, signature);
        }
    }
}

static void CheckInterfaceFunctions(Checker *checker, ObjectType *classType)
{
    ArenaVector<ObjectType *> interfaces(checker->Allocator()->Adapter());
    ArenaVector<Signature const *> similarSignatures(checker->Allocator()->Adapter());
    interfaces.emplace_back(classType);
    GetInterfacesOfClass(checker, classType, interfaces);

    for (auto *const &interface : interfaces) {
        for (auto *const &prop : interface->Methods(checker)) {
            if (prop->Declaration()->Node()->IsOverloadDeclaration()) {
                continue;
            }

            ir::MethodDefinition *node = prop->Declaration()->Node()->AsMethodDefinition();
            AddAccessorFlagsForOptionalPropInterface(checker, classType, interface, node);
            if (prop->TsType()->IsTypeError()) {
                continue;
            }
            auto *funcType = prop->TsType()->AsMethodType();
            CallRedeclarationCheckForCorrectSignature(node, funcType, similarSignatures, classType, checker);
            for (auto *const &overload : node->Overloads()) {
                CallRedeclarationCheckForCorrectSignature(overload, funcType, similarSignatures, classType, checker);
            }
        }
    }
}

/// Traverse the interface inheritance tree and collects implemented methods
static void CollectImplementedMethodsFromInterfaces(Checker *checker, ObjectType *classType,
                                                    std::vector<Signature const *> *implementedSignatures,
                                                    std::vector<MethodType *> *optionalProps,
                                                    const std::vector<MethodType *> &abstractsToBeImplemented)
{
    std::vector<ObjectType *> collectedInterfaces;

    for (auto &classInterface : classType->Interfaces()) {
        collectedInterfaces.emplace_back(classInterface);
    }

    size_t index = 0;

    while (index < collectedInterfaces.size()) {
        for (const auto &prop : collectedInterfaces[index]->Methods(checker)) {
            checker->GetTypeOfVariable(prop);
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

static void ValidateAbstractSignature(Checker *checker, std::vector<MethodType *>::iterator &it,
                                      std::vector<MethodType *> &abstractsToBeImplemented,
                                      const std::vector<Signature const *> &implementedSignatures,
                                      bool &functionOverridden, Accessor &isGetSetExternal)
{
    auto remaining = (*it)->CallSignatures();
    for (auto abstractSignature = remaining.begin(); abstractSignature != remaining.end();) {
        bool foundSignature = false;
        isGetSetExternal.isGetter = (*abstractSignature)->HasSignatureFlag(SignatureFlags::GETTER);
        isGetSetExternal.isSetter = (*abstractSignature)->HasSignatureFlag(SignatureFlags::SETTER);
        isGetSetExternal.isExternal = (*abstractSignature)->Function()->IsExternal();
        for (auto *const implemented : implementedSignatures) {
            auto *completed = ResolveInferredReturnType(checker, implemented);
            // A default belongs to its declaring interface's hierarchy. A
            // matching signature outside that hierarchy is not an override.
            // This ancestry rule does not depend on whether either body is
            // abstract; body availability is a separate obligation.
            if (completed->Owner() != nullptr && completed->Owner()->IsInterface() &&
                !checker::IsDerivedFromDeclaration(completed->Owner(), (*abstractSignature)->Owner()->GetDeclNode())) {
                continue;
            }
            // Adapting method binders below replaces the implementation's
            // parameters with the required binders. That substitution erases
            // evidence of a narrower implementation bound: read<U extends
            // String>(U) would appear to implement read<T>(T), although an
            // interface caller can supply Int. Check the universal input
            // contract before replacing the signature binders, including
            // inherited methods.
            if (!checker::CheckOverrideTypeParameters(checker, Span<Type const *const>(completed->TypeParams()),
                                                      Span<Type const *const>((*abstractSignature)->TypeParams()))) {
                continue;
            }
            Signature const *substImplemented = checker->AdjustForTypeParameters(*abstractSignature, completed);

            if (substImplemented == nullptr) {
                continue;
            }

            if (!AreOverrideCompatible(checker, *abstractSignature, substImplemented) ||
                !checker->IsReturnTypeSubstitutable(substImplemented, *abstractSignature)) {
                continue;
            }

            if (remaining.size() > 1) {
                abstractSignature = remaining.erase(abstractSignature);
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
    if (!functionOverridden && remaining.size() != (*it)->CallSignatures().size()) {
        *it = (*it)->WithSignatures(std::move(remaining));
    }
}

static void ValidateNonOverriddenFunction(Checker *checker, ObjectType *classType,
                                          std::vector<MethodType *>::iterator &it,
                                          std::vector<MethodType *> &abstractsToBeImplemented, bool &functionOverridden,
                                          const Accessor &isGetSet)
{
    auto superClassType = classType->SuperType();
    while (!functionOverridden && superClassType != nullptr) {
        for (auto *field : superClassType->Fields(checker)) {
            if (field->Declaration()->Node()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::STATIC) || field->Name() != (*it)->Name() ||
                field->HasFlag(varbinder::VariableFlags::PRIVATE)) {
                continue;
            }

            if (checker->ReportInterfaceAccessorTypeMismatchIfNeeded(*it, (*it)->Name(),
                                                                     field->Declaration()->Node()->Start())) {
                it = abstractsToBeImplemented.erase(it);
                functionOverridden = true;
                break;
            }

            compiler::MaterializeInheritedFieldAccessors(checker, classType, superClassType, field, isGetSet.isGetter,
                                                         isGetSet.isSetter);
            it = abstractsToBeImplemented.erase(it);
            functionOverridden = true;
            break;
        }

        superClassType = superClassType->SuperType();
    }
}

static void ApplyModifiersAndRemoveImplementedAbstracts(Checker *checker, std::vector<MethodType *>::iterator &it,
                                                        std::vector<MethodType *> &abstractsToBeImplemented,
                                                        ObjectType *classType, bool &functionOverridden,
                                                        const Accessor &isGetSetExternal)
{
    for (auto *field : classType->Fields(checker)) {
        if (field->Declaration()->Node()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }

        if (field->Name() == (*it)->Name()) {
            if (checker->ReportInterfaceAccessorTypeMismatchIfNeeded(*it, (*it)->Name(),
                                                                     field->Declaration()->Node()->Start())) {
                // Spec 9.3.2: class field cannot implement interface property when getter/setter types differ.
                it = abstractsToBeImplemented.erase(it);
                functionOverridden = true;
                break;
            }

            field->Declaration()->Node()->AddModifiers(isGetSetExternal.isGetter && isGetSetExternal.isSetter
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
    if (prop->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
        return true;
    }

    // Check if property type includes undefined (indicating optional)
    auto typeAnno = prop->TypeAnnotation();
    if (typeAnno == nullptr || !typeAnno->IsUnionType()) {
        return false;
    }

    auto unionTypeAnno = typeAnno->AsUnionType();
    for (auto *typeNode : unionTypeAnno->Types()) {
        if (typeNode->IsUndefinedType()) {
            return true;
        }
    }
    return false;
}

static void ValidateOptionalPropOverriding(Checker *checker, const std::vector<MethodType *> &optionalProps,
                                           ObjectType *classType)
{
    if (optionalProps.empty()) {
        return;
    }

    for (auto *prop : optionalProps) {
        for (auto *field : classType->Fields(checker)) {
            auto classProp = field->Declaration()->Node()->AsClassProperty();
            if (classProp->HasAnyModifier(ir::ModifierFlags::STATIC)) {
                continue;
            }
            // Accessor-backed storage is validated through its method declarations.
            if (field->Name() == prop->Name() && !IsPropertyOptional(classProp) &&
                !compiler::HasInterfaceFieldAccessors(classType->GetDeclNode()->AsClassDefinition(), classProp)) {
                checker->LogError(diagnostic::IFACE_INVALID_OVERRIDE,
                                  {field->Name(), classType->Name(),
                                   util::Helpers::GetContainingObjectName(prop->Variable()->Declaration()->Node())},
                                  field->Declaration()->Node()->Start());
                return;
            }
        }
    }
}

static void ValidateAbstractMethodsToBeImplemented(Checker *checker,
                                                   std::vector<MethodType *> &abstractsToBeImplemented,
                                                   ObjectType *classType,
                                                   const std::vector<Signature const *> &implementedSignatures)
{
    for (auto it = abstractsToBeImplemented.begin(); it != abstractsToBeImplemented.end();) {
        bool functionOverridden = false;
        Accessor isGetSetExternal;

        ValidateAbstractSignature(checker, it, abstractsToBeImplemented, implementedSignatures, functionOverridden,
                                  isGetSetExternal);

        if (functionOverridden) {
            continue;
        }

        if (!isGetSetExternal.isGetter && !isGetSetExternal.isSetter) {
            it++;
            continue;
        }

        ApplyModifiersAndRemoveImplementedAbstracts(checker, it, abstractsToBeImplemented, classType,
                                                    functionOverridden, isGetSetExternal);

        if (functionOverridden) {
            continue;
        }

        ValidateNonOverriddenFunction(checker, classType, it, abstractsToBeImplemented, functionOverridden,
                                      isGetSetExternal);

        if (!functionOverridden) {
            it++;
        }
    }
}

static void MaybeReportErrorsForOverridingValidation(Checker *checker,
                                                     std::vector<MethodType *> &abstractsToBeImplemented,
                                                     ObjectType *classType, const lexer::SourcePosition &pos,
                                                     bool reportError)
{
    if (!abstractsToBeImplemented.empty() && reportError) {
        auto unimplementedSignature = abstractsToBeImplemented.front()->CallSignatures().front();
        auto containingObjectName = checker->GetContainingObjectNameFromSignature(unimplementedSignature);
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::DEFAULT)) {
            return;
        }
        auto *origin = classType->GetDeclNode()->OriginalNode();
        if (origin != nullptr && origin->IsObjectExpression()) {
            checker->LogError(diagnostic::OBJECT_LITERAL_MISSING_METHOD,
                              {unimplementedSignature->Function()->Id()->Name(), unimplementedSignature,
                               containingObjectName},
                              origin->Start());
            return;
        }
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::GETTER)) {
            checker->LogError(
                diagnostic::GETTER_MISSING_IMPL,
                {classType->Name(), unimplementedSignature->Function()->Id()->Name(), containingObjectName}, pos);
            return;
        }
        if (unimplementedSignature->HasSignatureFlag(SignatureFlags::SETTER)) {
            checker->LogError(
                diagnostic::SETTER_MISSING_IMPL,
                {classType->Name(), unimplementedSignature->Function()->Id()->Name(), containingObjectName}, pos);
            return;
        }
        checker->LogError(diagnostic::MISSING_OVERRIDE_OF_ABSTRACT_METH,
                          {classType->Name(), unimplementedSignature->Function()->Id()->Name(), unimplementedSignature,
                           containingObjectName},
                          pos);
    }
}

static void AddAccessorFlagsForOptionalPropInterface(Checker *checker, ObjectType *classType, ObjectType *interfaceType,
                                                     ir::MethodDefinition *ifaceMethod)
{
    // Since optional properties in interface have default implementation,
    // Getter/Setter flags need manually add to class field to ensure correct overriding.
    if (ifaceMethod->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || ifaceMethod->Function()->Body() == nullptr || classType == interfaceType) {
        return;
    }

    for (auto *field : classType->Fields(checker)) {
        if (field->Declaration()->Node()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }

        if (field->Name() == ifaceMethod->Id()->Name()) {
            auto flags = ifaceMethod->IsGetter() ? ir::ModifierFlags::GETTER : ir::ModifierFlags::SETTER;
            field->Declaration()->Node()->AddModifiers(flags);
            break;
        }
    }
}

std::vector<MethodType *> const &Checker::ValidateOverriding(ObjectType *classType, const lexer::SourcePosition &pos)
{
    if (auto found = Queries().cachedComputedAbstracts_.find(classType);
        found != Queries().cachedComputedAbstracts_.end()) {
        return found->second.first;
    }

    bool throwError = true;
    if (classType->HasObjectFlag(ObjectFlags::ABSTRACT)) {
        throwError = false;
    }

    if (classType->SuperType() != nullptr) {
        ValidateOverriding(classType->SuperType(), classType->SuperType()->GetDeclNode()->Start());
    }

    // Publish only the completed result; a worklist under validation is not a
    // cached answer for another query or a lowering after recheck.
    auto computed = ComputeAbstractsForClass(this, Queries().cachedComputedAbstracts_, classType);
    auto &abstractsToBeImplemented = computed.first;
    std::vector<Signature const *> implementedSignatures;
    // Collect optional properties in interface to ensure correct overriding.
    std::vector<MethodType *> optionalProps;
    // Since interfaces can define function bodies we have to collect the implemented ones first
    CollectImplementedMethodsFromInterfaces(this, classType, &implementedSignatures, &optionalProps,
                                            abstractsToBeImplemented);
    CheckInterfaceFunctions(this, classType);

    auto *superIter = classType;
    do {
        for (auto &it : abstractsToBeImplemented) {
            for (const auto &prop : superIter->Methods(this)) {
                GetTypeOfVariable(prop);
                AddImplementedSignature(&implementedSignatures, prop, it);
            }
        }
        superIter = superIter->SuperType();
    } while (superIter != nullptr);
    ValidateAbstractMethodsToBeImplemented(this, abstractsToBeImplemented, classType, implementedSignatures);
    ValidateOptionalPropOverriding(this, optionalProps, classType);
    MaybeReportErrorsForOverridingValidation(this, abstractsToBeImplemented, classType, pos, throwError);
    return Queries().cachedComputedAbstracts_.emplace(classType, std::move(computed)).first->second.first;
}

static void AddOptionalProps(std::vector<MethodType *> *optionalProps, varbinder::LocalVariable *function)
{
    if (!function->TsType()->IsMethodType()) {
        return;
    }
    auto functionType = function->TsType()->AsMethodType();
    for (auto signature : functionType->CallSignatures()) {
        if (signature->Function()->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || signature->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }

        // If getter or setter has implementation in interface, it must be transformed from optional properties.
        if (signature->Function()->IsGetter() || signature->Function()->IsSetter()) {
            optionalProps->emplace_back(functionType);
            break;
        }
    }
}

static void AddImplementedSignature(std::vector<Signature const *> *implementedSignatures,
                                    varbinder::LocalVariable *function, MethodType *it)
{
    if (!function->TsType()->IsMethodType()) {
        return;
    }

    for (auto signature : function->TsType()->AsMethodType()->CallSignatures()) {
        if (signature->Function()->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || signature->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }

        if (signature->Function()->Id()->Name() == it->Name()) {
            implementedSignatures->emplace_back(signature);
        }
    }
}

static void CheckLocalClass(Checker *checker, ir::ClassDefinition *classDef)
{
    if (!classDef->IsLocal()) {
        return;
    }
    if (!classDef->Parent()->Parent()->IsBlockStatement()) {
        checker->LogError(diagnostic::LOCAL_CLASS_INVALID_CTX, {}, classDef->Start());
    }
    // NOTE(dkofanov): Related to spec 17.9.3 expecting CTE (native methods in local classes).
    // Actually, if I'm not mistaken, the only reason to forbid checker is problematic binding of native method to the
    // mangled local class method, which is not really a reason for such restrictions. The spec should be revisited in
    // the future.
    if (classDef->HasNativeMethod()) {
        checker->LogError(diagnostic::LOCAL_CLASS_NATIVE_METHOD, {classDef->Ident()->Name()}, classDef->Start());
    }
}

static bool SameOverloadParameters(Checker *checker, Signature const *first, Signature const *second)
{
    auto hasBinders = [](auto *signature) {
        auto const &parameters = signature->TypeParams();
        return std::all_of(parameters.begin(), parameters.end(), [](auto *type) {
            return type->IsTypeParameter() && type->AsTypeParameter()->GetConstraintType() != nullptr;
        });
    };
    if (first->MinimumParameterCount() != second->MinimumParameterCount() || !hasBinders(first) || !hasBinders(second) ||
        !CheckOverrideTypeParameters(checker, Span<Type const *const>(first->TypeParams()),
                                     Span<Type const *const>(second->TypeParams())) ||
        !CheckOverrideTypeParameters(checker, Span<Type const *const>(second->TypeParams()),
                                     Span<Type const *const>(first->TypeParams()))) {
        return false;
    }
    return SignatureParametersIdentical(checker->Relation(), first, checker->AdjustForTypeParameters(first, second));
}

static bool OverloadsCoincideAfterSubstitution(Checker *checker, Signature const *first, Signature const *second)
{
    if (!first->HasFunction() || !second->HasFunction() || first->Function() == second->Function() ||
        first->Owner() == nullptr || second->Owner() == nullptr ||
        first->Owner()->GetDeclNode() != second->Owner()->GetDeclNode() ||
        first->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) ||
        second->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }
    auto *declaredFirst = first->Function()->Signature();
    auto *declaredSecond = second->Function()->Signature();
    return (first != declaredFirst || second != declaredSecond) &&
           SameOverloadParameters(checker, first, second) &&
           !SameOverloadParameters(checker, declaredFirst, declaredSecond);
}

static bool CheckInheritedOverloadApplications(Checker *checker, ObjectType *type, const lexer::SourcePosition &pos)
{
    std::unordered_set<ObjectType *> visited {type};
    auto visit = [&](auto &self, ObjectType *base) -> bool {
        if (base == nullptr || !visited.insert(base).second) {
            return true;
        }
        auto application = BuildApplicationSubstitution(base);
        if (!application.empty()) {
            for (auto const &[name, property] : base->GetBaseType()->InstanceMethods(checker)) {
                auto *member = property->TsType();
                if (member == nullptr || !member->IsMethodType()) {
                    continue;
                }
                auto const &group = member->AsMethodType()->CallSignatures();
                if (group.size() < 2U) {
                    continue;
                }
                std::vector<Signature const *> applied;
                for (auto *signature : group) {
                    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
                        continue;
                    }
                    auto *candidate = signature->Substitute(checker->Relation(), &application);
                    for (auto *other : applied) {
                        if (OverloadsCoincideAfterSubstitution(checker, candidate, other)) {
                            checker->LogError(diagnostic::AMBIGUOUS_METHOD_IMPLEMENTATION, {name, type}, pos);
                            return false;
                        }
                    }
                    applied.push_back(candidate);
                }
            }
        }
        checker->GetInterfaces(base);
        for (auto *interface : base->Interfaces()) {
            if (!self(self, interface)) {
                return false;
            }
        }
        return base->IsInterface() || self(self, checker->GetSuperType(base));
    };
    for (auto *interface : type->Interfaces()) {
        if (!visit(visit, interface)) {
            return false;
        }
    }
    return visit(visit, type->SuperType());
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
void Checker::CheckClassDefinition(ir::ClassDefinition *classDef)
{
    classDef->SetClassDefinitionChecked();

    if (classDef->TsType() == nullptr) {
        ES2PANDA_ASSERT(IsAnyError());
        classDef->SetTsType(GlobalTypeError());
    }

    auto ident = classDef->Ident();
    if (ident != nullptr && !classDef->IsGlobal() && ident->Name().Is(compiler::Signatures::GLOBAL_CLASS)) {
        classDef->SetTsType(GlobalTypeError());
        LogError(diagnostic::CONFLICTS_WITH_GLOBAL_IDENTIFIER, {ident->Name()}, ident->Start());
    }

    if (classDef->TsType()->IsTypeError()) {
        return;
    }

    auto *classType = classDef->TsType()->AsObjectType();
    if (classType->SuperType() != nullptr) {
        Analyzer().CheckNode(classType->SuperType()->GetDeclNode());
    }

    if (classType->GetDeclNode() != classDef) {
        ES2PANDA_ASSERT(IsAnyError());
        classDef->SetTsType(GlobalTypeError());
        return;
    }

    if (!classDef->IsModule()) {
        CheckLocalClass(this, classDef);
    }

    checker::ScopeContext scopeCtx(this, classDef->Scope());
    FlowScope flow(Analyzer());

    checker::ResolveMembers(this, classType);

    // LEGACY lambda adapter contract: synthetic invocation methods still use
    // erased Any signatures, so ordinary source overriding validation is skipped
    // here. Their bodies are checked, but this does not validate that every
    // inherited runtime invocation protocol has an implementation. A source-
    // typed adapter/bridge representation must replace this bypass (#16485).
    if ((static_cast<ir::AstNode *>(classDef)->Modifiers() & ir::ModifierFlags::FUNCTIONAL) == 0) {
        auto const &position = ident != nullptr ? ident->Start() : classDef->Start();
        if (!CheckInheritedOverloadApplications(this, classType, position)) {
            return;
        }
        ValidateOverriding(classType, classDef->Start());
    }

    compiler::MaterializeInterfaceFieldAccessors(this, classType);
    CheckClassElement(classDef);

    if (classType->SuperType() == nullptr) {
        return;
    }

    CheckGetterSetterProperties(this, classType);

    if (classDef->IsGlobal()) {
        return;
    }

    CheckConstructors(this, classDef, classType);
    CheckValidInheritance(this, classType, classDef);
    CheckConstFields(this, classType);
    CheckInvokeMethodsLegitimacy(classType);
    CheckTypeParameterVariance(classDef);
}

void Checker::CheckClassElement(ir::ClassDefinition *classDef)
{
    for (auto *it : classDef->Body()) {
        if (!it->IsClassProperty()) {
            if (it->IsModule() && it->AsModule()->IsNamespace()) {
                ES2PANDA_ASSERT(IsAnyError());
                continue;
            }
        }
        Analyzer().CheckNode(it);
    }
}

void Checker::CheckClassAnnotations(ir::ClassDefinition *classDef)
{
    CheckAnnotations(classDef);
    if (classDef->TypeParams() != nullptr) {
        for (auto *param : classDef->TypeParams()->Params()) {
            CheckAnnotations(param);
        }
    }
}

void Checker::CheckInterfaceAnnotations(ir::TSInterfaceDeclaration *interfaceDecl)
{
    CheckAnnotations(interfaceDecl);
    if (interfaceDecl->TypeParams() != nullptr) {
        for (auto *param : interfaceDecl->TypeParams()->Params()) {
            CheckAnnotations(param);
        }
    }
}

static void CheckConstructors(Checker *checker, ir::ClassDefinition *classDef, ObjectType *classType)
{
    if (!classDef->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        for (auto *it : classType->ConstructSignatures(checker)) {
            if (it->Function()->Body() == nullptr) {
                continue;
            }
            CheckCyclicConstructorCall(checker, it);
            CheckImplicitSuper(checker, classType, it);
            CheckThisOrSuperCallInConstructor(checker, classType, it);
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

static void CheckImplicitSuper(Checker *checker, ObjectType *classType, Signature const *ctorSig)
{
    if (classType == checker->GlobalObjectType()) {
        return;
    }

    if (ctorSig->Function()->HasAnyModifier(ir::ModifierFlags::NATIVE) && ctorSig->Function()->IsConstructor()) {
        return;
    }

    auto &stmts = ctorSig->Function()->Body()->AsBlockStatement()->Statements();
    auto firstCallIt =
        std::find_if(stmts.begin(), stmts.end(), [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
    if (firstCallIt != stmts.end()) {
        auto nextCallIt = std::find_if(std::next(firstCallIt), stmts.end(),
                                       [](const ir::Statement *stmt) { return IsConstructorCall(stmt); });
        if (nextCallIt != stmts.end()) {
            checker->LogError(diagnostic::DUPLICATE_SUPER_OR_THIS_CALL, {}, (*nextCallIt)->Start());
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
    const auto superTypeCtorSigs = classType->SuperType()->ConstructSignatures(checker);
    const auto superTypeCtorSig = std::find_if(superTypeCtorSigs.begin(), superTypeCtorSigs.end(),
                                               [](Signature const *sig) { return sig->MinArgCount() == 0; });
    // Super type has no parameterless ctor
    if (superTypeCtorSig == superTypeCtorSigs.end()) {
        checker->LogError(diagnostic::CTOR_MISSING_SUPER_CALL, {}, ctorSig->Function()->Start());
    }
    ctorSig->Function()->AddFlag(ir::ScriptFunctionFlags::IMPLICIT_SUPER_CALL_NEEDED);
}

static void CheckThisOrSuperCallInConstructor(Checker *checker, ObjectType *classType, Signature const *ctorSig)
{
    if (classType == checker->GlobalObjectType()) {
        return;
    }

    if (ctorSig->Function()->HasAnyModifier(ir::ModifierFlags::NATIVE) && ctorSig->Function()->IsConstructor()) {
        return;
    }

    for (auto it : ctorSig->Function()->Body()->AsBlockStatement()->Statements()) {
        if (it->IsExpressionStatement() && it->AsExpressionStatement()->GetExpression()->IsCallExpression() &&
            (it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Callee()->IsThisExpression() ||
             it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Callee()->IsSuperExpression())) {
            ArenaVector<const ir::Expression *> expressions =
                ArenaVector<const ir::Expression *>(checker->Allocator()->Adapter());
            expressions.insert(expressions.end(),
                               it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Arguments().begin(),
                               it->AsExpressionStatement()->GetExpression()->AsCallExpression()->Arguments().end());
            CheckExpressionsInConstructor(checker, expressions);
        }
    }
}

static void CheckExpressionsInConstructor(Checker *checker, const ArenaVector<const ir::Expression *> &arguments)
{
    for (auto *arg : arguments) {
        auto expressions = CheckMemberOrCallOrObjectExpressionInConstructor(checker, arg);

        if (arg->IsNewClassInstanceExpression()) {
            expressions.insert(expressions.end(), arg->AsNewClassInstanceExpression()->GetArguments().begin(),
                               arg->AsNewClassInstanceExpression()->GetArguments().end());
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
            CheckExpressionsInConstructor(checker, expressions);
        }
    }
}

static ArenaVector<const ir::Expression *> CheckMemberOrCallOrObjectExpressionInConstructor(Checker *checker,
                                                                                            const ir::Expression *arg)
{
    ArenaVector<const ir::Expression *> expressions =
        ArenaVector<const ir::Expression *>(checker->Allocator()->Adapter());

    if (arg->IsThisExpression() || arg->IsSuperExpression()) {
        const auto what = (arg->IsSuperExpression() ? "super" : "this");
        checker->LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
    } else if (arg->IsArrowFunctionExpression()) {
        if (auto *const found = FindThisOrSuperInExplicitConstructorArg(arg); found != nullptr) {
            const auto what = (found->IsSuperExpression() ? "super" : "this");
            checker->LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, found->Start());
        }
    } else if (arg->IsMemberExpression()) {
        if ((arg->AsMemberExpression()->Object()->IsSuperExpression() ||
             arg->AsMemberExpression()->Object()->IsThisExpression())) {
            const auto what = (arg->AsMemberExpression()->Object()->IsSuperExpression() ? "super" : "this");
            checker->LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
        }

        expressions.push_back(arg->AsMemberExpression()->Property());
        expressions.push_back(arg->AsMemberExpression()->Object());
    } else if (arg->IsCallExpression()) {
        expressions.insert(expressions.end(), arg->AsCallExpression()->Arguments().begin(),
                           arg->AsCallExpression()->Arguments().end());

        if (arg->AsCallExpression()->Callee()->IsMemberExpression() &&
            (arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsSuperExpression() ||
             arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsThisExpression()) &&
            !arg->AsCallExpression()->Callee()->AsMemberExpression()->Property()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            const auto what =
                (arg->AsCallExpression()->Callee()->AsMemberExpression()->Object()->IsSuperExpression() ? "super"
                                                                                                        : "this");
            checker->LogError(diagnostic::THIS_OR_SUPER_IN_CTOR, {what}, arg->Start());
        }
    } else if (arg->IsObjectExpression()) {
        for (auto *prop : arg->AsObjectExpression()->Properties()) {
            expressions.push_back(prop->AsProperty()->Value());
        }
    }

    return expressions;
}

static void CheckConstFields(Checker *checker, const ObjectType *classType)
{
    for (const auto &prop : classType->Fields(checker)) {
        if (!(prop->Declaration()->IsConstDecl() || prop->Declaration()->IsReadonlyDecl()) ||
            !prop->HasFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED)) {
            continue;
        }
        CheckConstFieldInitialized(checker, classType, prop);
    }
}

static void CheckConstFieldInitialized(Checker *checker, const ObjectType *classType,
                                       varbinder::LocalVariable *classVar)
{
    const bool classVarStatic = classVar->Declaration()->Node()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::STATIC);
    for (const auto &prop : classType->Methods(checker)) {
        if (!prop->TsType()->IsMethodType()) {
            continue;
        }

        const auto &callSigs = prop->TsType()->AsMethodType()->CallSignatures();
        for (const auto *signature : callSigs) {
            if ((signature->Function()->IsConstructor() && !classVarStatic) ||
                (signature->Function()->IsStaticBlock() && classVarStatic)) {
                CheckConstFieldInitialized(checker, signature, classVar);
            }
        }
    }
}

static void FindAssignment(Checker *checker, const ir::AstNode *node, const varbinder::LocalVariable *classVar,
                           bool &initialized)
{
    if (node->IsAssignmentExpression() && node->AsAssignmentExpression()->Target() == classVar) {
        if (initialized) {
            // SUPPRESS_CSA_NEXTLINE(core.CallAndMessage)
            // NOLINTNEXTLINE(clang-analyzer-core.CallAndMessage)
            checker->LogError(diagnostic::MAYBE_DOUBLE_INIT, {classVar->Declaration()->Name()}, node->Start());
        }

        initialized = true;
        return;
    }

    FindAssignments(checker, node, classVar, initialized);
}

static void FindAssignments(Checker *checker, const ir::AstNode *node, const varbinder::LocalVariable *classVar,
                            bool &initialized)
{
    node->Iterate([checker, classVar, &initialized](ir::AstNode *childNode) {
        FindAssignment(checker, childNode, classVar, initialized);
    });
}

static void CheckConstFieldInitialized(Checker *checker, Signature const *signature, varbinder::LocalVariable *classVar)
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
    FindAssignments(checker, signature->Function()->Body(), classVar, initialized);
    if (!initialized) {
        checker->LogError(diagnostic::MAYBE_MISSING_INIT, {classVar->Declaration()->Name()},
                          signature->Function()->End());
    }

    classVar->RemoveFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED);
}

namespace {

static bool ReportIfInvalidIntegralDimensionLiteral(Checker *const checker, ir::Expression *const expr,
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
        checker->LogError(diagnostic::INVALID_INDEX_TYPE, {checker::TypePrinter::ToString(expressionType)},
                          expr->Start());
        return false;
    }
    ES2PANDA_UNREACHABLE();
}

}  // namespace

bool Checker::ValidateArrayIndex(ir::Expression *const expr, bool relaxed)
{
    auto *expressionType = expr->TsType();
    ES2PANDA_ASSERT(expressionType != nullptr);
    if (expressionType->IsTypeError()) {
        return false;
    }

    if (!expressionType->IsObjectType() ||
        (!expressionType->AsObjectType()->HasObjectFlag(relaxed ? ObjectFlags::BUILTIN_ARRAY_NUMERIC
                                                                : ObjectFlags::BUILTIN_ARRAY_INDEX) &&
         // CC-OFFNXT(G.FMT.02-CPP) project code style
         !expressionType->AsObjectType()->HasObjectFlag(ObjectFlags::NUMERIC_ENUM_OBJECT))) {
        LogError(diagnostic::INVALID_INDEX_TYPE, {checker::TypePrinter::ToString(expressionType)}, expr->Start());
        return false;
    }

    if (!relaxed || !expr->IsNumberLiteral()) {
        return true;
    }

    ES2PANDA_ASSERT(expr->IsNumberLiteral());
    return ReportIfInvalidIntegralDimensionLiteral(this, expr, expressionType);
}

bool Checker::ValidateResizableArrayDimension(ir::Expression *const expr, size_t const dimensionIndex)
{
    Type *expressionType = Analyzer().CheckNode(expr);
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
    if (!expr->IsNumberLiteral()) {
        return true;
    }
    ES2PANDA_ASSERT(expr->IsNumberLiteral());
    return ReportIfInvalidIntegralDimensionLiteral(this, expr, expressionType);
}

std::optional<std::size_t> Checker::GetTupleElementAccessValue(const ir::Expression *expr)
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

    return std::nullopt;
}

bool Checker::ValidateTupleIndex(const TupleType *const tuple, ir::MemberExpression *const expr, const bool reportError)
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

static bool IsNotInStruct(ir::AstNode const *node)
{
    for (ir::AstNode const *current = node; current != nullptr; current = current->Parent()) {
        if (current->IsClassDefinition() && current->AsClassDefinition()->IsFromStruct()) {
            return false;
        }
    }
    return true;
}

static bool IsExpressionInClassProperty(ir::Expression const *expr)
{
    for (ir::AstNode const *node = expr; node != nullptr && !node->IsClassDefinition(); node = node->Parent()) {
        if (node->IsClassProperty() && IsNotInStruct(node)) {
            return true;
        }
    }
    return false;
}

}  // namespace

static Type *TryResolveTypeFromAncestors(ir::Expression *node, std::string_view msg, Checker *checker)
{
    if (ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::OBJECT_EXPRESSION)) {
        ES2PANDA_ASSERT(ancestor->AsObjectExpression()->PreferredType() != nullptr &&
                        ancestor->AsObjectExpression()->PreferredType()->IsObjectType());
        return ancestor->AsObjectExpression()->PreferredType()->AsObjectType();
    }

    if (auto *containingClass = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::CLASS_DEFINITION);
        containingClass != nullptr && !containingClass->AsClassDefinition()->IsGlobal()) {
        ES2PANDA_ASSERT(containingClass->AsClassDefinition()->TsType() != nullptr &&
                        containingClass->AsClassDefinition()->TsType()->IsObjectType());
        return containingClass->AsClassDefinition()->TsType()->AsObjectType();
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

static bool CheckConstructorCallPosition(ir::Expression *node, std::string_view msg, Checker *checker)
{
    if (node->Parent()->IsCallExpression() && node->Parent()->AsCallExpression()->Callee() == node) {
        auto const *function = util::Helpers::GetContainingFunction(node);
        if (function == nullptr || !function->IsConstructor() || function->Body() == nullptr ||
            !function->Body()->IsBlockStatement()) {
            checker->LogError(diagnostic::CTOR_CLASS_NOT_FIRST, {msg}, node->Start());
            return false;
        }

        if (!IsRootLevelConstructorCall(node->Parent()->AsCallExpression(), function->Body()->AsBlockStatement())) {
            checker->LogError(diagnostic::CTOR_CALL_NOT_ROOT_LEVEL, {msg}, node->Start());
            return false;
        }
    }

    return true;
}

static bool CheckReferenceBeforeCtorCall(const ir::Expression *node, std::string_view msg, Checker *checker)
{
    auto const *function = util::Helpers::GetContainingFunction(node);
    if (function == nullptr || !function->IsConstructor() || function->Body() == nullptr ||
        !function->Body()->IsBlockStatement()) {
        return true;
    }

    auto *blockStmt = function->Body()->AsBlockStatement();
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

static bool CheckThisBeforeCtorCall(ir::Expression *node, Checker *checker)
{
    if (!node->IsThisExpression()) {
        return true;
    }

    if (CheckReferenceBeforeCtorCall(node, "this", checker)) {
        return true;
    }

    return false;
}

Type *Checker::CheckThisOrSuperAccess(ir::Expression *node, ObjectType *classType, std::string_view msg)
{
    if (!CheckConstructorCallPosition(node, msg, this)) {
        return GlobalTypeError();
    }

    if (util::Helpers::IsStaticMemberUse(node)) {
        if (ir::AstNode *ancestor = util::Helpers::FindAncestorGivenByType(node, ir::AstNodeType::OBJECT_EXPRESSION);
            ancestor != nullptr) {
            ES2PANDA_ASSERT(ancestor->AsObjectExpression()->PreferredType() != nullptr &&
                            ancestor->AsObjectExpression()->PreferredType()->IsObjectType());
            return ancestor->AsObjectExpression()->PreferredType()->AsObjectType();
        }

        LogError(diagnostic::CTOR_REF_IN_STATIC_CTX, {msg}, node->Start());
        return GlobalTypeError();
    }

    // This warning describes source field initializers. Ordinary checking of
    // lowered closure captures must still validate constructor access, but a
    // generated capture is not another source use to warn about.
    if (IsCheckingSource() && node->IsThisExpression() && IsExpressionInClassProperty(node)) {
        LogDiagnostic(diagnostic::THIS_OR_SUPER_IN_FIELD_INITIALIZER, {"this"}, node->Start());
    }

    if (IsCheckingSource() && node->IsSuperExpression() && IsExpressionInClassProperty(node)) {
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

bool Checker::CheckSuperMemberBeforeCtorCall(const ir::MemberExpression *expr)
{
    if (!expr->Object()->IsSuperExpression()) {
        return true;
    }

    auto *propType = expr->PropVar() != nullptr
                         ? GetTypeOfVariable(const_cast<varbinder::LocalVariable *>(expr->PropVar()))
                         : expr->TsType();
    if (propType == nullptr || !propType->IsMethodType()) {
        return true;
    }

    return CheckReferenceBeforeCtorCall(expr, "super", this);
}

static void CheckCyclicConstructorCall(Checker *checker, Signature const *signature)
{
    ES2PANDA_ASSERT_POS(signature->Function(), checker->GetPositionForDiagnostic());

    if (signature->Function()->IsExternal()) {
        return;
    }

    // This is a condition set up to handle error scenarios.
    if (signature->Function()->Body() == nullptr) {
        return;
    }

    auto *funcBody = signature->Function()->Body()->AsBlockStatement();

    TypeStackElement tse(checker, signature, {{diagnostic::RECURSIVE_CTOR}}, signature->Function()->Start());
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
            checker->LogError(diagnostic::NO_SUCH_CTOR_SIG, {}, constructorCall->Start());
            return;
        }
        ES2PANDA_ASSERT_POS(constructorCall->Signature(), checker->GetPositionForDiagnostic());
        CheckCyclicConstructorCall(checker, constructorCall->Signature());
    }
}

ObjectType *Checker::CheckExceptionOrErrorType(checker::Type *type, const lexer::SourcePosition pos)
{
    ES2PANDA_ASSERT(type != nullptr);

    if (!Relation()->IsSubtypeOf(type, GlobalBuiltinErrorType())) {
        LogError(diagnostic::CATCH_OR_THROW_OF_INVALID_TYPE,
                 {compiler::Signatures::BUILTIN_EXCEPTION_CLASS, compiler::Signatures::BUILTIN_ERROR_CLASS}, pos);
        return GlobalBuiltinErrorType();
    }

    return type->IsObjectType() ? type->AsObjectType() : GlobalBuiltinErrorType();
}

varbinder::LocalVariable *Checker::ResolveOverloadReference(const ir::Identifier *ident, ObjectType *objType,
                                                            PropertySearchFlags searchFlags)
{
    // An explicit overload list names declarations, not a synthetic collection
    // of same-named signatures. Keep the actual binding for provenance and
    // accessibility; no first signature can stand in for its declaration.
    searchFlags |= PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *var = objType->GetProperty(this, ident->Name(), searchFlags);
    if (var == nullptr) {
        return nullptr;
    }
    if (var->HasFlag(varbinder::VariableFlags::PRIVATE)) {
        ES2PANDA_ASSERT(var->Declaration() != nullptr);
        ES2PANDA_ASSERT(var->Declaration()->Node()->Parent()->IsClassDefinition());

        auto *declaringType = var->Declaration()->Node()->Parent()->AsClassDefinition()->TsType()->AsObjectType();
        if (declaringType != objType) {
            return nullptr;
        }
    }
    ValidatePropertyAccess(var, objType, ident);
    return var;
}

namespace {

static const ir::AstNode *FindEnclosingGetterOrSetterMethod(const ir::AstNode *node)
{
    while (node != nullptr && (!node->IsMethodDefinition() || node->AsMethodDefinition()->Function() == nullptr ||
                               (!node->AsMethodDefinition()->Function()->IsGetter() &&
                                !node->AsMethodDefinition()->Function()->IsSetter()))) {
        node = node->Parent();
    }
    return node;
}

static varbinder::Variable *ResolveMemberAccessPropertyVariable(checker::Checker *checker, const ir::Identifier *ident,
                                                                const ir::AstNode *accessorParent)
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
    auto *classType = classDef->AsClassDefinition()->TsType()->AsObjectType();
    constexpr auto SEARCH_FLAGS = PropertySearchFlags::SEARCH_INSTANCE_FIELD | PropertySearchFlags::SEARCH_IN_BASE |
                                  PropertySearchFlags::SEARCH_IN_INTERFACES;
    return static_cast<varbinder::Variable *>(classType->GetProperty(checker, ident->Name(), SEARCH_FLAGS));
}

}  // namespace

void Checker::WarnForEndlessLoopInGetterSetter(const ir::MemberExpression *const memberExpr)
{
    if (!memberExpr->Object()->IsThisExpression() || memberExpr->Property() == nullptr ||
        !memberExpr->Property()->IsIdentifier()) {
        return;
    }
    auto *ident = memberExpr->Property()->AsIdentifier();
    auto *parent = FindEnclosingGetterOrSetterMethod(memberExpr->Parent());
    auto *resolved = ResolveMemberAccessPropertyVariable(this, ident, parent);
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

static std::unordered_set<util::StringView> CollectInstancePropsTransitive(checker::Checker *checker, ObjectType *classType)
{
    std::unordered_set<util::StringView> transitivePropNames;
    for (auto const t : CollectSupertypes(classType)) {
        for (auto const p : t->InstanceMethods(checker)) {
            transitivePropNames.insert(p.first);
        }
        for (auto const p : t->InstanceFields(checker)) {
            transitivePropNames.insert(p.first);
        }
    }
    return transitivePropNames;
}

static void CheckSuperclassAccessibleDefaultCtor(Checker *checker, ObjectType *classType, ObjectType *superType,
                                                 ir::ClassDefinition *classDef)
{
    // A compile-time error occurs if a class has a default constructor, but its superclass has no accessible
    // constructor without parameters (see Accessible).
    bool hasParamlessCtor =
        std::any_of(classType->ConstructSignatures(checker).begin(), classType->ConstructSignatures(checker).end(),
                    [](Signature const *sig) { return sig->MinArgCount() == 0; });

    bool superHasParamlessCtor =
        std::any_of(superType->ConstructSignatures(checker).begin(), superType->ConstructSignatures(checker).end(),
                    [](Signature const *sig) { return sig->MinArgCount() == 0; });
    if (!hasParamlessCtor || !superHasParamlessCtor) {
        return;
    }
    bool hasAccessibleParamlessCtor =
        std::any_of(superType->ConstructSignatures(checker).begin(), superType->ConstructSignatures(checker).end(),
                    [](Signature const *sig) {
                        return sig->MinArgCount() == 0 && !sig->HasSignatureFlag(SignatureFlags::PRIVATE);
                    });
    if (!hasAccessibleParamlessCtor) {
        checker->LogError(diagnostic::EXTENDING_CLASS_WITH_PRIVATE_CTOR, {superType->Name()},
                          classDef->Super()->Start());
    }
}

static void CheckValidInheritance(Checker *checker, ObjectType *classType, ir::ClassDefinition *classDef)
{
    if (classType->SuperType() == nullptr) {
        return;
    }
    auto *superType = classType->SuperType();
    // LEGACY superclass admission does not reject distinct inherited overloads whose
    // parameter domains coincide after substitution, even if a child method overrides both.
    CheckSuperclassAccessibleDefaultCtor(checker, classType, superType, classDef);

    const auto &allProps = classType->GetAllProperties(checker);
    auto const interfaceList = checker->GetInterfaces(classType);
    checker->CheckInheritedExplicitOverloadRedeclarationRequirement(classType);
    auto const instancePropNamesTransitive = CollectInstancePropsTransitive(checker, classType);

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
        auto *foundInSuper = classType->SuperType()->GetProperty(checker, it->Name(), searchFlagsSuper);

        ObjectType *interfaceFound = nullptr;
        if (foundInSuper != nullptr) {
            CheckProperties(checker, classType, classDef, it, foundInSuper, interfaceFound);
        }

        varbinder::LocalVariable *foundInInterface = nullptr;
        for (auto *interface : interfaceList) {
            const auto searchFlagsInterfaces = PropertySearchFlags::SEARCH_INSTANCE_METHOD |
                                               PropertySearchFlags::SEARCH_IN_INTERFACES |
                                               PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
            auto *propertyFound = interface->GetProperty(checker, it->Name(), searchFlagsInterfaces);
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

        CheckProperties(checker, classType, classDef, it, foundInInterface, interfaceFound);
    }
}

static void CheckProperties(Checker *checker, ObjectType *classType, ir::ClassDefinition *classDef,
                            varbinder::LocalVariable *it, varbinder::LocalVariable *found, ObjectType *interfaceFound)
{
    if (found->TsType() == nullptr) {
        checker->GetTypeOfVariable(found);
    }

    if (checker->IsVariableStatic(it) != checker->IsVariableStatic(found)) {
        return;
    }

    if (!checker->IsSameDeclarationType(it, found)) {
        if (CheckCompatibleDifferentDeclaration(checker, it, found)) {
            return;
        }
    } else if (CheckOverloadDecl(it, found) || CheckFunctionDecl(it, found)) {
        return;
    }

    const char *targetType = ResolveInheritedMemberTargetType(it);

    if (interfaceFound != nullptr) {
        checker->LogError(diagnostic::INHERITED_INTERFACE_TYPE_MISMATCH,
                          {classType->Name(), interfaceFound->Name(), targetType, it->Name()},
                          interfaceFound->GetDeclNode()->Start());
        return;
    }
    auto pos = classDef->Super() == nullptr ? classDef->Ident()->Start() : classDef->Super()->Start();
    checker->LogError(it->HasFlag(varbinder::VariableFlags::READONLY) &&
                              !found->HasFlag(varbinder::VariableFlags::READONLY)
                          ? diagnostic::INHERITED_CLASS_MODIFIERS_MISMATCH
                          : diagnostic::INHERITED_CLASS_TYPE_MISMATCH,
                      {classType->Name(), classType->SuperType()->Name(), targetType, it->Name()}, pos);
}

void Checker::CheckReadonlyClassPropertyInImplementedInterface(ObjectType *classType, varbinder::LocalVariable *field)
{
    const auto searchFlag = PropertySearchFlags::SEARCH_ALL | PropertySearchFlags::SEARCH_IN_BASE |
                            PropertySearchFlags::SEARCH_IN_INTERFACES |
                            PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    const auto &interfaceList = GetInterfaces(classType);
    if (field == nullptr || field->Declaration() == nullptr || field->Declaration()->Node() == nullptr ||
        !field->Declaration()->Node()->IsClassProperty() ||
        !field->Declaration()->Node()->AsClassProperty()->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        return;
    }

    for (auto *interface : interfaceList) {
        ES2PANDA_ASSERT(interface != nullptr);
        auto *propertyFound = interface->GetProperty(this, field->Name(), searchFlag);
        if (propertyFound == nullptr) {
            continue;
        }

        ES2PANDA_ASSERT(propertyFound->TsType() != nullptr);
        if (!propertyFound->TsType()->IsMethodType()) {
            continue;
        }

        if (HasOrdinaryAccessor(propertyFound->TsType()->AsMethodType(), AccessorKind::SETTER)) {
            LogError(diagnostic::INTERFACE_PROPERTY_REQUIRES_SETTER, {interface->Name(), field->Name()},
                     field->Declaration()->Node()->Start());
        }
    }
}

static void CheckGetterSetterProperties(Checker *checker, ObjectType *classType)
{
    auto const checkGetterSetter = [checker](varbinder::LocalVariable *var, util::StringView name) {
        auto const *type = var->TsType()->AsMethodType();
        bool hasGetter = false;
        bool hasSetter = false;

        for (auto const *sig : type->CallSignatures()) {
            if (!sig->Function()->IsGetter() && !sig->Function()->IsSetter()) {
                checker->LogError(diagnostic::METHOD_ACCESSOR_COLLISION, {name}, sig->Function()->Start());
                return;
            }
            if (sig->IsExtensionAccessor()) {
                continue;
            }
            auto &seen = sig->HasSignatureFlag(SignatureFlags::GETTER) ? hasGetter : hasSetter;
            if (seen) {
                checker->LogError(diagnostic::DUPLICATE_ACCESSOR, {}, sig->Function()->Start());
                return;
            }
            seen = true;
        }
    };

    for (const auto &[name, var] : classType->InstanceMethods(checker)) {
        if (checker->IsVariableGetterSetter(var)) {
            checkGetterSetter(var, name);
        }
    }

    for (const auto &[name, var] : classType->StaticMethods(checker)) {
        if (checker->IsVariableGetterSetter(var)) {
            checkGetterSetter(var, name);
        }
    }
}

// Lookup follows declaration bounds only for the receiver being searched.
// Arguments of a nominal receiver and its source expression retain their binders.
Type *Checker::GetMemberLookupType(Type *receiver)
{
    std::vector<Type *> active;
    auto lookup = [&](auto &&self, Type *type) -> Type * {
        if (type == nullptr || std::find(active.begin(), active.end(), type) != active.end()) {
            QueryCacheScope::MarkIncomplete();
            return GlobalTypeError();
        }
        if (type->IsStringLiteralType()) {
            auto *base = GlobalBuiltinStringType();
            return type->HasTypeFlag(TypeFlag::READONLY) ? GetReadonlyType(base) : base;
        }
        if (!type->IsTypeParameter() && !type->IsWildcardType() && !type->IsTypeAliasType() &&
            !type->IsReadonlyType() && !type->IsUnionType() && !type->IsIntersectionType() &&
            !type->IsDifferenceType() && !type->IsAwaitedType()) {
            return type;
        }
        active.push_back(type);
        Type *result;
        if (type->IsTypeParameter()) {
            result = self(self, type->AsTypeParameter()->GetConstraintType());
        } else if (type->IsWildcardType()) {
            result = self(self, type->AsWildcardType()->GetUnderlying());
        } else if (type->IsTypeAliasType()) {
            result = self(self, type->AsTypeAliasType()->GetTargetType());
        } else if (type->IsReadonlyType()) {
            result = GetReadonlyType(self(self, type->AsReadonlyType()->GetUnderlying()));
        } else if (type->IsDifferenceType()) {
            auto *difference = type->AsDifferenceType();
            result = GetNormalizedType(CreateDifferenceType(this, self(self, difference->Minuend()), difference->Subtrahend()));
        } else {
            std::vector<Type *> parts;
            if (type->IsAwaitedType()) {
                VisitAwaitedConstituents(Types(), type, [&](Type const *part) {
                    parts.push_back(self(self, const_cast<Type *>(part)));
                });
            } else {
                auto const &members = type->IsUnionType() ? type->AsUnionType()->ConstituentTypes()
                                                          : type->AsIntersectionType()->ConstituentTypes();
                for (auto *part : members) {
                    parts.push_back(self(self, part));
                }
            }
            result = GetNormalizedType(type->IsIntersectionType() ? CreateIntersectionType(this, std::move(parts))
                                                                  : CreateUnionType(this, std::move(parts)));
        }
        active.pop_back();
        return result;
    };
    return lookup(lookup, receiver);
}

void Checker::CheckInvokeMethodsLegitimacy(ObjectType *const classType)
{
    auto searchFlag = PropertySearchFlags::SEARCH_IN_INTERFACES | PropertySearchFlags::SEARCH_IN_BASE |
                      PropertySearchFlags::SEARCH_STATIC_METHOD |
                      PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;

    auto *const invokeMethod = classType->GetProperty(this, compiler::Signatures::STATIC_INVOKE_METHOD, searchFlag);
    if (invokeMethod == nullptr) {
        return;
    }

    auto *const instantiateMethod = classType->GetProperty(this, compiler::Signatures::STATIC_INSTANTIATE_METHOD, searchFlag);
    if (instantiateMethod != nullptr) {
        LogError(diagnostic::STATIC_METH_IN_CLASS_AND_INTERFACE,
                 {compiler::Signatures::STATIC_INVOKE_METHOD, compiler::Signatures::STATIC_INSTANTIATE_METHOD,
                  classType->Name()},
                 classType->GetDeclNode()->Start());
    }
}

}  // namespace ark::es2panda::checker
