/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/signatureMatch.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/ets/extensionAccessorLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/genericInstantiatedNode.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsAsExpression.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsNonNullExpression.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "ir/typed.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <sstream>
#include <string>
#include <vector>

namespace ark::es2panda::compiler {

struct LambdaInfo final {
    ir::ClassDeclaration *calleeClass = nullptr;
    ir::TSInterfaceDeclaration *calleeInterface = nullptr;
    ir::ScriptFunction *enclosingFunction = nullptr;
    util::StringView name = "";
    ArenaSet<varbinder::Variable *> *capturedVars = nullptr;
    ir::Expression *callReceiver = nullptr;
    ir::MethodReference reference;
    checker::ObjectType *objType = nullptr;
    ir::TSTypeParameterInstantiation *funcRefTypeParams = nullptr;
    bool isFunctionAsync = false;
};

struct CalleeMethodInfo final {
    util::StringView calleeName;
    ir::AstNode *body = nullptr;
    checker::Type *forcedReturnType = nullptr;
    ir::ModifierFlags auxModifierFlags = ir::ModifierFlags::NONE;
    ir::ScriptFunctionFlags auxFunctionFlags = ir::ScriptFunctionFlags::NONE;
};

struct LambdaClassInvokeInfo final {
    checker::Signature const *lambdaSignature = nullptr;
    ir::MethodDefinition *callee = nullptr;
    ir::ClassDefinition *classDefinition = nullptr;
    checker::Substitution *substitution = nullptr;
};

static std::pair<ir::AstNode *, ir::ScriptFunction *> FindEnclosingClassAndFunction(ir::AstNode *ast)
{
    ir::ScriptFunction *function = nullptr;
    for (ir::AstNode *curr = ast->Parent(); curr != nullptr; curr = curr->Parent()) {
        if (curr->IsClassDeclaration() || curr->IsTSInterfaceDeclaration()) {
            return {curr, function};
        }
        if (curr->IsScriptFunction()) {
            function = curr->AsScriptFunction();
        }
    }
    ES2PANDA_UNREACHABLE();
}

static bool IsInsideObjectLiteralMethod(const ir::AstNode *ast)
{
    bool foundMethod = false;
    for (const ir::AstNode *curr = ast->Parent(); curr != nullptr; curr = curr->Parent()) {
        if (curr->IsProperty() && curr->AsProperty()->IsMethod()) {
            foundMethod = true;
        }
        if (foundMethod && curr->IsObjectExpression()) {
            return true;
        }
    }
    return false;
}

static ir::AstNode const *FindIfNeedThis(const ir::ArrowFunctionExpression *lambda, const checker::Checker *checker)
{
    const auto *lambdaClass = ContainingClass(lambda);
    return lambda->FindChild([&checker, &lambdaClass](const ir::AstNode *ast) {
        if ((ast->IsThisExpression() || ast->IsSuperExpression()) &&
            checker->Relation()->IsIdenticalTo(lambdaClass, ContainingClass(ast))) {
            return !IsInsideObjectLiteralMethod(ast);
        }
        return false;
    });
}

static util::StringView CreateCalleeName(public_lib::Context *context)
{
    auto name = util::UString(
        util::StringView(util::NameMangler::CreateMangledNameForLambdaInvoke(context->Names().NextLambda())),
        context->Allocator());
    return name.View();
}

static void ProcessTypeParameterProperties(checker::TypeParameter *oldTypeParam, checker::TypeParameter *newTypeParam,
                                           ir::TSTypeParameter *newTypeParamNode, checker::Substitution *substitution,
                                           public_lib::Context *ctx)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->allocator;
    if (auto *oldConstraint = oldTypeParam->GetConstraintType(); oldConstraint != nullptr) {
        auto *newConstraint = oldConstraint->Substitute(checker->Relation(), substitution);
        newTypeParam->SetConstraintType(newConstraint);
        auto *newConstraintNode = allocator->New<ir::OpaqueTypeNode>(newConstraint, allocator);
        ES2PANDA_ASSERT(newConstraintNode != nullptr);
        newTypeParamNode->SetConstraint(newConstraintNode);
        newConstraintNode->SetParent(newTypeParamNode);
    }

    if (auto *oldDefault = oldTypeParam->GetDefaultType(); oldDefault != nullptr) {
        auto *newDefault = oldDefault->Substitute(checker->Relation(), substitution);
        newTypeParam->SetDefaultType(newDefault);
        auto *newDefaultNode = allocator->New<ir::OpaqueTypeNode>(newDefault, allocator);
        ES2PANDA_ASSERT(newDefaultNode != nullptr);
        newTypeParamNode->SetDefaultType(newDefaultNode);
        newDefaultNode->SetParent(newTypeParamNode);
    }
}

// NOTE (smartin): The two methods 'CreateNewTypeParamVectors' and 'SetConstraintTypeAndDefaultTypeForTypeParams'
// contain very similar logic that can be found in 'CloneTypeParamsForClass'. Merge these later if possible
static void FillNewTypeParamVectors(ArenaAllocator *allocator, std::vector<checker::TypeParameter *> &newTypeParams,
                                    ArenaVector<ir::TSTypeParameter *> &newTypeParamNodes,
                                    checker::Signature const *const lambdaSig,
                                    checker::Substitution *const substitution)
{
    for (auto *ix : lambdaSig->TypeParams()) {
        auto *oldTypeParam = ix->AsTypeParameter();
        auto *newTypeParamId = allocator->New<ir::Identifier>(oldTypeParam->Name(), allocator);
        auto *newTypeParamNode = util::NodeAllocator::ForceSetParent<ir::TSTypeParameter>(allocator, newTypeParamId,
                                                                                          nullptr, nullptr, allocator);
        auto *newTypeParam = allocator->New<checker::TypeParameter>(oldTypeParam->Domain(), newTypeParamNode,
                                                                    oldTypeParam->AllowsUnsafeVariance());

        auto *newTypeParamDecl = allocator->New<varbinder::TypeParameterDecl>(newTypeParamId->Name());
        newTypeParamDecl->BindNode(newTypeParamNode);
        auto *newTypeParamVar =
            allocator->New<varbinder::LocalVariable>(newTypeParamDecl, varbinder::VariableFlags::TYPE_PARAMETER);

        newTypeParamVar->SetTsType(newTypeParam);
        newTypeParamId->SetVariable(newTypeParamVar);

        newTypeParams.push_back(newTypeParam);
        newTypeParamNodes.push_back(newTypeParamNode);
        substitution->emplace(oldTypeParam, newTypeParam);
    }
}

static void SetConstraintTypeAndDefaultTypeForTypeParams(public_lib::Context *ctx,
                                                         const std::vector<checker::TypeParameter *> &newTypeParams,
                                                         const ArenaVector<ir::TSTypeParameter *> &newTypeParamNodes,
                                                         checker::Signature const *const lambdaSig,
                                                         const checker::Substitution *const substitution)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();

    for (size_t ix = 0; ix < lambdaSig->TypeParams().size(); ix++) {
        auto *oldTypeParam = lambdaSig->TypeParams()[ix]->AsTypeParameter();

        if (auto *oldConstraint = oldTypeParam->GetConstraintType(); oldConstraint != nullptr) {
            auto *newConstraint = oldConstraint->Substitute(checker->Relation(), substitution);
            newTypeParams[ix]->SetConstraintType(newConstraint);
            newTypeParamNodes[ix]->SetConstraint(allocator->New<ir::OpaqueTypeNode>(newConstraint, allocator));
            newTypeParamNodes[ix]->Constraint()->SetParent(newTypeParamNodes[ix]);
        }
        if (auto *oldDefault = oldTypeParam->GetDefaultType(); oldDefault != nullptr) {
            auto *newDefault = oldDefault->Substitute(checker->Relation(), substitution);
            newTypeParams[ix]->SetDefaultType(newDefault);
            newTypeParamNodes[ix]->SetDefaultType(allocator->New<ir::OpaqueTypeNode>(newDefault, allocator));
            newTypeParamNodes[ix]->DefaultType()->SetParent(newTypeParamNodes[ix]);
        }
    }
}

static ir::TSTypeParameterDeclaration *CloneTypeParamsForSignature(public_lib::Context *ctx,
                                                                   LambdaClassInvokeInfo *lciInfo,
                                                                   bool isGenericFunctionInstantiated)
{
    ir::TSTypeParameterDeclaration *oldIrTypeParams = lciInfo->callee->Function()->TypeParams();
    checker::Signature const *lambdaSig = lciInfo->lambdaSignature;
    // NOTE (smartin): the first condition can be deleted, once the generic lambdas generate correct invoke function
    // into the global scope (currently we don't generate type params for them)
    if (oldIrTypeParams == nullptr || lambdaSig->TypeParams().empty() || isGenericFunctionInstantiated) {
        return nullptr;
    }

    auto *allocator = ctx->allocator;
    auto newTypeParams = std::vector<checker::TypeParameter *> {};
    auto newTypeParamNodes = ArenaVector<ir::TSTypeParameter *>(allocator->Adapter());

    FillNewTypeParamVectors(allocator, newTypeParams, newTypeParamNodes, lambdaSig, lciInfo->substitution);
    SetConstraintTypeAndDefaultTypeForTypeParams(ctx, newTypeParams, newTypeParamNodes, lambdaSig,
                                                 lciInfo->substitution);

    auto *newIrTypeParams = util::NodeAllocator::ForceSetParent<ir::TSTypeParameterDeclaration>(
        allocator, std::move(newTypeParamNodes), oldIrTypeParams->RequiredParams());

    return newIrTypeParams;
}

