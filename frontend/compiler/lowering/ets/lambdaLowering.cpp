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
#include "checker/declarations.h"
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/boxingForLocals.h"
#include "compiler/lowering/ets/extensionAccessorLowering.h"
#include "compiler/lowering/ets/fieldAccessorConstruction.h"
#include "compiler/lowering/ets/lambdaLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "compiler/tir/call.h"
#include "compiler/tir/transform.h"
#include "compiler/tir/value.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/catchClause.h"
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
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/classDeclaration.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsClassImplements.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "ir/typed.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <string>
#include <unordered_map>
#include <variant>
#include <vector>

namespace ark::es2panda::compiler {

struct LambdaInfo final {
    ir::ClassDeclaration *calleeClass = nullptr;
    ir::TSInterfaceDeclaration *calleeInterface = nullptr;
    ir::ScriptFunction *enclosingFunction = nullptr;
    util::StringView name = "";
    Span<Capture const> captures {};
    checker::Type *receiverType = nullptr;
    ir::MethodReference reference;
    bool explicitTypeArguments {};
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

static ir::AstNode const *FindIfNeedThis(ir::Expression const *source)
{
    if (source->IsThisExpression() || source->IsSuperExpression()) {
        return source;
    }
    auto const *owner = util::Helpers::GetContainingTypeDeclaration(source);
    return source->FindChild([owner, source](ir::AstNode const *ast) {
        if ((!ast->IsThisExpression() && !ast->IsSuperExpression()) ||
            owner != util::Helpers::GetContainingTypeDeclaration(ast)) {
            return false;
        }
        // A literal method introduces its own receiver. A lambda inside that
        // method still captures it, but a lambda enclosing the literal must not.
        for (auto *parent = ast->Parent(); parent != source; parent = parent->Parent()) {
            if (parent->IsProperty() && parent->AsProperty()->IsMethod()) {
                return false;
            }
        }
        return true;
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
                                                            ir::ParameterExpression *param, checker::Type *newParamType)
{
    ES2PANDA_ASSERT(param != nullptr);
    auto *var = varBinder->AddParamDecl(param);
    var->SetTsType(newParamType);
    param->SetVariable(var);
    param->SetTsType(newParamType);
    param->Ident()->SetTsType(newParamType);
    return var;
}

static varbinder::Variable *AppendParameter(varbinder::Binder *binder, ArenaVector<ir::Expression *> &parameters,
                                            util::StringView name, checker::Type *type, bool rest = false)
{
    auto *allocator = binder->Allocator();
    auto *annotation = allocator->New<ir::OpaqueTypeNode>(type, allocator);
    auto *id = allocator->New<ir::Identifier>(name, allocator);
    ir::ParameterExpression *param;
    if (rest) {
        auto *spread = util::NodeAllocator::ForceSetParent<ir::SpreadElement>(allocator, ir::AstNodeType::REST_ELEMENT,
                                                                              allocator, id);
        annotation->SetParent(spread);
        spread->SetTypeAnnotation(annotation);
        spread->SetTsType(type);
        param = util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(allocator, spread, false, allocator);
    } else {
        annotation->SetParent(id);
        id->SetTsTypeAnnotation(annotation);
        param = util::NodeAllocator::ForceSetParent<ir::ParameterExpression>(allocator, id, false, allocator);
    }
    parameters.push_back(param);
    return InitNewParameterVariable(binder, param, type);
}

static ParamsAndVarMap CreateLambdaCalleeParameters(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                    Span<Capture const> captured, varbinder::ParamScope *paramScope,
                                                    checker::Substitution *substitution)
{
    auto allocator = ctx->allocator;
    auto checker = ctx->GetChecker();
    auto varBinder = ctx->GetChecker()->Binder();
    auto resParams = ArenaVector<ir::Expression *>(allocator->Adapter());
    auto varMap = ArenaMap<varbinder::Variable *, varbinder::Variable *>(allocator->Adapter());

    resParams.reserve(captured.size() + lambda->Function()->Params().size());
    auto paramLexScope = varbinder::LexicalScope<varbinder::ParamScope>::Enter(varBinder, paramScope);

    for (auto const &capture : captured) {
        auto *capturedVar = capture.source;
        auto *newType = capturedVar->TsType()->Substitute(checker->Relation(), substitution);
        varMap[capturedVar] = AppendParameter(varBinder, resParams, capturedVar->Name(), newType);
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
        auto *var = InitNewParameterVariable(varBinder, newParam, newParamType);
        if (newParam->IsRestParameter()) {
            newParam->TypeAnnotation()->SetParent(newParam->Spread());
            newParam->Spread()->SetTsType(newParamType);
        } else {
            newParam->TypeAnnotation()->SetParent(newParam->Ident());
        }
        resParams.push_back(newParam);
        varMap[oldParam->AsParameterExpression()->Variable()] = var;
    }

    return {std::move(resParams), std::move(varMap)};
}

static void ProcessCalleeMethodBody(ir::AstNode *body, checker::Checker *checker, varbinder::Scope *paramScope,
                                    checker::Substitution const &substitution,
                                    ArenaMap<varbinder::Variable *, varbinder::Variable *> const &varMap)
{
    if (body == nullptr) {
        return;
    }
    body->Scope()->SetParent(paramScope);
    if (varMap.empty() && substitution.empty()) {
        return;
    }
    body->IterateRecursively([&](ir::AstNode *node) {
        if (node->IsIdentifier()) {
            auto *id = node->AsIdentifier();
            if (auto ref = varMap.find(id->Variable()); ref != varMap.end()) {
                id->SetVariable(ref->second);
            }
        }
        if (substitution.empty()) {
            return;
        }
        if (node->IsTyped() && node->AsTyped()->TsType() != nullptr) {
            node->AsTyped()->SetTsType(node->AsTyped()->TsType()->Substitute(checker->Relation(), &substitution));
        }
        if (node->IsMemberExpression()) {
            node->AsMemberExpression()->SubstituteAccessTypes(checker->Relation(), substitution);
        }
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            call->SetSignature(call->Signature()->Substitute(checker->Relation(), &substitution));
            if (auto *arrow = call->ArrowView(); arrow != nullptr) {
                call->SetArrowView(
                    const_cast<checker::ArrowType *>(arrow)->Substitute(checker->Relation(), &substitution));
            }
        }
        if (node->IsNewClassInstanceExpression()) {
            auto *allocation = node->AsNewClassInstanceExpression();
            if (!allocation->TsType()->IsArrayType()) {
                allocation->SetSignature(allocation->Signature()->Substitute(checker->Relation(), &substitution));
            }
        }
        if (node->IsScriptFunction()) {
            node->AsScriptFunction()->SetSignature(
                node->AsScriptFunction()->Signature()->Substitute(checker->Relation(), &substitution));
        }
        if (node->IsVariableDeclarator()) {
            auto *id = node->AsVariableDeclarator()->Id();
            id->Variable()->SetTsType(id->Variable()->TsType()->Substitute(checker->Relation(), &substitution));
        }
        if (node->IsReturnStatement()) {
            auto *statement = node->AsReturnStatement();
            if (auto *type = statement->ReturnType()) {
                statement->SetReturnType(type->Substitute(checker->Relation(), &substitution));
            }
        }
    });
}

static ir::MethodDefinition *SetUpCalleeMethod(public_lib::Context *ctx, LambdaInfo const *info,
                                               CalleeMethodInfo const *cmInfo, ir::ScriptFunction *func,
                                               varbinder::Scope *scopeForMethod, tir::Body const *body = nullptr)
{
    auto *allocator = ctx->allocator;
    auto *varBinder = ctx->GetChecker()->Binder();

    auto *objType = info->calleeClass != nullptr ? info->calleeClass->Definition()->TsType()->AsObjectType()
                                                 : info->calleeInterface->TsType()->AsObjectType();
    auto *funcScope = func->Scope();
    auto *paramScope = funcScope->ParamScope();
    auto isStatic = ((info->receiverType != nullptr || info->calleeInterface != nullptr) ? ir::ModifierFlags::NONE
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
    } else {
        info->calleeInterface->Body()->Body().emplace_back(method);
        method->SetParent(info->calleeInterface->Body());
    }

    auto *var =
        std::get<1>(varBinder->NewVarDecl<varbinder::FunctionDecl>(func->Start(), cmInfo->calleeName, func));
    var->AddFlag(varbinder::VariableFlags::METHOD);
    var->SetScope(scopeForMethod);
    func->Id()->SetVariable(var);
    ES2PANDA_ASSERT(method->Id());
    method->Id()->SetVariable(var);
    if (info->receiverType != nullptr) {
        auto paramScopeCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(varBinder, paramScope);
        varBinder->AddMandatoryParam(varbinder::Binder::MANDATORY_PARAM_THIS);
        checker::ObjectMemberQuery(ctx->GetChecker())
            .Insert(objType, checker::PropertyType::INSTANCE_METHOD, var->AsLocalVariable());
    } else if (body == nullptr) {
        // Typed implementations are published together by ClosureLowering.
        checker::ObjectMemberQuery(ctx->GetChecker())
            .Insert(objType, checker::PropertyType::STATIC_METHOD, var->AsLocalVariable());
    }

    // The original body keeps its scope and checked references. Only its
    // captures and parameters have moved to new slots.
    varBinder->RegisterFunction(func);
    checker::ScopeContext scope(ctx->GetChecker(), scopeForMethod);
    checker::BuildMethodSignature(ctx->GetChecker(), method);
    if (body != nullptr) {
        tir::InstallBody(ctx, func, body);
    }
    return method;
}

static std::pair<ir::TSTypeParameterDeclaration *, checker::Substitution> CloneTypeParameters(
    public_lib::Context *ctx, LambdaInfo const *info, varbinder::Scope *enclosingScope)
{
    auto *oldTypeParams = (info->enclosingFunction != nullptr) ? info->enclosingFunction->TypeParams() : nullptr;
    auto [newTypeParams, subst0] = CloneTypeParamsForClass(ctx, oldTypeParams, info->enclosingFunction, enclosingScope);

    if (newTypeParams == nullptr && info->receiverType == nullptr && info->calleeClass != nullptr &&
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
        info->receiverType != nullptr ? classScope->InstanceMethodScope() : classScope->StaticMethodScope();

    auto [newTypeParams, substitution] = CloneTypeParameters(ctx, info, enclosingScope);
    auto *scopeForMethod = newTypeParams != nullptr ? newTypeParams->Scope() : enclosingScope;

    auto lexScope = varbinder::LexicalScope<varbinder::LocalScope>::Enter(varBinder, enclosingScope);
    auto paramScope = allocator->New<varbinder::FunctionParamScope>(allocator, scopeForMethod);

    // Lowerings after CallTargetPhase can introduce new lambdas.
    MaterializeArrowParameters(ctx, lambda->Function());
    auto [params, varMap] = CreateLambdaCalleeParameters(ctx, lambda, info->captures, paramScope, &substitution);

    auto *arrowSignature = lambda->TsType()->AsArrowType()->ArrowSignature();
    auto *alternative = arrowSignature->ReturnType()->Substitute(checker->Relation(), &substitution);
    auto *returnType = cmInfo->forcedReturnType != nullptr ? cmInfo->forcedReturnType : alternative;
    auto returnTypeAnnotation = allocator->New<ir::OpaqueTypeNode>(returnType, allocator);

    auto modifierFlags = cmInfo->auxModifierFlags | ir::ModifierFlags::PUBLIC |
                         (info->receiverType != nullptr ? ir::ModifierFlags::NONE : ir::ModifierFlags::STATIC);

    auto func = util::NodeAllocator::ForceSetParent<ir::ScriptFunction>(
        allocator, allocator,
        ISS {cmInfo->body,
             ir::FunctionSignature(newTypeParams, std::move(params), returnTypeAnnotation,
                                   arrowSignature->IsExtensionFunction()),
             ir::ScriptFunctionFlags::METHOD | cmInfo->auxFunctionFlags, modifierFlags});
    auto *funcScope = cmInfo->body == nullptr ? allocator->New<varbinder::FunctionScope>(allocator, paramScope)
                                              : cmInfo->body->Scope()->AsFunctionScope();
    ES2PANDA_ASSERT(funcScope);
    func->SetScope(funcScope);
    ProcessCalleeMethodBody(cmInfo->body, checker, paramScope, substitution, varMap);

    for (auto *param : func->Params()) {
        param->SetParent(func);
    }

    // Bind the scopes
    funcScope->BindNode(func);
    paramScope->BindNode(func);
    funcScope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(funcScope);

    return SetUpCalleeMethod(ctx, info, cmInfo, func, scopeForMethod);
}

static ir::MethodDefinition *CreateStackfulCallee(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda,
                                                  LambdaInfo const *info)
{
    ES2PANDA_ASSERT(!ctx->options->IsStacklessCoros());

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

static std::vector<ir::ClassProperty *> CreateLambdaStorage(public_lib::Context *ctx, ir::ClassDefinition *definition,
                                                            LambdaInfo const *info, checker::Substitution *substitution)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    std::vector<ir::ClassProperty *> fields;
    auto capture = [&](util::StringView name, checker::Type *type) {
        auto *id = ctx->AllocNode<ir::Identifier>(name, allocator);
        auto *applied = type->Substitute(checker->Relation(), substitution);
        auto *annotation = ctx->AllocNode<ir::OpaqueTypeNode>(applied, allocator);
        auto *field =
            ctx->AllocNode<ir::ClassProperty>(id, nullptr, annotation, ir::ModifierFlags::PUBLIC, allocator, false);
        definition->EmplaceBody(field);
        fields.push_back(field);
    };
    if (info->receiverType != nullptr) {
        capture("$this", info->receiverType);
    }
    for (auto const &entry : info->captures) {
        // Field identity follows the capture order and cannot collide with an
        // inherited method or with another lexically distinct binding.
        util::UString name("$" + std::to_string(fields.size()), allocator);
        capture(name.View(), entry.binding.StorageType());
    }
    return fields;
}

static ir::ScriptFunction *AddClosureMethod(public_lib::Context *ctx, ir::ClassDefinition *definition,
                                            util::StringView name, ir::FunctionSignature &&signature,
                                            ir::MethodDefinitionKind kind)
{
    auto *allocator = ctx->Allocator();
    auto *id = ctx->AllocNode<ir::Identifier>(name, allocator);
    auto flags = ir::ScriptFunctionFlags::METHOD;
    if (kind == ir::MethodDefinitionKind::GET) {
        id->SetAccessor();
        flags |= ir::ScriptFunctionFlags::GETTER;
    }
    auto *block = ctx->AllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
    auto modifiers = ir::ModifierFlags::PUBLIC;
    auto *function = ctx->AllocNode<ir::ScriptFunction>(
        allocator, ir::ScriptFunction::ScriptFunctionData {block, std::move(signature), flags, modifiers});
    function->SetIdent(id);
    auto *method = ctx->AllocNode<ir::MethodDefinition>(kind, id->Clone(allocator, nullptr),
                                                        ctx->AllocNode<ir::FunctionExpression>(function), modifiers,
                                                        allocator, false);
    method->SetDefaultAccessModifier(true);
    definition->EmplaceBody(method);
    return function;
}

static ir::ScriptFunction *CreateLambdaClassInvokeMethod(public_lib::Context *ctx, LambdaInfo const *info,
                                                         LambdaClassInvokeInfo *lciInfo)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    auto *anyType = checker->GlobalAnyType();
    auto *typeParams = CloneTypeParamsForSignature(ctx, lciInfo, info->explicitTypeArguments);
    auto *signature = lciInfo->lambdaSignature;
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    auto parameter = [&](checker::Type *type) {
        auto name = GenName(ctx).View();
        auto *id = ctx->AllocNode<ir::Identifier>(name, ctx->AllocNode<ir::OpaqueTypeNode>(type, allocator), allocator);
        params.push_back(ctx->AllocNode<ir::ParameterExpression>(id, false, allocator));
    };
    auto const arity = signature->InvocationArity();
    bool const packed = arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY;
    if (packed) {
        parameter(checker->CreateArrayType(anyType));
    } else {
        for (size_t i = 0; i < arity; ++i) {
            parameter(anyType);
        }
    }

    // An extension receiver is one ordinary argument here. Only the source
    // method binds it as 'this'. The invocation method owns its own receiver.
    auto *returnType = ctx->AllocNode<ir::OpaqueTypeNode>(anyType, allocator);
    return AddClosureMethod(ctx, lciInfo->classDefinition, "invoke",
                            ir::FunctionSignature(typeParams, std::move(params), returnType, false),
                            ir::MethodDefinitionKind::METHOD);
}

struct UnsafeCallMembers {
    ir::ScriptFunction *call {};
    ir::ScriptFunction *arity {};
};

static UnsafeCallMembers AddUnsafeCall(public_lib::Context *ctx, ir::ClassDefinition *definition,
                                       checker::Signature const *signature)
{
    auto arity = signature->InvocationArity();
    bool packed = arity >= checker::GlobalTypesHolder::FUNCTION_N_ARITY;
    if (!packed && signature->MinimumParameterCount() == arity) {
        return {};  // Fixed required arities use the implementation on the interface.
    }
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    UnsafeCallMembers methods;
    if (packed) {
        auto *type = ctx->AllocNode<ir::OpaqueTypeNode>(checker->GlobalIntBuiltinType(), allocator);
        methods.arity =
            AddClosureMethod(ctx, definition, "arity",
                             ir::FunctionSignature(nullptr, ArenaVector<ir::Expression *>(allocator->Adapter()), type),
                             ir::MethodDefinitionKind::GET);
    }
    auto *any = checker->GlobalAnyType();
    auto *name = ctx->AllocNode<ir::Identifier>("args", allocator);
    auto *rest = ctx->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, allocator, name);
    rest->SetTypeAnnotation(ctx->AllocNode<ir::OpaqueTypeNode>(checker->CreateArrayType(any), allocator));
    ArenaVector<ir::Expression *> params(allocator->Adapter());
    params.push_back(ctx->AllocNode<ir::ParameterExpression>(rest, false, allocator));
    auto *result = ctx->AllocNode<ir::OpaqueTypeNode>(any, allocator);
    methods.call =
        AddClosureMethod(ctx, definition, "unsafeCall", ir::FunctionSignature(nullptr, std::move(params), result),
                         ir::MethodDefinitionKind::METHOD);
    return methods;
}

static checker::Signature const *PackArgumentsSignature(public_lib::Context *ctx)
{
    auto *checker = ctx->GetChecker();
    // The prelude owns this reserved binding in both source and ABC builds.
    // Starting there avoids any module, import, or local named stub.
    auto *prelude = checker->Binder()->TopScope()->Prelude();
    ES2PANDA_ASSERT(prelude != nullptr);
    auto const name = ArkruntimeImportName("stub", ctx->Allocator());
    auto *stub = prelude->FindLocal(name, varbinder::ResolveBindingOptions::ALL);
    ES2PANDA_ASSERT(stub != nullptr);
    auto *owner = checker->GetTypeOfVariable(stub)->AsObjectType();
    auto *member = owner->GetOwnProperty(checker, checker::PropertyType::STATIC_METHOD, "packArguments");
    ES2PANDA_ASSERT(member != nullptr);
    auto const &entries = checker->GetTypeOfVariable(member)->AsMethodType()->CallSignatures();
    ES2PANDA_ASSERT(entries.size() == 1U && entries.front()->ArgCount() == 4U);
    return entries.front();
}

static ir::ClassDeclaration *CreateEmptyLambdaClassDeclaration(public_lib::Context *ctx, LambdaInfo const *info,
                                                               ir::TSTypeParameterDeclaration *newTypeParams,
                                                               checker::ObjectType *fnInterface)
{
    auto *allocator = ctx->Allocator();
    auto *varBinder = ctx->GetChecker()->Binder();
    util::UString name(util::NameMangler::CreateMangledNameForLambdaObject(info->name), allocator);
    auto *classIdent = ctx->AllocNode<ir::Identifier>(name.View(), allocator);
    auto *classDefinition =
        ctx->AllocNode<ir::ClassDefinition>(allocator, classIdent, ir::ClassDefinitionModifiers::CLASS_DECL,
                                            ir::ModifierFlags::PUBLIC | ir::ModifierFlags::FINAL);
    auto *implements =
        ctx->AllocNode<ir::TSClassImplements>(ctx->AllocNode<ir::OpaqueTypeNode>(fnInterface, allocator));
    classDefinition->EmplaceImplements(implements);
    auto *classDeclaration = ctx->AllocNode<ir::ClassDeclaration>(classDefinition, allocator);
    if (info->isFunctionAsync) {
        classDefinition->EmplaceAnnotation(CreateArkruntimeAnnotation(ctx, Signatures::ASYNC_FUNCTION_OBJECT));
    }
    if (newTypeParams != nullptr) {
        classDefinition->SetTypeParams(newTypeParams);
        newTypeParams->SetParent(classDefinition);
    }

    auto *program = varBinder->Program();
    program->Ast()->AddStatement(classDeclaration);
    classDeclaration->SetParent(program->Ast());

    return classDeclaration;
}

static checker::Signature const *InvokeTarget(checker::Checker *checker, LambdaClassInvokeInfo const &invoke)
{
    auto *function = invoke.callee->Function();
    auto *selected = invoke.lambdaSignature;
    if (invoke.classDefinition->ReferencedMethod().method == invoke.callee) {
        // Arrow types keep the applied signature and its binding, but do not
        // carry an implementation. Reattach the selected method without
        // resolving the call against its overload group a second time.
        auto *applied = selected->Substitute(checker->Relation(), invoke.substitution);
        return checker->Allocator()->New<checker::Signature>(applied->GetSignatureInfo(), applied->ReturnType(),
                                                             function, applied->Flags(), applied->Owner(),
                                                             applied->OwnerVar(), util::StringView {});
    }
    // A lifted lambda and its closure have separate copies of the enclosing
    // type parameters. Pass the closure's parameters to its implementation.
    auto *target = function->Signature();
    if (target->TypeParams().empty()) {
        return target;
    }
    auto const &arguments = invoke.classDefinition->TsType()->AsObjectType()->TypeArguments();
    ES2PANDA_ASSERT(arguments.size() == target->TypeParams().size());
    checker::Substitution substitution;
    for (size_t i = 0; i < arguments.size(); ++i) {
        substitution.emplace(target->TypeParams()[i]->AsTypeParameter(), arguments[i]);
    }
    return target->ApplyTypeArguments(checker->Relation(), &substitution);
}

static ir::ClassDeclaration *CreateLambdaClass(public_lib::Context *ctx, checker::ArrowType const *fntype,
                                               ir::MethodDefinition *callee, const LambdaInfo *info,
                                               lexer::SourceRange const &range,
                                               ir::TSTypeParameterDeclaration *newTypeParams,
                                               checker::Substitution substitution)
{
    auto *checker = ctx->GetChecker();
    auto *varBinder = checker->Binder();

    auto signature = fntype->ArrowSignature();
    auto *fnInterface = tir::InvocationInterface(checker, signature->InvocationArity());
    auto lexScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, varBinder->Program()->GlobalClassScope());
    auto *classDeclaration = CreateEmptyLambdaClassDeclaration(ctx, info, newTypeParams, fnInterface);
    auto classDefinition = classDeclaration->Definition();
    classDefinition->SetReferencedMethod(info->reference);

    auto captures = CreateLambdaStorage(ctx, classDefinition, info, &substitution);
    auto *constructor = CreateFieldConstructor(ctx, captures);
    classDefinition->EmplaceBody(constructor);

    LambdaClassInvokeInfo invoke {signature, callee, classDefinition, &substitution};
    auto *invokeFunction = CreateLambdaClassInvokeMethod(ctx, info, &invoke);
    auto const unsafe = AddUnsafeCall(ctx, classDefinition, signature);
    // Constructing and invoking the adapter belongs to the closure expression.
    // The declaration of a captured variable may be in another source file.
    SetSourceRangesRecursively(classDeclaration, range);

    ScopesInitPhase::RunExternalNode(classDeclaration, varBinder);
    varBinder->ResolveReferencesForScopeWithContext(classDeclaration, varBinder->TopScope());
    checker->Analyzer().CheckNode(classDeclaration);
    if (!checker->IsAnyError() && !BuildFieldConstructorBody(ctx, constructor->Function(), captures)) {
        checker->LogError(diagnostic::POSTCONDITION_FAILED, {"closure constructor body"}, classDefinition->Start());
        return classDeclaration;
    }
    if (!checker->IsAnyError()) {
        auto *target = InvokeTarget(checker, invoke);
        // A bound super reference captures the same instance as a virtual
        // reference. Its invocation and its equality metadata must both
        // name the selected base implementation.
        using Kind = tir::CallSite::Kind;
        auto kind = target->HasSignatureFlag(checker::SignatureFlags::STATIC) ? Kind::STATIC : Kind::VIRTUAL;
        if (info->reference.isSuper) {
            kind = Kind::DIRECT;
        }
        tir::CallSite site {kind, invokeFunction, target->ReturnType(), target};
        BuildInvokeBody(ctx, invokeFunction, site, captures, signature->InvocationArity());
        if (unsafe.call != nullptr) {
            BuildUnsafeCallBodies(ctx, unsafe.call, unsafe.arity, signature, invokeFunction->Signature(),
                                  PackArgumentsSignature(ctx));
        }
    }
    return classDeclaration;
}

template <typename Operand, typename TypeOf>
static checker::Signature const *SelectClosureConstructor(checker::Checker *checker, ir::AstNode const *origin,
                                                          checker::ObjectType *type,
                                                          Span<Operand const *const> arguments, TypeOf typeOf)
{
    auto const &constructors = type->ConstructSignatures(checker);
    // The generated class has one field constructor. Its applied owner
    // determines the operand types without another overload resolution.
    if (constructors.size() != 1U || constructors.front()->HasRestParameter() ||
        constructors.front()->ArgCount() != arguments.Size() ||
        !std::equal(arguments.begin(), arguments.end(), constructors.front()->Params().begin(),
                    [&](auto *argument, auto *parameter) {
                        return checker->Relation()->IsSubtypeOf(typeOf(argument), parameter->TsType());
                    })) {
        checker->LogError(diagnostic::POSTCONDITION_FAILED, {"closure constructor operands"}, origin->Start());
        return nullptr;
    }
    checker->ValidateSignatureAccessibility(type, constructors.front(), origin);
    return constructors.front();
}

static ir::NewClassInstanceExpression *CreateConstructorCall(public_lib::Context *ctx, ir::AstNode *origin,
                                                             checker::ArrowType *view,
                                                             ir::ClassDeclaration *lambdaClass, const LambdaInfo *info,
                                                             ir::Expression *receiver = nullptr)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();
    if (checker->IsAnyError()) {
        return nullptr;
    }