static std::pair<ir::TSTypeParameterDeclaration *, checker::Substitution> CloneTypeParamsForClass(
    public_lib::Context *ctx, ir::TSTypeParameterDeclaration *oldIrTypeParams, ir::ScriptFunction *enclosingFunction,
    varbinder::Scope *enclosingScope)
{
    if (oldIrTypeParams == nullptr) {
        return {nullptr, {}};
    }

    auto *allocator = ctx->allocator;

    auto *newScope = allocator->New<varbinder::LocalScope>(allocator, enclosingScope);
    auto newTypeParams = std::vector<checker::TypeParameter *> {};
    auto newTypeParamNodes = ArenaVector<ir::TSTypeParameter *>(allocator->Adapter());
    auto substitution = checker::Substitution {};

    for (size_t ix = 0; ix < oldIrTypeParams->Params().size(); ix++) {
        auto *oldTypeParamNode = oldIrTypeParams->Params()[ix];
        auto *oldTypeParam = enclosingFunction->Signature()->TypeParams()[ix]->AsTypeParameter();
        auto *newTypeParamId = allocator->New<ir::Identifier>(oldTypeParamNode->Name()->Name(), allocator);
        auto *newTypeParamNode = util::NodeAllocator::ForceSetParent<ir::TSTypeParameter>(allocator, newTypeParamId,
                                                                                          nullptr, nullptr, allocator);
        auto *newTypeParam = allocator->New<checker::TypeParameter>(oldTypeParam->Domain(), newTypeParamNode,
                                                                    oldTypeParam->AllowsUnsafeVariance());
        auto *newTypeParamDecl = allocator->New<varbinder::TypeParameterDecl>(newTypeParamId->Name());
        auto *newTypeParamVar =
            allocator->New<varbinder::LocalVariable>(newTypeParamDecl, varbinder::VariableFlags::TYPE_PARAMETER);
        ES2PANDA_ASSERT(newTypeParam != nullptr && newScope != nullptr && newTypeParamDecl != nullptr &&
                        newTypeParamVar != nullptr);

        newTypeParamDecl->BindNode(newTypeParamNode);
        newTypeParamVar->SetTsType(newTypeParam);
        newScope->InsertBinding(newTypeParamId->Name(), newTypeParamVar);
        newTypeParamId->SetVariable(newTypeParamVar);

        newTypeParams.push_back(newTypeParam);
        newTypeParamNodes.push_back(newTypeParamNode);
        substitution.emplace(oldTypeParam, newTypeParam);
    }

    for (size_t ix = 0; ix < oldIrTypeParams->Params().size(); ix++) {
        auto *oldTypeParam = enclosingFunction->Signature()->TypeParams()[ix]->AsTypeParameter();
        ProcessTypeParameterProperties(oldTypeParam, newTypeParams[ix], newTypeParamNodes[ix], &substitution, ctx);
    }

    auto *newIrTypeParams = util::NodeAllocator::ForceSetParent<ir::TSTypeParameterDeclaration>(
        allocator, std::move(newTypeParamNodes), oldIrTypeParams->RequiredParams());
    ES2PANDA_ASSERT(newIrTypeParams != nullptr);
    newIrTypeParams->SetScope(newScope);

    return {newIrTypeParams, std::move(substitution)};
}

static std::pair<ir::TSTypeParameterDeclaration *, checker::Substitution> CloneTypeParamsForClassFromClass(
    public_lib::Context *ctx, ir::ClassDefinition *classDef, varbinder::Scope *enclosingScope)
{
    auto *oldIrTypeParams = classDef->TypeParams();
    if (oldIrTypeParams == nullptr) {
        return {nullptr, {}};
    }

    auto *allocator = ctx->allocator;

    auto *newScope = allocator->New<varbinder::LocalScope>(allocator, enclosingScope);
    auto newTypeParams = ArenaVector<checker::TypeParameter *>(allocator->Adapter());
    auto newTypeParamNodes = ArenaVector<ir::TSTypeParameter *>(allocator->Adapter());
    auto substitution = checker::Substitution {};

    for (size_t ix = 0; ix < oldIrTypeParams->Params().size(); ix++) {
        auto *oldTypeParamNode = oldIrTypeParams->Params()[ix];

        auto *classType = classDef->TsType()->AsObjectType();
        auto *oldTypeParam = classType->TypeArguments()[ix]->AsTypeParameter();

        auto *newTypeParamId = allocator->New<ir::Identifier>(oldTypeParamNode->Name()->Name(), allocator);

        auto *newTypeParamNode = util::NodeAllocator::ForceSetParent<ir::TSTypeParameter>(allocator, newTypeParamId,
                                                                                          nullptr, nullptr, allocator);

        auto *newTypeParam = allocator->New<checker::TypeParameter>(oldTypeParam->Domain(), newTypeParamNode,
                                                                    oldTypeParam->AllowsUnsafeVariance());
        auto *newTypeParamDecl = allocator->New<varbinder::TypeParameterDecl>(newTypeParamId->Name());
        auto *newTypeParamVar =
            allocator->New<varbinder::LocalVariable>(newTypeParamDecl, varbinder::VariableFlags::TYPE_PARAMETER);

        ES2PANDA_ASSERT(newTypeParam != nullptr && newScope != nullptr && newTypeParamDecl != nullptr &&
                        newTypeParamVar != nullptr);

        newTypeParamDecl->BindNode(newTypeParamNode);
        newTypeParamVar->SetTsType(newTypeParam);
        newScope->InsertBinding(newTypeParamId->Name(), newTypeParamVar);
        newTypeParamId->SetVariable(newTypeParamVar);

        newTypeParams.push_back(newTypeParam);
        newTypeParamNodes.push_back(newTypeParamNode);
        substitution.emplace(oldTypeParam, newTypeParam);
    }

    for (size_t ix = 0; ix < oldIrTypeParams->Params().size(); ix++) {
        auto *classType = classDef->TsType()->AsObjectType();
        auto *oldTypeParam = classType->TypeArguments()[ix]->AsTypeParameter();

        ProcessTypeParameterProperties(oldTypeParam, newTypeParams[ix], newTypeParamNodes[ix], &substitution, ctx);
    }

    auto *newIrTypeParams = util::NodeAllocator::ForceSetParent<ir::TSTypeParameterDeclaration>(
        allocator, std::move(newTypeParamNodes), oldIrTypeParams->RequiredParams());
    ES2PANDA_ASSERT(newIrTypeParams != nullptr);
    newIrTypeParams->SetScope(newScope);

    return {newIrTypeParams, std::move(substitution)};
}

using ParamsAndVarMap =
    std::pair<ArenaVector<ir::Expression *>, ArenaMap<varbinder::Variable *, varbinder::Variable *>>;

inline static varbinder::Variable *InitNewParameterVariable(varbinder::Binder *varBinder,
                                                            ir::ParameterExpression *param, checker::Type *newParamType,
                                                            varbinder::ParamScope *paramScope)
{
    ES2PANDA_ASSERT(param != nullptr);
    auto *var = varBinder->AddParamDecl(param);
    var->SetTsType(newParamType);
    var->SetScope(paramScope);
    param->SetVariable(var);
    param->SetTsType(newParamType);
    return var;
}

static ParamsAndVarMap CreateLambdaCalleeParameters(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                    ArenaSet<varbinder::Variable *> const &captured,
                                                    varbinder::ParamScope *paramScope,
                                                    checker::Substitution *substitution)
{
    auto allocator = ctx->allocator;
    auto checker = ctx->GetChecker();
    auto varBinder = ctx->GetChecker()->Binder();
    auto resParams = ArenaVector<ir::Expression *>(allocator->Adapter());
    auto varMap = ArenaMap<varbinder::Variable *, varbinder::Variable *>(allocator->Adapter());

    auto paramLexScope = varbinder::LexicalScope<varbinder::ParamScope>::Enter(varBinder, paramScope);

    for (auto capturedVar : captured) {
        auto *newType = capturedVar->TsType()->Substitute(checker->Relation(), substitution);
        auto newId = util::NodeAllocator::ForceSetParent<ir::Identifier>(
            allocator, capturedVar->Name(), allocator->New<ir::OpaqueTypeNode>(newType, allocator), allocator);
        auto param = util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(allocator, newId, false, allocator);
        auto *var = InitNewParameterVariable(varBinder, param, newType, paramScope);
        resParams.push_back(param);
        varMap[capturedVar] = var;
    }

    for (auto *oldParam : lambda->Function()->Params()) {
        auto *oldParamType = oldParam->AsParameterExpression()->Ident()->TsType();
        auto *newParamType = oldParamType->Substitute(checker->Relation(), substitution);
        auto *newParam = oldParam->AsParameterExpression()->Clone(allocator, nullptr);
        ES2PANDA_ASSERT(newParam != nullptr);

        if (newParam->IsOptional()) {
            newParam->SetOptional(false);
            newParamType = checker::CreateUnionType(checker, {newParamType, checker->GlobalUndefinedType()});
        }

        newParam->SetTypeAnnotation(allocator->New<ir::OpaqueTypeNode>(newParamType, allocator));
        auto *var = InitNewParameterVariable(varBinder, newParam, newParamType, paramScope);
        newParam->Ident()->SetTsType(newParamType);
        if (newParam->IsRestParameter()) {
            newParam->TypeAnnotation()->SetParent(newParam->Spread());
            newParam->Spread()->SetTsType(newParamType);
        } else {
            newParam->TypeAnnotation()->SetParent(newParam->Ident());
        }
        resParams.push_back(newParam);
        varMap[oldParam->AsParameterExpression()->Variable()] = var;

        if (newParam->TypeAnnotation()->IsFunctionType()) {
            // Parameter can be a function with other parameters inside
            // Restart varbinder to set correct scopes for inner parameters
            ScopesInitPhase::RunExternalNode(newParam->TypeAnnotation(), varBinder);
        }
    }

    return {resParams, varMap};
}