    auto args = ArenaVector<ir::Expression *>(allocator->Adapter());
    if (receiver != nullptr) {
        args.push_back(receiver);
    }
    for (auto const &entry : info->captures) {
        auto *captured = entry.source;
        auto *id = allocator->New<ir::Identifier>(captured->Name(), allocator);
        id->SetRange(captured->Declaration()->Node()->Range());
        id->SetVariable(captured);
        id->SetTsType(captured->TsType());
        args.push_back(id);
    }

    auto *constructedType = lambdaClass->Definition()->TsType()->AsObjectType();
    if (info->enclosingFunction != nullptr) {
        constructedType = constructedType->SubstituteArguments(
            checker->Relation(),
            (info->enclosingFunction->Signature()->TypeParams().empty() && info->receiverType == nullptr)
                ? info->calleeClass->Definition()->TsType()->AsObjectType()->TypeArguments()
                : info->enclosingFunction->Signature()->TypeParams());
    }
    auto *constructor = SelectClosureConstructor(checker, origin, constructedType, tir::Operands(args),
                                                 [](ir::Expression const *argument) { return argument->TsType(); });
    if (constructor == nullptr) {
        return nullptr;
    }

    auto *newExpr = util::NodeAllocator::ForceSetParent<ir::NewClassInstanceExpression>(
        allocator, allocator->New<ir::OpaqueTypeNode>(constructedType, allocator), std::move(args));
    auto *parent = origin->Parent();
    newExpr->SetParent(parent);
    newExpr->SetRange(parent != nullptr ? parent->Range() : origin->Range());
    newExpr->SetSignature(constructor);
    // The source value still has its checked arrow view. The type reference
    // records the distinct class allocated for it when Unbox lowers the call.
    newExpr->SetTsType(view);
    return newExpr;
}

static std::vector<Capture> CaptureSlots(ArenaSet<varbinder::Variable *> const &capturedVars)
{
    std::vector<Capture> captures;
    captures.reserve(capturedVars.size());
    for (auto *var : capturedVars) {
        captures.push_back({var, {var->AsLocalVariable()}});
    }
    return captures;
}

static ir::AstNode const *ChildWithin(ir::AstNode const *node, ir::AstNode const *parent)
{
    while (node != nullptr && node->Parent() != parent) {
        node = node->Parent();
    }
    return node;
}

// A deferred callback can be prepared after its enclosing body. Only a
// preceding declaration has executed at the creation site. A declaration
// without an explicit initializer still establishes its storage.
static bool DeclaredBeforeCapture(varbinder::Variable const *binding, ir::ScriptFunction const *enclosing,
                                  ir::Expression const *source)
{
    auto *decl = binding->Declaration();
    if (decl->IsParameterDecl()) {
        auto *scope = binding->GetScope();
        if (scope->IsCatchParamScope()) {
            auto *clause = scope->Node()->AsCatchClause();
            return ChildWithin(source, clause) == clause->Body();
        }
        return scope == enclosing->Scope()->ParamScope();
    }
    auto *id = decl->Node();
    auto *var = id == nullptr ? nullptr : id->Parent();
    if (!decl->IsLetOrConstDecl() || var == nullptr || !var->IsVariableDeclarator() ||
        var->AsVariableDeclarator()->Id() != id) {
        return false;
    }
    auto *statement = var->Parent();
    auto *block = statement == nullptr ? nullptr : statement->Parent();
    if (block != nullptr && block->IsForOfStatement() && block->AsForOfStatement()->Left() == statement) {
        return ChildWithin(source, block) == block->AsForOfStatement()->Body();
    }
    if (binding->TsType()->IsNeverType() || binding->TsType()->IsVoidType()) {
        return false;
    }
    if (block == nullptr) {
        return false;
    }
    bool const loop = block->IsForUpdateStatement() && block->AsForUpdateStatement()->Init() == statement;
    if (!loop && !block->IsBlockStatement()) {
        return false;
    }
    auto *use = ChildWithin(source, block);
    if (use == nullptr) {
        return false;
    }
    if (use == statement) {
        use = ChildWithin(source, statement);
        auto const &declarators = statement->AsVariableDeclaration()->Declarators();
        auto first = std::find_if(declarators.begin(), declarators.end(),
                                  [&](auto *item) { return item == use || item == var; });
        return use != nullptr && use != var && first != declarators.end() && *first == var;
    }
    if (loop) {
        return true;
    }
    auto const &body = block->AsBlockStatement()->Statements();
    auto first = std::find_if(body.begin(), body.end(), [&](auto *item) { return item == use || item == statement; });
    return first != body.end() && *first == statement;
}