static void ProcessCalleeMethodBody(ir::AstNode *body, checker::Checker *checker, varbinder::Scope *paramScope,
                                    checker::Substitution *substitution,
                                    ArenaMap<varbinder::Variable *, varbinder::Variable *> const &varMap)
{
    if (body == nullptr) {
        return;
    }
    body->Scope()->SetParent(paramScope);
    body->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsIdentifier()) {
            auto *id = node->AsIdentifier();
            if (auto ref = varMap.find(id->Variable()); ref != varMap.end()) {
                id->SetVariable(ref->second);
                checker->Analyzer().CheckNode(id);
            }
        }
        if (substitution == nullptr) {
            return;
        }
        if (node->IsTyped() && node->AsTyped()->TsType() != nullptr) {
            node->AsTyped()->SetTsType(node->AsTyped()->TsType()->Substitute(checker->Relation(), substitution));
        }
        if (node->IsMemberExpression()) {
            node->AsMemberExpression()->SubstituteAccessTypes(checker->Relation(), *substitution);
        }
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            call->SetSignature(call->Signature()->Substitute(checker->Relation(), substitution));
            if (auto *arrow = call->ArrowView(); arrow != nullptr) {
                call->SetArrowView(
                    const_cast<checker::ArrowType *>(arrow)->Substitute(checker->Relation(), substitution));
            }
        }
        if (node->IsNewClassInstanceExpression()) {
            node->AsNewClassInstanceExpression()->SetSignature(
                node->AsNewClassInstanceExpression()->Signature()->Substitute(checker->Relation(), substitution));
        }
        if (node->IsScriptFunction()) {
            node->AsScriptFunction()->SetSignature(
                node->AsScriptFunction()->Signature()->Substitute(checker->Relation(), substitution));
        }
        if (node->IsVariableDeclarator()) {
            auto *id = node->AsVariableDeclarator()->Id();
            id->Variable()->SetTsType(id->Variable()->TsType()->Substitute(checker->Relation(), substitution));
        }
    });
}

static ir::MethodDefinition *CheckCalleeMethod(public_lib::Context *ctx, LambdaInfo const *info,
                                                  ir::ScriptFunction *func, ir::MethodDefinition *method)
{
    auto *varBinder = ctx->GetChecker()->Binder();
    auto bctx = info->calleeClass != nullptr
                    ? varbinder::BoundContext {varBinder->GetRecordTable(), info->calleeClass->Definition(), true}
                    : varbinder::BoundContext {varBinder->GetRecordTable(), info->calleeInterface, true};
    varBinder->ResolveReferencesForScopeWithContext(func, func->Scope());
    checker::FlowScope flow(ctx->GetChecker()->Analyzer());
    ctx->GetChecker()->Analyzer().CheckNode(method);
    return method;
}

static ir::MethodDefinition *SetUpCalleeMethod(public_lib::Context *ctx, LambdaInfo const *info,
                                               CalleeMethodInfo const *cmInfo, ir::ScriptFunction *func,
                                               varbinder::Scope *scopeForMethod)
{
    auto *allocator = ctx->allocator;
    auto *varBinder = ctx->GetChecker()->Binder();

    auto *objType = info->calleeClass != nullptr ? info->calleeClass->Definition()->TsType()->AsObjectType()
                                                 : info->calleeInterface->TsType()->AsObjectType();
    auto *funcScope = func->Scope();
    auto *paramScope = funcScope->ParamScope();
    auto isStatic = ((info->callReceiver != nullptr || info->calleeInterface != nullptr) ? ir::ModifierFlags::NONE
                                                                                         : ir::ModifierFlags::STATIC);
    auto modifierFlags = ir::ModifierFlags::PUBLIC | isStatic | cmInfo->auxModifierFlags;

    auto *calleeNameId = allocator->New<ir::Identifier>(cmInfo->calleeName, allocator);
    func->SetIdent(calleeNameId);
    calleeNameId->SetParent(func);

    auto *calleeNameClone = calleeNameId->Clone(allocator, nullptr);
    auto *funcExpr = util::NodeAllocator::ForceSetParent<ir::FunctionExpression>(allocator, func);
    auto *method = util::NodeAllocator::ForceSetParent<ir::MethodDefinition>(
        allocator, ir::MethodDefinitionKind::METHOD, calleeNameClone, funcExpr, modifierFlags, allocator, false);
    if (info->calleeClass != nullptr) {
        info->calleeClass->Definition()->EmplaceBody(method);
        method->SetParent(info->calleeClass->Definition());
    } else {
        info->calleeInterface->Body()->Body().emplace_back(method);
        method->SetParent(info->calleeInterface->Body());
    }

    auto *var =
        std::get<1>(varBinder->NewVarDecl<varbinder::FunctionDecl>(func->Start(), allocator, cmInfo->calleeName, func));
    var->AddFlag(varbinder::VariableFlags::METHOD);
    var->SetScope(scopeForMethod);
    func->Id()->SetVariable(var);
    ES2PANDA_ASSERT(method->Id());
    method->Id()->SetVariable(var);
    if (info->callReceiver != nullptr) {
        auto paramScopeCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(varBinder, paramScope);
        varBinder->AddMandatoryParam(varbinder::Binder::MANDATORY_PARAM_THIS);
        checker::ObjectMemberQuery(ctx->GetChecker())
            .Insert(objType, checker::PropertyType::INSTANCE_METHOD, var->AsLocalVariable());
    } else {
        checker::ObjectMemberQuery(ctx->GetChecker())
            .Insert(objType, checker::PropertyType::STATIC_METHOD, var->AsLocalVariable());
    }

    return CheckCalleeMethod(ctx, info, func, method);
}

static std::pair<ir::TSTypeParameterDeclaration *, checker::Substitution> CloneTypeParameters(
    public_lib::Context *ctx, LambdaInfo const *info, varbinder::Scope *enclosingScope)
{
    auto *oldTypeParams = (info->enclosingFunction != nullptr) ? info->enclosingFunction->TypeParams() : nullptr;
    auto [newTypeParams, subst0] = CloneTypeParamsForClass(ctx, oldTypeParams, info->enclosingFunction, enclosingScope);

    if (newTypeParams == nullptr && info->callReceiver == nullptr &&
        info->calleeClass->Definition()->TypeParams() != nullptr) {
        std::tie(newTypeParams, subst0) =
            CloneTypeParamsForClassFromClass(ctx, info->calleeClass->Definition(), enclosingScope);
    }

    return {newTypeParams, std::move(subst0)};
}