static bool CanCapture(ArenaSet<varbinder::Variable *> const &captures, ir::Expression const *source,
                       ClosureEnvironment const &env)
{
    auto *outer = env.outer;
    auto *enclosing = env.enclosing;
    auto hasCell = [outer](auto *variable) {
        if (outer == nullptr) {
            return false;
        }
        auto cell = outer->find(variable);
        return cell != outer->end() && cell->second.setter != nullptr;
    };
    auto *scope = enclosing->Scope();
    for (auto *capture : captures) {
        auto *declaration = capture->Declaration();
        if (scope == nullptr || !capture->IsLocalVariable() || capture->TsType() == nullptr || declaration == nullptr ||
            capture->LexicalBound()) {
            return false;
        }
        if (hasCell(capture)) {
            continue;
        }
        // LEGACY: a classic for initializer's binding is captured by value
        // at each closure creation, even if a later operation writes it in
        // the same iteration. A write inside the closure affects its input
        // slot for that invocation. Preserve this during representation lowering.
        bool const snapshot = capture->HasFlag(varbinder::VariableFlags::PER_ITERATION);
        if (!snapshot &&
            (capture->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) || env.locals.written.count(capture) != 0)) {
            return false;
        }
        if (varbinder::EnclosingCaptureScope(capture->GetScope()) != scope) {
            // A lifted parent has already checked and captured this binding.
            // A nested closure can only forward its parent's physical slot.
            if (outer == nullptr || outer->count(capture) == 0) {
                return false;
            }
            continue;
        }
        if (!DeclaredBeforeCapture(capture, enclosing, source)) {
            return false;
        }
    }
    return true;
}

static PreparedClosure CreateClosureImplementation(public_lib::Context *ctx, ir::Expression const *source,
                                                   checker::Signature const *sourceSignature,
                                                   ir::ClassDefinition *owner, Span<checker::Type *const> leadingTypes,
                                                   Span<varbinder::LocalVariable *const> inherited,
                                                   varbinder::LocalVariable *receiver, std::vector<Capture> captures)
{
    auto *checker = ctx->GetChecker();
    auto *allocator = ctx->Allocator();
    auto const ordinary = checker::RuntimeParameterCount(sourceSignature);
    auto const count = leadingTypes.Size() + ordinary;
    auto *binder = checker->Binder();
    auto *parentScope = owner->Scope()->AsClassScope()->StaticMethodScope();
    auto *paramScope = allocator->New<varbinder::FunctionParamScope>(allocator, parentScope);
    auto *scope = allocator->New<varbinder::FunctionScope>(allocator, paramScope);
    scope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(scope);
    auto lexicalScope = varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(binder, paramScope);

    ArenaVector<ir::Expression *> parameters(allocator->Adapter());
    parameters.reserve(captures.size() + count);
    auto addSlot = [&](checker::Type *type, bool rest = false) {
        // This scope owns only physical parameters. Their names are positional
        // and preparing a rejected batch consumes no generated names.
        util::UString name(std::string(GENSYM_CORE) + std::to_string(parameters.size()), allocator);
        AppendParameter(binder, parameters, name.View(), type, rest);
    };
    for (auto const &capture : captures) {
        addSlot(capture.binding.StorageType());
    }
    // An extension receiver occupies the first visible slot in both ABIs.
    bool const extension = sourceSignature->IsExtensionFunction() && !leadingTypes.Empty();
    if (extension) {
        addSlot(sourceSignature->Params().front()->TsType());
    }
    for (auto *type : leadingTypes) {
        addSlot(type);
    }
    // The projected arrow retains optional arity. Its fixed invoke adapter
    // always supplies every callee slot, including undefined for an omission.
    for (size_t i = extension ? 1U : 0U; i < sourceSignature->ArgCount(); ++i) {
        addSlot(sourceSignature->Params()[i]->TsType());
    }
    if (auto *rest = sourceSignature->RestVar()) {
        addSlot(rest->TsType(), true);
    }
    auto *anchor = allocator->New<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()));
    anchor->SetScope(scope);
    auto *result = allocator->New<ir::OpaqueTypeNode>(sourceSignature->ReturnType(), allocator);
    auto flags = ir::ScriptFunctionFlags::METHOD;
    if (source->IsArrowFunctionExpression() && source->AsArrowFunctionExpression()->Function()->IsDeclaredAsync()) {
        flags |= ir::ScriptFunctionFlags::ASYNC;
    }
    auto *implementation = util::NodeAllocator::ForceSetParent<ir::ScriptFunction>(
        allocator, allocator,
        ISS {anchor, ir::FunctionSignature(nullptr, std::move(parameters), result), flags,
             ir::ModifierFlags::PUBLIC | ir::ModifierFlags::STATIC});
    implementation->SetScope(scope);
    scope->BindNode(implementation);
    paramScope->BindNode(implementation);
    SetSourceRangesRecursively(implementation, source->Range());

    auto const &slots = paramScope->Params();
    auto first = slots.data() + captures.size();
    Span<varbinder::LocalVariable *const> leading {first + static_cast<size_t>(extension), leadingTypes.Size()};
    Span<varbinder::LocalVariable *const> visible {first + leading.Size(), ordinary};
    if (extension) {
        auto *args = allocator->New<ArenaVector<varbinder::LocalVariable *>>(allocator->Adapter());
        args->push_back(*first);
        args->insert(args->end(), first + leading.Size() + 1U, first + count);
        visible = {args->data(), args->size()};
    }
    auto *physical =
        checker->CreateArrowType(leading.Empty() ? sourceSignature : tir::PrependParameters(sourceSignature, leading));
    ES2PANDA_ASSERT(slots.size() == captures.size() + count);
    return PreparedClosure {source,
                            implementation,
                            physical,
                            owner,
                            receiver,
                            inherited.Empty() ? leading : Span<varbinder::LocalVariable *const> {
                                first - inherited.Size(), inherited.Size()},
                            visible,
                            std::move(captures)};
}