using ISS = ir::ScriptFunction::ScriptFunctionData;
static ir::MethodDefinition *CreateCalleeMethod(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                LambdaInfo const *info, CalleeMethodInfo const *cmInfo)
{
    auto *allocator = ctx->allocator;
    auto *varBinder = ctx->GetChecker()->Binder();
    auto *checker = ctx->GetChecker();

    auto *classScope = info->calleeClass != nullptr ? info->calleeClass->Definition()->Scope()->AsClassScope()
                                                    : info->calleeInterface->Scope()->AsClassScope();

    auto enclosingScope =
        info->callReceiver != nullptr ? classScope->InstanceMethodScope() : classScope->StaticMethodScope();

    auto [newTypeParams, subst0] = CloneTypeParameters(ctx, info, enclosingScope);

    auto &substitution = subst0;  // NOTE(gogabr): needed to capture in a lambda later.
    auto *scopeForMethod = newTypeParams != nullptr ? newTypeParams->Scope() : enclosingScope;

    auto lexScope = varbinder::LexicalScope<varbinder::LocalScope>::Enter(varBinder, enclosingScope);
    auto paramScope = allocator->New<varbinder::FunctionParamScope>(allocator, scopeForMethod);

    // Lowerings after CallTargetPhase can introduce new lambdas.
    MaterializeArrowParameters(ctx, lambda->Function());
    auto [params, vMap] = CreateLambdaCalleeParameters(ctx, lambda, *info->capturedVars, paramScope, &substitution);
    auto varMap = std::move(vMap);

    auto *arrowSignature = lambda->TsType()->AsArrowType()->ArrowSignature();
    auto *alternative = arrowSignature->ReturnType()->Substitute(checker->Relation(), &substitution);
    auto *returnType = cmInfo->forcedReturnType != nullptr ? cmInfo->forcedReturnType : alternative;
    auto returnTypeAnnotation = allocator->New<ir::OpaqueTypeNode>(returnType, allocator);

    auto modifierFlags = cmInfo->auxModifierFlags | ir::ModifierFlags::PUBLIC |
                         (info->callReceiver != nullptr ? ir::ModifierFlags::NONE : ir::ModifierFlags::STATIC);

    auto func = util::NodeAllocator::ForceSetParent<ir::ScriptFunction>(
        allocator, allocator,
        ISS {cmInfo->body,
             ir::FunctionSignature(newTypeParams, std::move(params), returnTypeAnnotation,
                                   arrowSignature->IsExtensionFunction()),
             ir::ScriptFunctionFlags::METHOD | cmInfo->auxFunctionFlags, modifierFlags});
    auto *funcScope = cmInfo->body == nullptr ? allocator->New<varbinder::FunctionScope>(allocator, paramScope)
                                              : cmInfo->body->Scope()->AsFunctionScope();
    ES2PANDA_ASSERT(funcScope);
    auto *tsType =
        info->calleeClass != nullptr ? info->calleeClass->Definition()->TsType() : info->calleeInterface->TsType();
    funcScope->BindName(checker::RuntimeTypeQuery(tsType->AsObjectType()->Domain()).Get(tsType->AsObjectType()).name);
    func->SetScope(funcScope);
    ProcessCalleeMethodBody(cmInfo->body, checker, paramScope, &substitution, varMap);

    for (auto *param : func->Params()) {
        param->SetParent(func);
    }

    // Bind the scopes
    funcScope->BindNode(func);
    paramScope->BindNode(func);
    funcScope->AssignParamScope(paramScope);
    paramScope->BindFunctionScope(funcScope);

    /* NOTE(gogabr): Why does function scope need to replicate bindings from param scope?.
       Keeping it for now.
    */
    for (auto [ov, nv] : varMap) {
        ES2PANDA_ASSERT(ov->Name() == nv->Name());
        funcScope->EraseBinding(ov->Name());
        funcScope->InsertBinding(ov->Name(), nv);
    }

    return SetUpCalleeMethod(ctx, info, cmInfo, func, scopeForMethod);
}

static ir::MethodDefinition *CreateCalleeStackfull(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                   LambdaInfo const *info)
{
    ES2PANDA_ASSERT(!ctx->config->options->IsStacklessCoros());

    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    auto *body = lambda->Function()->Body()->AsBlockStatement();
    const bool isAsync = lambda->Function()->IsAsyncFunc();

    auto calleeName = info->name;
    if (isAsync) {
        calleeName = (util::UString {checker::Checker::GetAsyncImplName(info->name), allocator}).View();
    }

    checker::Type *forcedReturnType = nullptr;
    if (isAsync) {
        forcedReturnType = checker->GlobalAnyType();
    }

    CalleeMethodInfo cmInfo;
    cmInfo.calleeName = calleeName;
    cmInfo.body = body;
    cmInfo.forcedReturnType = forcedReturnType;
    if (isAsync) {
        cmInfo.auxFunctionFlags = ir::ScriptFunctionFlags::ASYNC_IMPL;
    }
    auto *method = CreateCalleeMethod(ctx, lambda, info, &cmInfo);

    if (isAsync) {
        CalleeMethodInfo cmInfoAsync;
        cmInfoAsync.calleeName = info->name;
        cmInfoAsync.body = nullptr;
        cmInfoAsync.forcedReturnType = nullptr;
        cmInfoAsync.auxModifierFlags = ir::ModifierFlags::NATIVE;
        cmInfoAsync.auxFunctionFlags = ir::ScriptFunctionFlags::ASYNC;
        auto *asyncMethod = CreateCalleeMethod(ctx, lambda, info, &cmInfoAsync);
        asyncMethod->Function()->SetAsyncPairMethod(method->Function());
        return asyncMethod;
    }

    return method;
}

static ir::MethodDefinition *CreateCalleeStackless(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                   LambdaInfo const *info)
{
    ES2PANDA_ASSERT(ctx->config->options->IsStacklessCoros());

    auto calleeName = info->name;
    CalleeMethodInfo cmInfo;
    cmInfo.calleeName = calleeName;
    cmInfo.body = lambda->Function()->Body()->AsBlockStatement();
    cmInfo.forcedReturnType = nullptr;
    if (lambda->Function()->IsAsyncFunc()) {
        cmInfo.auxFunctionFlags = ir::ScriptFunctionFlags::ASYNC;
    }

    auto *method = CreateCalleeMethod(ctx, lambda, info, &cmInfo);

    ES2PANDA_ASSERT(method);

    return method;
}

static ir::MethodDefinition *CreateCallee(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                          LambdaInfo const *info)
{
    if (ctx->config->options->IsStacklessCoros()) {
        return CreateCalleeStackless(ctx, lambda, info);
    }

    return CreateCalleeStackfull(ctx, lambda, info);
}

// The name "=t" used in extension methods has special meaning for the code generator;
// avoid it as parameter and field name in our generated code.
static util::StringView AvoidMandatoryThis(util::StringView name)
{
    return (name == varbinder::Binder::MANDATORY_PARAM_THIS) ? "$extensionThis" : name;
}

static void CreateLambdaClassFields(public_lib::Context *ctx, ir::ClassDefinition *classDefinition,
                                    LambdaInfo const *info, checker::Substitution *substitution)
{
    auto *allocator = ctx->allocator;
    auto *parser = ctx->parser;
    auto *checker = ctx->GetChecker();
    auto props = ArenaVector<ir::AstNode *>(allocator->Adapter());

    checker::Type *objectType = info->objType != nullptr
                                    ? info->objType
                                    : (info->calleeClass != nullptr ? info->calleeClass->Definition()->TsType()
                                                                    : info->calleeInterface->TsType());

    if (info->callReceiver != nullptr) {
        auto *outerThisDeclaration = parser->CreateFormattedClassFieldDefinition(
            "@@I1: @@T2", "$this", objectType->Substitute(checker->Relation(), substitution));
        outerThisDeclaration->SetRange(info->callReceiver->Range());
        props.push_back(outerThisDeclaration);
    }

    for (auto *captured : *info->capturedVars) {
        auto *varDeclaration = parser->CreateFormattedClassFieldDefinition(
            "@@I1: @@T2", AvoidMandatoryThis(captured->Name()),
            captured->TsType()->Substitute(checker->Relation(), substitution));
        varDeclaration->SetRange(captured->Declaration()->Node()->Range());
        props.push_back(varDeclaration);
    }

    classDefinition->AddProperties(std::move(props));
}

static void CreateLambdaClassConstructor(public_lib::Context *ctx, ir::ClassDefinition *classDefinition,
                                         LambdaInfo const *info, checker::Substitution *substitution)
{
    auto *allocator = ctx->allocator;
    auto *parser = ctx->parser;
    auto *checker = ctx->GetChecker();

    auto params = ArenaVector<ir::Expression *>(allocator->Adapter());
    auto makeParam = [checker, allocator, substitution, &params](util::StringView name, checker::Type *type) {
        auto *substitutedType = type->Substitute(checker->Relation(), substitution);
        auto *id = util::NodeAllocator::ForceSetParent<ir::Identifier>(
            allocator, name, allocator->New<ir::OpaqueTypeNode>(substitutedType, allocator), allocator);
        auto *param = util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(allocator, id, false, allocator);
        params.push_back(param);
    };

    checker::Type *objectType = info->objType != nullptr
                                    ? info->objType
                                    : (info->calleeClass != nullptr ? info->calleeClass->Definition()->TsType()
                                                                    : info->calleeInterface->TsType());

    if (info->callReceiver != nullptr) {
        makeParam("$this", objectType);
    }
    for (auto *var : *info->capturedVars) {
        makeParam(AvoidMandatoryThis(var->Name()), var->TsType());
    }

    auto bodyStmts = ArenaVector<ir::Statement *>(allocator->Adapter());
    auto makeStatement = [&parser, &bodyStmts](util::StringView name) {
        auto adjustedName = AvoidMandatoryThis(name);
        bodyStmts.push_back(parser->CreateFormattedStatement("this.@@I1 = @@I2", adjustedName, adjustedName));
    };
    if (info->callReceiver != nullptr) {
        makeStatement("$this");
    }
    for (auto *var : *info->capturedVars) {
        makeStatement(var->Name());
    }

    auto *body = util::NodeAllocator::ForceSetParent<ir::BlockStatement>(allocator, allocator, std::move(bodyStmts));

    auto *constructorId = allocator->New<ir::Identifier>("constructor", allocator);

    auto *func = util::NodeAllocator::ForceSetParent<ir::ScriptFunction>(
        allocator, allocator,
        ir::ScriptFunction::ScriptFunctionData {body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                ir::ScriptFunctionFlags::CONSTRUCTOR |
                                                    ir::ScriptFunctionFlags::IMPLICIT_SUPER_CALL_NEEDED});
    ES2PANDA_ASSERT(func);
    func->SetIdent(constructorId);
    auto *funcExpr = util::NodeAllocator::ForceSetParent<ir::FunctionExpression>(allocator, func);

    auto *ctor = util::NodeAllocator::ForceSetParent<ir::MethodDefinition>(
        allocator, ir::MethodDefinitionKind::CONSTRUCTOR, constructorId->Clone(allocator, nullptr), funcExpr,
        ir::ModifierFlags::NONE, allocator, false);

    classDefinition->EmplaceBody(ctor);
    ctor->SetParent(classDefinition);
}