static ir::ClassDefinition *ClosureOwner(ir::ScriptFunction const *enclosing, parser::Program *program)
{
    // An object method can be materialized after an outer function handed
    // its body to TIR. Its lexical scopes still lead to the declaring class.
    for (varbinder::Scope *scope = enclosing->Scope(); scope != nullptr; scope = scope->Parent()) {
        if (scope->IsGlobalScope() || scope->IsModuleScope()) {
            return program->GlobalClass();
        }
        auto *node = scope->Node();
        if (!scope->IsClassScope() || node == nullptr) {
            continue;
        }
        if (node->IsTSInterfaceDeclaration()) {
            // Capture the interface receiver and emit the helper in the module.
            return program->GlobalClass();
        }
        if (node->IsClassDefinition()) {
            auto *owner = node->AsClassDefinition();
            return !owner->IsLocal() && owner->Parent() != nullptr && owner->Parent()->IsClassDeclaration()
                       ? owner
                       : nullptr;
        }
    }
    return nullptr;
}

static std::optional<PreparedClosure> PrepareImplementation(public_lib::Context *ctx, ir::Expression const *source,
                                                            checker::Signature const *sourceSignature,
                                                            Span<checker::Type *const> leadingTypes,
                                                            ClosureEnvironment const &env)
{
    auto inherited = env.inherited;
    auto *enclosing = env.enclosing;
    auto *outer = env.outer;
    auto *receiver = env.receiver;
    if (enclosing == nullptr || enclosing->Scope() == nullptr || (enclosing->IsArrow() && outer == nullptr)) {
        return std::nullopt;
    }
    auto *program = enclosing->Scope()->DeclaringProgram();
    if (program == nullptr || !ctx->IsCompilationInput(program) || program->IsASTLowered() ||
        sourceSignature->ReturnType()->IsTypeError()) {
        return std::nullopt;
    }
    auto *owner = ClosureOwner(enclosing, program);
    if (owner == nullptr) {
        return std::nullopt;
    }
    auto variables = CapturedLocals(ctx, source);
    if (!CanCapture(variables, source, env)) {
        return std::nullopt;
    }

    auto captures = CaptureSlots(variables);
    if (outer != nullptr) {
        for (auto &capture : captures) {
            auto it = outer->find(capture.source);
            if (it == outer->end() || it->second.slot == nullptr) {
                return std::nullopt;
            }
            capture.binding = it->second;
        }
    }
    if (FindIfNeedThis(source) != nullptr) {
        receiver = receiver == nullptr ? LexicalReceiver(enclosing) : receiver;
        if (receiver == nullptr) {
            return std::nullopt;
        }
        LocalBinding binding {receiver};
        if (outer != nullptr) {
            auto slot = outer->find(receiver);
            if (slot == outer->end() || slot->second.slot == nullptr) {
                return std::nullopt;
            }
            binding = slot->second;
        }
        captures.push_back({receiver, binding});
    } else {
        receiver = nullptr;
    }
    // These are compiler parameters, absent from the source free variables.
    // Keep them out of the invocation signature and ahead of ordinary arguments.
    for (auto *input : inherited) {
        captures.push_back({input, {input}});
    }
    return CreateClosureImplementation(ctx, source, sourceSignature, owner, leadingTypes, inherited, receiver,
                                       std::move(captures));
}

std::optional<PreparedClosure> PrepareGeneratedClosure(public_lib::Context *ctx, ir::Expression const *source,
                                                       ir::ScriptFunction const *enclosing,
                                                       checker::ArrowType const *type, std::vector<Capture> captures)
{
    auto *program = enclosing->Scope()->DeclaringProgram();
    if (program == nullptr || !ctx->IsCompilationInput(program)) {
        return std::nullopt;
    }
    auto *owner = ClosureOwner(enclosing, program);
    if (owner == nullptr) {
        return std::nullopt;
    }
    return CreateClosureImplementation(ctx, source, type->ArrowSignature(), owner, {}, {}, nullptr,
                                       std::move(captures));
}

std::optional<PreparedClosure> PrepareClosure(public_lib::Context *ctx, ir::ArrowFunctionExpression const *source,
                                              Span<checker::Type *const> leadingTypes, ClosureEnvironment const &env)
{
    if (!env.inherited.Empty() && (!leadingTypes.Empty() || env.outer == nullptr)) {
        return std::nullopt;
    }
    if (ctx->state != public_lib::Stage::LOWERING || source == nullptr || source->TsType() == nullptr ||
        !source->TsType()->IsArrowType()) {
        return std::nullopt;
    }
    auto *checker = ctx->GetChecker();
    auto *function = source->Function();
    auto *body = function->Body();
    auto *signature = source->TsType()->AsArrowType()->ArrowSignature();
    auto *declared = function->Signature();
    auto const count = checker::RuntimeParameterCount(signature);
    auto const written = function->Params().size();
    if (function->Scope() == nullptr || (function->IsDeclaredAsync() && !ctx->options->IsStacklessCoros()) ||
        function->TypeParams() != nullptr || written > count || (written < count && signature->HasRestParameter()) ||
        body == nullptr || !body->IsBlockStatement() || declared == nullptr || !declared->HasFunction() ||
        declared->ArgCount() != signature->ArgCount() || declared->MinArgCount() != signature->MinArgCount() ||
        declared->HasRestParameter() != signature->HasRestParameter() ||
        (declared->HasRestParameter() &&
         !checker->Relation()->IsIdenticalTo(declared->RestContainer(), signature->RestContainer())) ||
        !checker->Relation()->IsIdenticalTo(declared->ReturnType(), signature->ReturnType()) ||
        std::any_of(leadingTypes.begin(), leadingTypes.end(), [checker](auto *type) {
            return type == nullptr || &type->Domain() != &checker->Types() || type->IsTypeError() ||
                   type->IsNeverType() || type->IsVoidType();
        })) {
        return std::nullopt;
    }

    return PrepareImplementation(ctx, source, declared, leadingTypes, env);
}

std::optional<PreparedClosure> PrepareThunk(public_lib::Context *ctx, ir::Expression const *source,
                                            checker::ArrowType *type, ClosureEnvironment const &env)
{
    if (ctx->state != public_lib::Stage::LOWERING || source == nullptr || source->TsType() == nullptr || type == nullptr) {
        return std::nullopt;
    }
    auto *signature = type->ArrowSignature();
    if (checker::RuntimeParameterCount(signature) != 0 ||
        !ctx->GetChecker()->Relation()->IsIdenticalTo(signature->ReturnType(), source->TsType())) {
        return std::nullopt;
    }
    return PrepareImplementation(ctx, source, signature, {}, env);
}

void PreparedClosure::BindCaptures(LocalBindings &locals) const
{
    auto const &slots = implementation->Scope()->ParamScope()->Params();
    size_t index = 0;
    for (auto const &capture : captures) {
        auto binding = capture.binding;
        binding.slot = slots[index++];
        locals.emplace(capture.source, binding);
    }
}

static ir::ClassDeclaration *PublishClosure(public_lib::Context *ctx, PreparedClosure const &prepared,
                                            tir::Body const *body)
{
    auto *checker = ctx->GetChecker();
    auto *source = prepared.source;
    auto *function = prepared.implementation;
    if (body->code.scope != function->Scope() || body->code.FallsThrough() || !function->HasBody() ||
        body->source != function->Body()) {
        return nullptr;
    }
    auto *program = prepared.owner->Scope()->DeclaringProgram();
    checker::ScopeContext checking(checker, program->GlobalScope());
    varbinder::GlobalScopeContext global(checker->Binder(), program);

    LambdaInfo info;
    info.calleeClass = prepared.owner->Parent()->AsClassDeclaration();
    info.captures = {prepared.captures.data(), prepared.captures.size()};
    info.isFunctionAsync = function->IsAsyncFunc();
    info.name = CreateCalleeName(ctx);
    CalleeMethodInfo method;
    method.calleeName = info.name;
    auto *scope = function->Scope()->ParamScope()->Parent();
    auto lexicalScope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);
    auto *callee = SetUpCalleeMethod(ctx, &info, &method, function, scope, body);
    // These private implementation entries retain the checked type terms of
    // the source. Their emitted prototypes use the terms' erased types.
    auto *closure = CreateLambdaClass(ctx, prepared.physical, callee, &info, source->Range(), nullptr, {});
    if (checker->IsAnyError()) {
        return nullptr;
    }

    if (!checker->Relation()->IsRuntimeSubtypeOf(closure->Definition()->TsType(), prepared.physical)) {
        checker->LogError(diagnostic::POSTCONDITION_FAILED, {"physical closure interface"}, source->Start());
        return nullptr;
    }
    return closure;
}

static bool InstallClosureCall(public_lib::Context *ctx, tir::Value const &allocation, ir::ClassDeclaration *closure,
                               Span<tir::Value const *const> arguments)
{
    ES2PANDA_ASSERT(allocation.Is<tir::ClosureAllocation>());
    auto *type = closure->Definition()->TsType()->AsObjectType();
    auto *constructor = SelectClosureConstructor(ctx->GetChecker(), allocation.origin, type, arguments,
                                                 [](tir::Value const *argument) { return argument->Type(); });
    if (constructor == nullptr) {
        return false;
    }
    tir::CallSite site {tir::CallSite::Kind::CONSTRUCT, allocation.origin, type, constructor};
    ArenaVector<tir::Value const *> operands(arguments.begin(), arguments.end(), ctx->Allocator()->Adapter());
    auto *call = tir::ValueBuilder(ctx, allocation.origin).CreateCall(site, std::move(operands));
    tir::ResolveAllocation(ctx, allocation, call);
    return !ctx->GetChecker()->IsAnyError();
}

bool CommitClosure(public_lib::Context *ctx, PreparedClosure const &prepared, tir::Body const *body,
                   tir::Value const &allocation, Span<tir::Value const *const> captureOperands)
{
    ES2PANDA_ASSERT(allocation.origin == prepared.source);
    auto *checker = ctx->GetChecker();
    if (ctx->loweredAllocations.count(&allocation) != 0 || captureOperands.Size() != prepared.captures.size() ||
        !std::equal(captureOperands.begin(), captureOperands.end(), prepared.captures.begin(),
                    [relation = checker->Relation()](auto *operand, auto const &capture) {
                        return operand != nullptr && operand->Type() != nullptr &&
                               &operand->Type()->Domain() == &relation->GetChecker()->Types() &&
                               relation->IsSubtypeOf(operand->Type(), capture.binding.StorageType());
                    })) {
        return false;
    }

    auto *closure = PublishClosure(ctx, prepared, body);
    return closure != nullptr && InstallClosureCall(ctx, allocation, closure, captureOperands);
}

static ir::AstNode *ConvertLambda(public_lib::Context *ctx, ir::ArrowFunctionExpression *lambda)
{
    auto *allocator = ctx->allocator;
    auto *checker = ctx->GetChecker();

    if (lambda->TsType() == nullptr) {
        checker->Analyzer().CheckNode(lambda);
    }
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

    auto captures = CaptureSlots(varbinder::FindCaptured(allocator, lambda));
    info.captures = {captures.data(), captures.size()};
    auto *thisOrSuper = FindIfNeedThis(lambda);
    ir::Expression *receiver = nullptr;
    if (thisOrSuper != nullptr || info.calleeInterface != nullptr) {
        receiver = allocator->New<ir::ThisExpression>();
        // A super use still captures the current instance. Extension receivers
        // have already become ordinary bound identifiers in CallTargetPhase.
        auto *type = thisOrSuper != nullptr && thisOrSuper->IsThisExpression()
                         ? const_cast<checker::Type *>(thisOrSuper->AsThisExpression()->TsType())
                         : util::Helpers::GetContainingObjectType(lambda);
        receiver->SetTsType(type);
        receiver->SetRange(thisOrSuper != nullptr ? lambda->Parent()->Range() : lambda->Range());
        info.receiverType =
            info.calleeClass == nullptr ? info.calleeInterface->TsType() : info.calleeClass->Definition()->TsType();
    }
    info.isFunctionAsync = lambda->Function()->IsAsyncFunc();

    auto *callee = CreateStackfulCallee(ctx, lambda, &info);
    auto *lambdaType = lambda->TsType()->AsArrowType();
    auto [typeParams, substitution] =
        CloneTypeParameters(ctx, &info, ctx->GetChecker()->Binder()->Program()->GlobalClassScope());
    auto *closure =
        CreateLambdaClass(ctx, lambdaType, callee, &info, lambda->Range(), typeParams, std::move(substitution));
    auto *construction = CreateConstructorCall(ctx, lambda, lambdaType, closure, &info, receiver);
    return construction == nullptr ? static_cast<ir::AstNode *>(lambda) : construction;
}

static checker::ArrowType *MethodReferenceValueType(ir::Expression *reference)
{
    auto *parent = reference->Parent();
    auto *type =
        parent->IsGenericInstantiatedNode() ? parent->AsGenericInstantiatedNode()->TsType() : reference->TsType();
    ES2PANDA_ASSERT(type != nullptr && type->IsArrowType());
    return type->AsArrowType();
}

static LambdaInfo GenerateLambdaInfoForFunctionReference(public_lib::Context *ctx, ir::MethodDefinition *method)
{
    LambdaInfo info;

    auto *owner = method->Function()->Signature()->Owner()->GetDeclNode();
    if (owner->IsClassDefinition()) {
        info.calleeClass = owner->Parent()->AsClassDeclaration();
    } else if (owner->IsTSInterfaceDeclaration()) {
        info.calleeInterface = owner->AsTSInterfaceDeclaration();
    } else {
        ES2PANDA_UNREACHABLE();
    }

    info.enclosingFunction = nullptr;
    info.name = CreateCalleeName(ctx);
    info.isFunctionAsync = method->HasAnyModifier(ir::ModifierFlags::ASYNC);
    info.reference = {method, false};
    return info;
}