static checker::ObjectType *InvocationInterface(checker::Checker *checker, size_t arity)
{
    auto *type = checker->GetGlobalTypesHolder()->GlobalFunctionBuiltinType(arity)->AsObjectType();
    ArenaVector<checker::Type *> arguments(type->TypeArguments().size(), checker->GlobalAnyType(),
                                           checker->Allocator()->Adapter());
    return type->SubstituteArguments(checker->Relation(), arguments);
}

// An open rest occupies one invocation argument. The body needs storage for
// its declared element type: an Object rest accessed through a string rest can
// store an arbitrary Object, and a ValueArray needs primitive slots.
static ir::Expression *UnpackRest(public_lib::Context *ctx, checker::Type *rest, ir::Expression *input)
{
    auto *checker = ctx->GetChecker();
    auto *element = checker->GetElementTypeOfArray(rest);
    auto *parser = ctx->parser;
    auto source = GenName(ctx).View();
    auto result = GenName(ctx).View();
    auto *length = parser->CreateFormattedExpression("@@I1.length", source);
    auto *storage = rest->IsArrayType()
                        ? CreateUninitializedFixedArray(ctx, length, rest)
                        : CreateUninitializedResizableArray(ctx, length, checker->CreateResizableArrayType(element));
    auto store = rest->IsArrayType() ? "@@I6[i] = @@I7[i] as @@T8;" : "@@I6.$_set(i, @@I7[i] as @@T8);";
    return parser->CreateFormattedExpression(
        std::string(
            "let @@I1 = @@E2 as FixedArray<Any>; let @@I3 = @@E4; for (let i: int = 0; i < @@I5.length; i = i + 1) {") +
            store + "} @@I9",
        source, input, result, storage, source, result, source, element, result);
}

static void AddCapturedVarsToCallArguments(public_lib::Context *ctx, LambdaInfo const *info,
                                           ArenaVector<ir::Expression *> &callArguments)
{
    auto *parser = ctx->parser;
    for (const auto *const captured : *info->capturedVars) {
        auto *arg = parser->CreateFormattedExpression("this.@@I1", AvoidMandatoryThis(captured->Name()));
        callArguments.push_back(arg);
    }
}

static ir::CallExpression *CreateCallForLambdaClassInvoke(public_lib::Context *ctx, LambdaInfo const *info,
                                                          LambdaClassInvokeInfo const *lciInfo,
                                                          ArenaVector<ir::Expression *> callArguments)
{
    auto *allocator = ctx->allocator;
    auto *parser = ctx->parser;
    ir::Expression *const calleeReceiver =
        info->callReceiver != nullptr
            ? parser->CreateFormattedExpression("this.@@I1", "$this")
            : lciInfo->callee->Parent()->AsClassDefinition()->Ident()->Clone(allocator, nullptr);

    auto *calleeMemberExpr = util::NodeAllocator::ForceSetParent<ir::MemberExpression>(
        allocator, calleeReceiver, lciInfo->callee->Key()->Clone(allocator, nullptr)->AsExpression(),
        ir::MemberExpressionKind::PROPERTY_ACCESS, false, false);

    auto *call = util::NodeAllocator::ForceSetParent<ir::CallExpression>(allocator, calleeMemberExpr,
                                                                         std::move(callArguments), nullptr, false);

    ArenaVector<ir::TypeNode *> arguments(allocator->Adapter());
    if (auto *params = lciInfo->classDefinition->TypeParams(); params != nullptr) {
        for (auto *param : params->Params()) {
            auto *type = param->Name()->AsIdentifier()->Variable()->TsType();
            arguments.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator));
        }
    } else {
        auto append = [&](checker::Type *type) {
            auto *applied = type->Substitute(ctx->GetChecker()->Relation(), lciInfo->substitution);
            arguments.push_back(ctx->AllocNode<ir::OpaqueTypeNode>(applied, allocator));
        };
        if (info->funcRefTypeParams != nullptr) {
            for (auto *argument : info->funcRefTypeParams->Params()) {
                append(argument->TsType());
            }
        } else if (lciInfo->callee->Function()->TypeParams() != nullptr) {
            for (auto *param : lciInfo->lambdaSignature->TypeParams()) {
                append(param);
            }
        }
    }
    if (!arguments.empty()) {
        auto *typeArgs =
            util::NodeAllocator::ForceSetParent<ir::TSTypeParameterInstantiation>(allocator, std::move(arguments));
        call->SetTypeParams(typeArgs);
        typeArgs->SetParent(call);
    }
    return call;
}

static void CreateLambdaClassInvokeMethod(public_lib::Context *ctx, LambdaInfo const *info,
                                          LambdaClassInvokeInfo *lciInfo)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    auto *parser = ctx->parser;
    auto *anyType = checker->GlobalAnyType();
    auto *typeParams = CloneTypeParamsForSignature(ctx, lciInfo, info->funcRefTypeParams != nullptr);
    auto *signature = lciInfo->lambdaSignature;
    auto arity = signature->InvocationArity();
    bool packed = arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY;
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    ArenaVector<ir::Statement *> body(allocator->Adapter());
    ArenaVector<ir::Expression *> arguments(allocator->Adapter());
    AddCapturedVarsToCallArguments(ctx, info, arguments);
    auto parameter = [&](checker::Type *type) {
        auto name = GenName(ctx).View();
        auto *id = ctx->AllocNode<ir::Identifier>(name, ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator), allocator);
        params.push_back(ctx->AllocNode<ir::ParameterExpression>(id, false, allocator));
        return name;
    };
    util::StringView array;
    if (packed) {
        array = parameter(checker->CreateArrayType(anyType));
        body.push_back(parser->CreateFormattedStatement("if (@@I1.length != " + std::to_string(arity) +
                                                            ") { throw new RangeError(\"Wrong argument count\"); }",
                                                        array));
    }
    auto input = [&](size_t index) -> ir::Expression * {
        return packed ? parser->CreateFormattedExpression("@@I1[" + std::to_string(index) + "]", array)
                      : ctx->AllocNode<ir::Identifier>(parameter(anyType), allocator);
    };
    ArenaVector<ir::Expression *> suffix(allocator->Adapter());
    for (size_t i = 0; i < signature->FixedParameterCount(); ++i) {
        auto *type = checker::GetCallParameterType(checker, signature, i, false);
        type = type->Substitute(checker->Relation(), lciInfo->substitution);
        auto *value = parser->CreateFormattedExpression("@@E1 as @@T2", input(i), type);
        (i < signature->ArgCount() ? arguments : suffix).push_back(value);
    }
    if (auto *rest = signature->RestContainer()) {
        auto *type = rest->Substitute(checker->Relation(), lciInfo->substitution);
        auto *value = signature->HasOpenRest() ? UnpackRest(ctx, type, input(signature->ArgCount()))
                                               : ctx->AllocNode<ir::ArrayExpression>(std::move(suffix), allocator);
        arguments.push_back(ctx->AllocNode<ir::SpreadElement>(ir::AstNodeType::SPREAD_ELEMENT, allocator, value));
    }
    auto *call = CreateCallForLambdaClassInvoke(ctx, info, lciInfo, std::move(arguments));
    ir::Expression *result = call;
    if (signature->ReturnType()->IsUndefinedType()) {
        body.push_back(util::NodeAllocator::ForceSetParent<ir::ExpressionStatement>(allocator, call));
        result = ctx->AllocNode<ir::UndefinedLiteral>();
    }
    body.push_back(util::NodeAllocator::ForceSetParent<ir::ReturnStatement>(allocator, result));

    // An extension receiver is one ordinary argument here. Only the source
    // method binds it as 'this'. The invocation method owns its own receiver.
    auto *block = ctx->AllocNode<ir::BlockStatement>(allocator, std::move(body));
    auto *returnType = ctx->AllocNode<ir::OpaqueTypeNode>(anyType, allocator);
    auto *func = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {
                       block, ir::FunctionSignature(typeParams, std::move(params), returnType, false),
                       ir::ScriptFunctionFlags::METHOD});
    auto *invokeId = ctx->AllocNode<ir::Identifier>("invoke", allocator);
    func->SetIdent(invokeId);
    auto *funcExpr = util::NodeAllocator::ForceSetParent<ir::FunctionExpression>(allocator, func);

    auto *invokeIdClone = invokeId->Clone(allocator, nullptr);
    auto *invokeMethod = util::NodeAllocator::ForceSetParent<ir::MethodDefinition>(
        allocator, ir::MethodDefinitionKind::METHOD, invokeIdClone, funcExpr, ir::ModifierFlags::NONE, allocator,
        false);
    ES2PANDA_ASSERT(!invokeMethod->HasAnyModifier(ir::ModifierFlags::STATIC));

    lciInfo->classDefinition->EmplaceBody(invokeMethod);
    invokeMethod->SetParent(lciInfo->classDefinition);
}

static void AddUnsafeCall(public_lib::Context *ctx, ir::ClassDefinition *definition,
                          checker::Signature const *signature)
{
    auto arity = signature->InvocationArity();
    auto minimum = signature->MinimumParameterCount();
    bool packed = arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY;
    if (!packed && minimum == arity) {
        return;  // Fixed arities use the default implementation on the interface.
    }
    auto addMethod = [definition](ir::AstNode *method) {
        definition->EmplaceBody(method);
        method->SetParent(definition);
    };
    if (packed) {
        addMethod(ctx->parser->CreateFormattedClassMethodDefinition("get arity(): int { return " +
                                                                    std::to_string(arity) + "; }"));
    }
    std::ostringstream method;
    method << "unsafeCall(...args: FixedArray<Any>): Any {" << "let values = @@I1.packArguments(args, " << minimum
           << ", " << signature->FixedParameterCount() << ", " << (signature->HasOpenRest() ? "true" : "false")
           << "); return this.invoke(";
    if (packed) {
        method << "values";
    } else {
        for (size_t i = 0; i < arity; ++i) {
            method << (i == 0 ? "" : ", ") << "values[" << i << "]";
        }
    }
    method << "); }";
    addMethod(
        ctx->parser->CreateFormattedClassMethodDefinition(method.str(), ArkruntimeImportName("stub", ctx->allocator)));
}

static ir::ClassDeclaration *CreateEmptyLambdaClassDeclaration(public_lib::Context *ctx, LambdaInfo const *info,
                                                               ir::TSTypeParameterDeclaration *newTypeParams,
                                                               checker::ObjectType *fnInterface)
{
    auto *allocator = ctx->allocator;
    auto *parser = ctx->parser;
    auto *varBinder = ctx->GetChecker()->Binder();

    auto lambdaClassName = util::UString {
        std::string_view {util::NameMangler::CreateMangledNameForLambdaObject(info->name)}, allocator};

    auto *classIdent = allocator->New<ir::Identifier>(lambdaClassName.View(), allocator);
    auto *statement =
        parser->CreateFormattedTopLevelStatement("final class @@I1 implements @@T2 {}", classIdent, fnInterface);
    auto *classDeclaration = statement->AsClassDeclaration();
    auto *classDefinition = classDeclaration->Definition();
    if (info->isFunctionAsync) {
        classDefinition->EmplaceAnnotation(CreateArkruntimeAnnotation(ctx, Signatures::ASYNC_FUNCTION_OBJECT));
    }

    // Adjust the class definition compared to what the parser gives.
    classDefinition->ClearBody();  // remove the default empty constructor
    classDefinition->AddModifiers(ir::ModifierFlags::PUBLIC);
    if (newTypeParams != nullptr) {
        classDefinition->SetTypeParams(newTypeParams);
        newTypeParams->SetParent(classDefinition);
    }

    auto *program = varBinder->GetRecordTable()->Program();
    program->Ast()->AddStatement(classDeclaration);
    classDeclaration->SetParent(program->Ast());

    return classDeclaration;
}

static ir::ClassDeclaration *CreateLambdaClass(public_lib::Context *ctx, checker::ArrowType *fntype,
                                               ir::MethodDefinition *callee, const LambdaInfo *info)
{
    auto *checker = ctx->GetChecker();
    auto *varBinder = ctx->GetChecker()->Binder();

    auto [newTypeParams, substitution] = CloneTypeParameters(ctx, info, ctx->parserProgram->GlobalClassScope());

    auto signature = fntype->ArrowSignature();
    auto *fnInterface = InvocationInterface(checker, signature->InvocationArity());
    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, ctx->parserProgram->GlobalClassScope());
    auto *classDeclaration = CreateEmptyLambdaClassDeclaration(ctx, info, newTypeParams, fnInterface);
    auto classDefinition = classDeclaration->Definition();
    classDefinition->SetReferencedMethod(info->reference);

    CreateLambdaClassFields(ctx, classDefinition, info, &substitution);
    CreateLambdaClassConstructor(ctx, classDefinition, info, &substitution);

    LambdaClassInvokeInfo invoke {signature, callee, classDefinition, &substitution};
    CreateLambdaClassInvokeMethod(ctx, info, &invoke);
    AddUnsafeCall(ctx, classDefinition, signature);

    ScopesInitPhase::RunExternalNode(classDeclaration, varBinder);
    varBinder->ResolveReferencesForScopeWithContext(classDeclaration, varBinder->TopScope());
    checker->Analyzer().CheckNode(classDeclaration);
    return classDeclaration;
}

static ir::NewClassInstanceExpression *CreateConstructorCall(public_lib::Context *ctx,
                                                             ir::TypedAstNode *lambdaOrFuncRef,
                                                             ir::ClassDeclaration *lambdaClass, const LambdaInfo *info)
{
    auto *allocator = ctx->allocator;
    auto *varBinder = ctx->GetChecker()->Binder();
    auto *checker = ctx->GetChecker();

    auto args = ArenaVector<ir::Expression *>(allocator->Adapter());
    if (info->callReceiver != nullptr) {
        args.push_back(info->callReceiver);
    }
    for (auto captured : *info->capturedVars) {
        auto *id = allocator->New<ir::Identifier>(captured->Name(), allocator);
        id->SetRange(captured->Declaration()->Node()->Range());
        args.push_back(id);
    }

    checker::ObjectType *constructedType = lambdaClass->Definition()->TsType()->AsObjectType();
    if (info->enclosingFunction != nullptr) {
        constructedType = constructedType->SubstituteArguments(
            checker->Relation(),
            (info->enclosingFunction->Signature()->TypeParams().empty() && info->callReceiver == nullptr)
                ? info->calleeClass->Definition()->TsType()->AsObjectType()->TypeArguments()
                : info->enclosingFunction->Signature()->TypeParams());
    }
    auto *newExpr = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(constructedType, allocator), std::move(args));
    auto *lambdaOrFuncRefParent = lambdaOrFuncRef->Parent();
    ES2PANDA_ASSERT(newExpr);
    newExpr->SetParent(lambdaOrFuncRefParent);
    // NOTE(dslynko, #19869): Required for correct debug-info generation
    ES2PANDA_ASSERT(newExpr);
    newExpr->SetRange(lambdaOrFuncRefParent != nullptr ? lambdaOrFuncRefParent->Range() : lambdaOrFuncRef->Range());

    auto *nearestScope = NearestScope(lambdaOrFuncRef);
    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, nearestScope);
    varBinder->ResolveReferencesForScopeWithContext(newExpr, nearestScope);

    checker::FlowScope flow(checker->Analyzer());
    auto scopeCtx = checker::ScopeContext(ctx->GetChecker(), nearestScope);
    checker->Analyzer().CheckNode(newExpr);

    // NOTE: We need to set back the TsType, which is ArrowType, to ensure to insert correct invoke calls.
    ES2PANDA_ASSERT(lambdaOrFuncRef->TsType()->IsArrowType());
    newExpr->SetTsType(lambdaOrFuncRef->TsType());

    return newExpr;
}

static ir::AstNode *ConvertLambda(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                  ir::MethodDefinition *superMethod = nullptr)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();

    checker->Analyzer().CheckNode(lambda);
    ES2PANDA_ASSERT(lambda->TsType()->IsArrowType());

    LambdaInfo info;
    ir::AstNode *enclosingClass = nullptr;
    std::tie(enclosingClass, info.enclosingFunction) = FindEnclosingClassAndFunction(lambda);
    if (enclosingClass->IsClassDeclaration()) {
        info.calleeClass = enclosingClass->AsClassDeclaration();
    } else {
        info.calleeInterface = enclosingClass->AsTSInterfaceDeclaration();
    }
    info.name = CreateCalleeName(ctx);

    auto capturedVars = varbinder::FindCaptured(allocator, lambda);
    info.capturedVars = &capturedVars;
    if (auto *thisOrSuper = FindIfNeedThis(lambda, checker); thisOrSuper != nullptr) {
        info.callReceiver = allocator->New<ir::ThisExpression>();
        info.callReceiver->SetRange(lambda->Parent()->Range());
    } else if (info.calleeInterface != nullptr) {
        info.callReceiver = allocator->New<ir::ThisExpression>();
    }
    if (superMethod != nullptr) {
        // The wrapper implements the call. Equality refers to the original
        // nonvirtual method, even at two different reference sites.
        info.reference = {superMethod, true};
    }
    info.isFunctionAsync = lambda->Function()->IsAsyncFunc();

    auto *callee = CreateCallee(ctx, lambda, &info);
    auto *lambdaType = lambda->TsType()->AsArrowType();
    auto *lambdaClass = CreateLambdaClass(ctx, lambdaType, callee, &info);
    return CreateConstructorCall(ctx, lambda, lambdaClass, &info);
}