static ir::Expression const *MethodReferenceExpression(ir::Expression const *expression)
{
    return expression->IsGenericInstantiatedNode() ? expression->AsGenericInstantiatedNode()->GetExpression()
                                                   : expression;
}

static ir::MethodDefinition *SelectedMethod(ir::Expression const *source)
{
    // The checked binding has one visible signature. Its OwnerVar can name
    // the whole overload group, whose first declaration may be private.
    auto *binding = source->IsIdentifier() ? source->Variable() : source->AsMemberExpression()->PropVar();
    auto const &group = binding->TsType()->AsMethodType()->CallSignatures();
    ES2PANDA_ASSERT(group.size() == 1U);
    auto *function = group.front()->Function();
    auto *method = function->Parent()->Parent()->AsMethodDefinition();
    ES2PANDA_ASSERT(method->Function() == function);
    return method;
}

static ir::AstNode *ConvertFunctionReference(public_lib::Context *ctx, ir::Expression *funcRef)
{
    ES2PANDA_ASSERT(funcRef->IsIdentifier() ||
                    (funcRef->IsMemberExpression() &&
                     funcRef->AsMemberExpression()->Kind() == ir::MemberExpressionKind::PROPERTY_ACCESS &&
                     funcRef->AsMemberExpression()->Property()->IsIdentifier()));
    auto *funcRefType = MethodReferenceValueType(funcRef);
    auto *selected = funcRefType->ArrowSignature();
    auto *method = SelectedMethod(funcRef);

    auto *physical = funcRefType;
    if (auto it = ctx->entryLayouts.find(method->Function()); it != ctx->entryLayouts.end()) {
        // The adapter and its invoke body must agree with the selected
        // declaration even though the source arrow has no hidden parameters.
        physical = ctx->GetChecker()->CreateArrowType(it->second->Apply(selected));
    }
    auto info = GenerateLambdaInfoForFunctionReference(ctx, method);
    if (!method->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        ES2PANDA_ASSERT(funcRef->IsMemberExpression());
        auto *member = funcRef->AsMemberExpression();
        info.receiverType = member->ObjType();
        info.reference.isSuper = member->Object()->IsSuperExpression();
    }
    info.explicitTypeArguments = funcRef->Parent()->IsGenericInstantiatedNode() &&
                                 funcRef->Parent()->AsGenericInstantiatedNode()->TypeParams() != nullptr;

    auto [typeParams, substitution] =
        CloneTypeParameters(ctx, &info, ctx->GetChecker()->Binder()->Program()->GlobalClassScope());
    auto *closure =
        CreateLambdaClass(ctx, physical, method, &info, funcRef->Range(), typeParams, std::move(substitution));
    // Only the generated operand has the projected arrow. The checked
    // method reference and its source slot retain their original types.
    auto *receiver = info.receiverType == nullptr ? nullptr : funcRef->AsMemberExpression()->Object();
    auto *construction = CreateConstructorCall(ctx, funcRef, physical, closure, &info, receiver);
    return construction == nullptr ? funcRef : construction;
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

ir::MethodDefinition *ReferencedMethod(ir::Expression const *expression)
{
    auto *source = MethodReferenceExpression(expression);
    if (!IsConvertibleFunctionReference(source) || expression->TsType() == nullptr ||
        !expression->TsType()->IsArrowType()) {
        return nullptr;
    }
    return SelectedMethod(source);
}

static bool LowerMethodReference(public_lib::Context *ctx, tir::Value const &allocation,
                                 DeferredMethodReference const &reference)
{
    if (ctx->loweredAllocations.count(&allocation) != 0) {
        return false;
    }
    auto *checker = ctx->GetChecker();
    checker::ScopeContext checking(checker, reference.program->GlobalScope());
    varbinder::GlobalScopeContext global(checker->Binder(), reference.program);

    auto *physical = allocation.Type()->AsArrowType();
    if (auto it = ctx->entryLayouts.find(reference.target->Function()); it != ctx->entryLayouts.end()) {
        physical = checker->CreateArrowType(it->second->Apply(physical->ArrowSignature()));
    }
    auto info = GenerateLambdaInfoForFunctionReference(ctx, reference.target);
    info.receiverType = reference.receiverType;
    info.reference.isSuper = reference.isSuper;
    info.explicitTypeArguments = reference.explicitTypeArguments;
    auto *closure = CreateLambdaClass(ctx, physical, reference.target, &info, allocation.origin->Range(), nullptr, {});
    if (checker->IsAnyError()) {
        return false;
    }
    Span<tir::Value const *const> arguments {&reference.receiver, reference.receiver == nullptr ? 0U : 1U};
    return InstallClosureCall(ctx, allocation, closure, arguments);
}

static bool LowerClosure(public_lib::Context *ctx, tir::Value const &allocation, DeferredClosure const &closure)
{
    tir::ValueBuilder values(ctx, allocation.origin);
    std::vector<tir::Value const *> captures;
    captures.reserve(closure.prepared.captures.size());
    for (auto const &entry : closure.prepared.captures) {
        captures.push_back(entry.binding.ReadStorage(values));
    }
    return CommitClosure(ctx, closure.prepared, closure.body, allocation, {captures.data(), captures.size()});
}

bool ClosureLowering::Perform()
{
    auto *ctx = Context();
    auto *checker = ctx->GetChecker();
    auto plans = std::move(ctx->pendingClosures);
    std::unordered_map<checker::ObjectType const *, std::vector<varbinder::LocalVariable *>> methods;
    for (auto const &[allocation, target] : plans) {
        if (auto *closure = std::get_if<DeferredClosure>(&target)) {
            if (LowerClosure(ctx, *allocation, *closure)) {
                auto const &prepared = closure->prepared;
                methods[prepared.owner->TsType()->AsObjectType()].push_back(
                    prepared.implementation->Id()->Variable()->AsLocalVariable());
                continue;
            }
        } else if (LowerMethodReference(ctx, *allocation, std::get<DeferredMethodReference>(target))) {
            continue;
        }
        if (!checker->IsAnyError()) {
            checker->LogError(diagnostic::POSTCONDITION_FAILED, {"typed closure"}, allocation->origin->Start());
        }
        return false;
    }

    // Invoke adapters use the selected callee directly. No name lookup needs
    // these private entries until the next phase. Copy each owner's map once.
    checker::ObjectMemberQuery members(checker);
    for (auto const &[owner, entries] : methods) {
        members.Insert(owner, checker::PropertyType::STATIC_METHOD, {entries.data(), entries.size()});
    }
    return true;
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

bool StackfulClosureLowering::PerformForProgram(parser::Program *program)
{
    auto *varBinder = Context()->GetChecker()->Binder();
    varbinder::GlobalScopeContext global(varBinder, program);

    program->Ast()->TransformChildrenRecursivelyPostorder(
        [ctx = Context()](ir::AstNode *node) { return BuildLambdaClassWhenNeeded(ctx, node); });

    return true;
}

bool StackfulClosureLowering::PostconditionForProgram(parser::Program const *program)
{
    return !program->Ast()->IsAnyChild([](ir::AstNode const *node) {
        return node->IsArrowFunctionExpression() && !IsMethodInLiteral(node->AsArrowFunctionExpression());
    });
}

}  // namespace ark::es2panda::compiler