static checker::ArrowType *MethodReferenceValueType(ir::Expression *reference)
{
    auto *parent = reference->Parent();
    auto *type =
        parent->IsGenericInstantiatedNode() ? parent->AsGenericInstantiatedNode()->TsType() : reference->TsType();
    ES2PANDA_ASSERT(type != nullptr && type->IsArrowType());
    return type->AsArrowType();
}

static ir::ScriptFunction *CreateMethodReferenceWrapperFunction(public_lib::Context *ctx, ir::Expression *funcRef,
                                                                checker::Signature const *signature)
{
    auto *allocator = ctx->allocator;
    ArenaVector<ir::Expression *> params {allocator->Adapter()};
    for (size_t index = 0; index < signature->Params().size(); ++index) {
        auto *parameter = signature->Params()[index];
        params.push_back(util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(
            allocator,
            allocator->New<ir::Identifier>(
                parameter->Name(), allocator->New<ir::OpaqueTypeNode>(parameter->TsType(), allocator), allocator),
            index >= signature->MinArgCount(), allocator));
    }
    if (auto *rest = signature->RestVar(); rest != nullptr) {
        auto *identifier = allocator->New<ir::Identifier>(rest->Name(), allocator);
        auto *spread = util::NodeAllocator::ForceSetParent<ir::SpreadElement>(allocator, ir::AstNodeType::REST_ELEMENT,
                                                                              allocator, identifier);
        spread->SetTypeAnnotation(allocator->New<ir::OpaqueTypeNode>(rest->TsType(), allocator));
        params.push_back(
            util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(allocator, spread, false, allocator));
    }
    auto *func = util::NodeAllocator::ForceSetParent<ir::ScriptFunction>(
        allocator, allocator,
        ir::ScriptFunction::ScriptFunctionData {
            nullptr,
            ir::FunctionSignature {nullptr, std::move(params),
                                   allocator->New<ir::OpaqueTypeNode>(signature->ReturnType(), allocator)},
            ir::ScriptFunctionFlags::ARROW});
    ES2PANDA_ASSERT(func != nullptr);
    ArenaVector<ir::Statement *> bodyStmts {allocator->Adapter()};
    ArenaVector<ir::Expression *> callArgs {allocator->Adapter()};

    for (auto *source : func->Params()) {
        auto *parameter = source->AsParameterExpression();
        auto *argument = parameter->Ident()->CloneReference(allocator, nullptr);
        ES2PANDA_ASSERT(argument != nullptr);
        if (parameter->IsRestParameter()) {
            callArgs.push_back(util::NodeAllocator::ForceSetParent<ir::SpreadElement>(
                allocator, ir::AstNodeType::SPREAD_ELEMENT, allocator, argument));
        } else {
            callArgs.push_back(argument);
        }
    }
    auto *parent = funcRef->Parent();
    auto *typeArguments = parent->IsGenericInstantiatedNode()
                              ? parent->AsGenericInstantiatedNode()->TypeParams()->Clone(allocator, nullptr)
                              : nullptr;
    // This node now denotes a direct source call, not a bound function value.
    // Discard the value adaptation and let ordinary binding/checking resolve its
    // method and dispatch again in the original lexical class.
    ClearTypesVariablesAndScopes(funcRef);
    if (typeArguments != nullptr) {
        ClearTypesVariablesAndScopes(typeArguments);
    }
    auto *callExpr = util::NodeAllocator::ForceSetParent<ir::CallExpression>(
        allocator, funcRef, std::move(callArgs),
        typeArguments == nullptr ? nullptr : typeArguments->AsTSTypeParameterInstantiation(), false);
    ir::Statement *stmt;
    if (signature->ReturnType()->IsUndefinedType() || signature->ReturnType()->IsVoidType()) {
        stmt = util::NodeAllocator::ForceSetParent<ir::ExpressionStatement>(allocator, callExpr);
    } else {
        stmt = util::NodeAllocator::ForceSetParent<ir::ReturnStatement>(allocator, callExpr);
    }
    bodyStmts.push_back(stmt);
    func->SetBody(util::NodeAllocator::ForceSetParent<ir::BlockStatement>(allocator, allocator, std::move(bodyStmts)));
    ES2PANDA_ASSERT(func->Body());
    func->Body()->SetParent(func);
    return func;
}

static ir::ArrowFunctionExpression *CreateMethodReferenceWrapper(public_lib::Context *ctx, ir::Expression *funcRef)
{
    auto *allocator = ctx->allocator;
    auto *varBinder = ctx->GetChecker()->Binder();
    auto *signature = MethodReferenceValueType(funcRef)->ArrowSignature();

    auto *parent = funcRef->Parent();
    auto *func = CreateMethodReferenceWrapperFunction(ctx, funcRef, signature);

    auto *lambda = util::NodeAllocator::ForceSetParent<ir::ArrowFunctionExpression>(allocator, func, allocator);
    ES2PANDA_ASSERT(lambda);
    lambda->SetParent(parent);

    auto *nearestScope = NearestScope(lambda);
    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, nearestScope);
    CheckLoweredNode(varBinder, ctx->GetChecker(), lambda);

    return lambda;
}

static LambdaInfo GenerateLambdaInfoForFunctionReference(public_lib::Context *ctx, ir::Expression *funcRef,
                                                         ir::MethodDefinition *method)
{
    auto *allocator = ctx->allocator;
    LambdaInfo info;

    if (method->Parent()->Parent()->IsClassDeclaration()) {
        info.calleeClass = method->Parent()->Parent()->AsClassDeclaration();
        ctx->GetChecker()->Analyzer().CheckNode(info.calleeClass);
    } else if (method->Parent()->Parent()->IsTSInterfaceDeclaration()) {
        info.calleeInterface = method->Parent()->Parent()->AsTSInterfaceDeclaration();
        ctx->GetChecker()->Analyzer().CheckNode(info.calleeInterface);
    } else {
        ES2PANDA_UNREACHABLE();
    }

    info.enclosingFunction = nullptr;
    info.name = CreateCalleeName(ctx);
    info.isFunctionAsync = method->HasAnyModifier(ir::ModifierFlags::ASYNC);
    info.capturedVars = allocator->New<ArenaSet<varbinder::Variable *>>(allocator->Adapter());
    info.reference = {method, false};

    if (method->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        info.callReceiver = nullptr;
    } else {
        ES2PANDA_ASSERT(funcRef->IsMemberExpression());
        info.callReceiver = funcRef->AsMemberExpression()->Object();
    }

    if (funcRef->IsMemberExpression()) {
        info.objType = funcRef->AsMemberExpression()->ObjType();
    }

    if (funcRef->Parent()->IsGenericInstantiatedNode()) {
        info.funcRefTypeParams = funcRef->Parent()->AsGenericInstantiatedNode()->TypeParams();
    }

    return info;
}

static ir::AstNode *ConvertFunctionReference(public_lib::Context *ctx, ir::Expression *funcRef)
{
    ES2PANDA_ASSERT(funcRef->IsIdentifier() ||
                    (funcRef->IsMemberExpression() &&
                     funcRef->AsMemberExpression()->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS &&
                     funcRef->AsMemberExpression()->Property()->IsIdentifier()));
    // The checked arrow retains the selected source operation's identity. The
    // lookup group may be synthetic and has no single declaration to borrow.
    auto *selected = MethodReferenceValueType(funcRef)->ArrowSignature();
    auto *binding = selected->OwnerVar();
    ES2PANDA_ASSERT(binding != nullptr && binding->Declaration() != nullptr &&
                    binding->Declaration()->Node()->IsMethodDefinition());
    auto *method = binding->Declaration()->Node()->AsMethodDefinition();

    bool const isSuper = funcRef->IsMemberExpression() && funcRef->AsMemberExpression()->Object()->IsSuperExpression();
    if (isSuper || method->HasAnyModifier(ir::ModifierFlags::PRIVATE) ||
        method->HasAnyModifier(ir::ModifierFlags::PROTECTED)) {
        // A super reference captures the base implementation. A virtual call
        // through a Base-typed field would invoke a derived override instead.
        // Check a lexical source wrapper and let normal lambda/proxy lowering
        // carry its super call, including optional/rest/type arguments.
        // LEGACY private/protected plugin references also use this route. For
        // an arbitrary receiver expression their historical evaluation timing
        // still needs a capture computer; ordinary source forbids those values.
        auto *lam = CreateMethodReferenceWrapper(ctx, funcRef);
        return lam == nullptr ? funcRef : ConvertLambda(ctx, lam, isSuper ? method : nullptr);
    }

    const LambdaInfo info = GenerateLambdaInfoForFunctionReference(ctx, funcRef, method);

    auto *funcRefType = MethodReferenceValueType(funcRef);
    auto *lambdaClass = CreateLambdaClass(ctx, funcRefType, method, &info);
    auto *constructorCall = CreateConstructorCall(ctx, funcRef, lambdaClass, &info);
    ES2PANDA_ASSERT(constructorCall);

    return constructorCall;
}

static ir::AstNode *InsertInvokeCall(public_lib::Context *ctx, ir::CallExpression *call,
                                     checker::ArrowType const *arrow)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    // Captured inputs can be rebound by later lowerings (for example an indexed
    // store). Their generated block must inherit the source call's lexical scope
    // so class/method type parameters remain resolvable on every ordinary bind.
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(call->Parent()));
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers initializers;
    auto *signature = arrow->ArrowSignature();
    auto arity = signature->InvocationArity();
    auto *callee = CaptureLoweredInput(ctx, call->Callee(), statements, initializers);
    ArenaVector<ir::Expression *> arguments(allocator->Adapter());
    ArenaVector<ir::Expression *> tail(allocator->Adapter());
    ir::Expression *rest = nullptr;
    for (auto *argument : call->Arguments()) {
        auto spread = argument->IsSpreadElement();
        auto *input = spread ? argument->AsSpreadElement()->Argument() : argument;
        auto *captured = CaptureLoweredInput(ctx, input, statements, initializers);
        if (!spread) {
            auto index = arguments.size() + tail.size();
            auto *type = checker::GetCallParameterType(checker, signature, index, false);
            ir::Expression *value = captured->CloneReference(allocator, nullptr);
            if (!checker->Relation()->IsSubtypeOf(input->TsType(), type)) {
                // Perform the source conversion before erasing the invocation arguments.
                auto name = GenName(ctx).View();
                statements.push_back(
                    ctx->parser->CreateFormattedStatement("let @@I1: @@T2 = @@E3;", name, type, value));
                value = ctx->AllocNode<ir::Identifier>(name, allocator);
            }
            (index < signature->FixedParameterCount() ? arguments : tail).push_back(value);
        } else if (signature->HasOpenRest()) {
            // Rest lowering has already copied and converted the spread.
            rest = captured->CloneReference(allocator, nullptr);
        } else {
            auto *tuple = signature->RestContainer()->AsTupleType();
            for (size_t i = 0; i < tuple->GetTupleSize(); ++i) {
                auto *index = ctx->AllocNode<ir::NumberLiteral>(lexer::Number(static_cast<uint64_t>(i)));
                arguments.push_back(ctx->AllocNode<ir::MemberExpression>(
                    captured->CloneReference(allocator, nullptr), index, ir::MemberExpressionKind::ELEMENT_ACCESS,
                    true, false));
            }
        }
    }
    while (arguments.size() < signature->FixedParameterCount()) {
        arguments.push_back(ctx->AllocNode<ir::UndefinedLiteral>());
    }
    auto pack = [&](ArenaVector<ir::Expression *> values) {
        auto *literal = ctx->AllocNode<ir::ArrayExpression>(std::move(values), allocator);
        auto *type = ctx->AllocNode<ir::OpaqueTypeNode>(checker->CreateArrayType(checker->GlobalAnyType()), allocator);
        return ctx->AllocNode<ir::TSAsExpression>(literal, type, false);
    };
    if (signature->HasOpenRest()) {
        arguments.push_back(rest != nullptr ? rest : pack(std::move(tail)));
    }
    ES2PANDA_ASSERT(arguments.size() == arity);
    if (arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY) {
        auto *array = pack(std::move(arguments));
        arguments = ArenaVector<ir::Expression *>(allocator->Adapter());
        arguments.push_back(array);
    }
    auto *member = ctx->parser->CreateFormattedExpression(
        "(@@I1 as @@T2).invoke", callee->CloneReference(allocator, nullptr), InvocationInterface(checker, arity));
    auto *invocation = ctx->AllocNode<ir::CallExpression>(member, std::move(arguments), nullptr, false);
    ir::Expression *resultExpression = invocation;
    if (!call->TsType()->IsAnyType()) {
        resultExpression = ctx->parser->CreateFormattedExpression("(@@E1) as @@T2", invocation, call->TsType());
    }
    statements.push_back(ctx->parser->CreateFormattedStatement("@@E1;", resultExpression));
    auto *result = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    result->SetParent(call->Parent());
    result->SetRange(call->Range());
    // The ordinary checker resolves the interface member and checks real
    // operands. No fabricated member binding or signature bypasses that check.
    CheckLoweredNode(checker->Binder(), checker, result, initializers);
    return result;
}

static bool IsInCalleePosition(const ir::Expression *expr)
{
    return expr->Parent()->IsCallExpression() && expr->Parent()->AsCallExpression()->Callee() == expr;
}

static bool IsEnumFunctionCall(const ir::Identifier *const id)
{
    if (id->Parent() != nullptr && id->Parent()->IsMemberExpression()) {
        const auto *const expr = id->Parent()->AsMemberExpression();
        if (expr->Object()->TsType()->IsEnumType()) {
            return true;
        }
    }

    return false;
}

[[nodiscard]] static bool IsMethodReferenceBinding(const varbinder::Variable *const var) noexcept
{
    // A synthetic method group deliberately has no borrowed declaration. Its
    // checked method shape identifies a reference; arrow-valued fields and
    // accessor results are already values and need no method adapter.
    return var != nullptr && var->TsType() != nullptr && var->TsType()->IsMethodType() &&
           !var->TsType()->AsMethodType()->IsAccessor();
}

[[nodiscard]] static bool IsMethodInLiteral(ir::ArrowFunctionExpression const *const expr) noexcept
{
    return expr->Parent()->IsProperty() && expr->Parent()->AsProperty()->TsType()->IsMethodType();
}

static bool IsConvertibleFunctionReference(const ir::AstNode *node)
{
    if (node->IsIdentifier()) {
        auto *id = node->AsIdentifier();
        auto *var = id->Variable();
        // We are running this lowering only for  files
        // so it is correct to pass  extension here to isReference()
        return (id->IsReference() && id->TsType() != nullptr && id->TsType()->IsArrowType() &&
                !IsInCalleePosition(id) && !IsEnumFunctionCall(id) && IsMethodReferenceBinding(var));
    }

    if (node->IsMemberExpression()) {
        auto *mexpr = node->AsMemberExpression();
        if (mexpr->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS && mexpr->TsType() != nullptr &&
            mexpr->TsType()->IsArrowType() && mexpr->ObjType() != nullptr && mexpr->PropVar() != nullptr) {
            ES2PANDA_ASSERT(mexpr->Property()->IsIdentifier());
            return IsMethodReferenceBinding(mexpr->PropVar()) && !IsInCalleePosition(mexpr);
        }
    }

    return false;
}

static ir::AstNode *BuildLambdaClassWhenNeeded(public_lib::Context *ctx, ir::AstNode *node)
{
    if (node->IsArrowFunctionExpression() && !IsMethodInLiteral(node->AsArrowFunctionExpression())) {
        return ConvertLambda(ctx, node->AsArrowFunctionExpression());
    }

    if (node->IsGenericInstantiatedNode()) {
        // Because of postorder iteration, the explicitly instantiated function reference was handled, we can replace
        // the instantiation node with the already instantiated one
        auto *nodeParent = node->Parent();
        node = node->AsGenericInstantiatedNode()->GetExpression();
        node->SetParent(nodeParent);
    }

    if (IsConvertibleFunctionReference(node)) {
        ES2PANDA_ASSERT(node->IsExpression());
        return ConvertFunctionReference(ctx, node->AsExpression());
    }

    return node;
}

bool LambdaConversionPhase::PerformForProgram(parser::Program *program)
{
    auto *varBinder = Context()->GetChecker()->Binder();
    varbinder::RecordTableContext bctx {varBinder, program == Context()->parserProgram ? nullptr : program};
    parser::SavedFormattingFileName savedFormattingName(Context()->parser, "lambda-conversion");

    // For reproducibility of results when several compilation sessions are executed during
    // the same process's lifetime.
    if (program == Context()->parserProgram &&
        (Context()->config->options->GetCompilationMode() < CompilationMode::SIMULTANEOUS)) {
        Context()->Names().ResetLambda();
    }

    program->Ast()->TransformChildrenRecursivelyPostorder(
        [ctx = Context()](ir::AstNode *node) { return BuildLambdaClassWhenNeeded(ctx, node); });

    // Arrow annotations and their checked bindings keep their semantic shape.
    // RuntimeTypeQuery supplies the functional-interface representation; changing
    // only annotations here would leave immutable declaration signatures stale.

    auto insertInvokeIfNeeded = [ctx = Context()](ir::AstNode *node) {
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            auto *arrow = call->ArrowView();
            if (arrow == nullptr && call->Callee()->TsType() != nullptr) {
                // LEGACY manually bound plugin/lowering calls can lack checked
                // provenance. Ordinary calls retain their exact selected view.
                auto *type = call->Callee()->TsType();
                arrow = type->IsArrowType() ? type->AsArrowType() : nullptr;
            }
            if (arrow != nullptr) {
                return InsertInvokeCall(ctx, call, arrow);
            }
        }
        return node;
    };

    // at this moment, the AST in subexpressions is not consistent, so the preorder is chosen
    program->Ast()->TransformChildrenRecursivelyPreorder(insertInvokeIfNeeded);

    return true;
}

bool LambdaConversionPhase::PostconditionForProgram(parser::Program const *program)
{
    return !program->Ast()->IsAnyChild([](ir::AstNode const *node) {
        return node->IsArrowFunctionExpression() && !IsMethodInLiteral(node->AsArrowFunctionExpression());
    });
}

}  // namespace ark::es2panda::compiler
