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

#include "checker/typeResolver.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/statement.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/typeNode.h"
#include <cstddef>

#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "lexer/token/sourceLocation.h"
#include "util/ustring.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/typeError.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "generated/signatures.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "varbinder/binder.h"

namespace ark::es2panda::checker {

bool Checker::IsOverloadDeclaration(ir::Expression *expr)
{
    while (expr->IsMemberExpression()) {
        expr = expr->AsMemberExpression()->Property();
    }

    if (expr->IsIdentifier() && expr->AsIdentifier()->Variable() != nullptr) {
        return expr->AsIdentifier()->Variable()->HasFlag(varbinder::VariableFlags::OVERLOAD);
    }
    return false;
}

static Type *GetParamTypeForArgument(Signature const *signature, Checker *checker, const SignatureInfo *sigInfo,
                                     size_t argIndex)
{
    auto maybeRestParam = argIndex >= signature->ArgCount();
    if (!maybeRestParam) {
        return sigInfo->params[argIndex]->TsType();
    }

    if (sigInfo->restVar == nullptr) {
        return nullptr;
    }

    auto *restType = sigInfo->restVar->TsType();
    if (util::Helpers::IsArrayType(restType)) {
        return checker->GetElementTypeOfArray(restType);
    }

    return restType;
}

static Type *GetArgumentType(Checker *checker, ir::Expression *arg)
{
    if (arg->IsSpreadElement()) {
        auto spreadArg = arg->AsSpreadElement()->Argument();
        auto type = checker->Analyzer().CheckNode(spreadArg);
        if (type->IsTupleType()) {
            return type;
        }

        if (util::Helpers::IsArrayType(type)) {
            return checker->GetElementTypeOfArray(type);
        }

        return checker->GetElementTypeOfSpreadType(type);
    }

    return checker->Analyzer().CheckNode(arg);
}

static std::pair<Type *, bool> GetArgumentTypeForInfer(Checker *checker, ir::Expression *arg)
{
    if (arg->IsArrowFunctionExpression()) {
        InferMatchContext inferMatchContext(checker, util::DiagnosticType::SEMANTIC, arg->Range(), false);
        auto *argType = GetArgumentType(checker, arg);
        if (!inferMatchContext.ValidMatchStatus()) {
            arg->CleanCheckInformation();
            return {nullptr, true};
        }
        checker->Relation()->SetNode(arg);
        return {argType, false};
    }

    return {GetArgumentType(checker, arg), false};
}

static Substitution RenameParameters(Checker *checker, Signature *signature)
{
    auto res = Substitution {};
    for (auto *tp : signature->TypeParams()) {
        auto *tpar = tp->AsTypeParameter();
        auto *newTpar = tpar->Clone(checker)->AsTypeParameter();
        newTpar->SetUnderInference();
        res.emplace(tpar, newTpar);
    }

    // Be careful about interdependenicies, thus the two-phase initialization.
    for (auto *tp : signature->TypeParams()) {
        auto *tpar = tp->AsTypeParameter();
        auto *newTpar = res[tpar]->AsTypeParameter();
        if (tpar->GetConstraintType() != nullptr) {
            newTpar->SetConstraintType(tpar->GetConstraintType()->Substitute(checker->Relation(), &res));
        }
        if (tpar->GetDefaultType() != nullptr) {
            newTpar->SetDefaultType(tpar->GetDefaultType()->Substitute(checker->Relation(), &res));
        }
    }
    return res;
}

static Substitution ComposeTemporarySubstitution(Checker *checker, Substitution *one, Substitution *two)
{
    Substitution res {};
    for (auto [tpar, val] : *one) {
        auto nval = val->Substitute(checker->Relation(), two);
        if (nval != val) {
            res.emplace(tpar, nval);
        }
    }
    return res;
}

static void InferUntilFail(Signature const *const signature, const ArenaVector<ir::Expression *> &arguments,
                           Checker *checker, Substitution *substitution)
{
    auto *sigInfo = signature->GetSignatureInfo();
    auto &sigParams = signature->GetSignatureInfo()->typeParams;
    std::vector<bool> inferStatus(arguments.size(), false);
    bool anyChange = true;
    size_t lastSubsititutionSize = 0;

    checker->Analyzer().AddStatus(checker::CheckerStatus::IN_TYPE_INFER);
    // some ets lib files require type infer from arg index 0,1,... , not fit to build graph
    ES2PANDA_ASSERT(substitution != nullptr);
    while (anyChange && substitution->size() < sigParams.size()) {
        anyChange = false;
        for (size_t ix = 0; ix < arguments.size(); ++ix) {
            if (inferStatus[ix]) {
                continue;
            }

            auto *arg = arguments[ix];
            if (arg->IsObjectExpression()) {
                continue;
            }

            Type *paramType = GetParamTypeForArgument(signature, checker, sigInfo, ix);
            if (paramType == nullptr) {
                continue;
            }

            if (!substitution->empty()) {
                paramType = paramType->Substitute(checker->Relation(), substitution);
            }

            arg->SetPreferredType(paramType);
            auto [argType, needContinue] = GetArgumentTypeForInfer(checker, arg);

            if (needContinue) {
                continue;
            }

            if (checker->EnhanceSubstitutionForType(sigInfo->typeParams, paramType, argType, substitution)) {
                inferStatus[ix] = true;
            }
            if (lastSubsititutionSize != substitution->size()) {
                lastSubsititutionSize = substitution->size();
                anyChange = true;
            }
        }
    }
    checker->Analyzer().RemoveStatus(checker::CheckerStatus::IN_TYPE_INFER);
}

static bool IsCompatibleTypeArgument(Checker *checker, TypeParameter *typeParam, Type *typeArgument,
                                     const Substitution *substitution);

static bool CheckTypeParamsConstraint(Checker *checker, const Substitution *substitution,
                                      const lexer::SourcePosition &pos)
{
    for (auto it = substitution->begin(); it != substitution->end(); ++it) {
        auto *constraintType = it->second;
        auto *typeParameter = it->first->AsTypeParameter();

        while (typeParameter->GetConstraintType() && typeParameter->GetConstraintType()->IsTypeParameter()) {
            typeParameter = typeParameter->GetConstraintType()->AsTypeParameter();
        }

        if (!IsCompatibleTypeArgument(checker, typeParameter, constraintType, substitution)) {
            checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING,
                              {constraintType, typeParameter->GetConstraintType()}, pos);
            return false;
        }
    }
    return true;
}

static std::optional<Substitution> BuildImplicitSubstitutionForArguments(Checker *checker, Signature *signature,
                                                                         const ArenaVector<ir::Expression *> &arguments,
                                                                         const lexer::SourcePosition &pos)
{
    auto substitution = Substitution {};
    auto paramRenamer = RenameParameters(checker, signature);
    auto sigRenamed = signature->Substitute(checker->Relation(), &paramRenamer);
    auto *sigInfo = sigRenamed->GetSignatureInfo();
    auto &sigParams = sigInfo->typeParams;

    InferUntilFail(sigRenamed, arguments, checker, &substitution);

    auto const &sigArgs = signature->Params();
    auto noNeverArg = std::all_of(sigArgs.begin(), sigArgs.end(),
                                  [](varbinder::LocalVariable *param) { return !param->TsType()->IsNeverType(); });
    if (substitution.size() == sigParams.size()) {
        if (!CheckTypeParamsConstraint(checker, &substitution, pos)) {
            return std::nullopt;
        }
        return ComposeTemporarySubstitution(checker, &paramRenamer, &substitution);
    }
    for (const auto typeParam : sigParams) {
        auto newTypeParam = typeParam->AsTypeParameter();
        if (auto it = substitution.find(newTypeParam); it != substitution.cend()) {
            continue;
        }
        if (newTypeParam->GetDefaultType() == nullptr) {
            if (sigArgs.empty() || noNeverArg) {
                checker->LogError(diagnostic::GENERIC_TYPE_PARAM_INFERENCE_FAILED,
                                  {typeParam, signature->Function()->Id()->Name()}, pos);
            }
            continue;
        }
        auto dflt = newTypeParam->GetDefaultType()->Substitute(checker->Relation(), &substitution);
        if (!checker->EnhanceSubstitutionForType(sigInfo->typeParams, newTypeParam, dflt, &substitution)) {
            return std::nullopt;
        }
    }
    if (substitution.size() != sigParams.size() &&
        (signature->Function()->ReturnTypeAnnotation() == nullptr ||
         sigRenamed->Function()->ReturnTypeAnnotation()->TsType() == nullptr || sigRenamed->ReturnType() == nullptr ||
         !checker->EnhanceSubstitutionForType(sigInfo->typeParams,
                                              sigRenamed->Function()->ReturnTypeAnnotation()->TsType(),
                                              sigRenamed->ReturnType(), &substitution))) {
        return std::nullopt;
    }

    if (!CheckTypeParamsConstraint(checker, &substitution, pos)) {
        return std::nullopt;
    }
    return ComposeTemporarySubstitution(checker, &paramRenamer, &substitution);
}

static std::optional<Substitution> BuildExplicitSubstitutionForArguments(Checker *checker, Signature *signature,
                                                                         const ArenaVector<ir::TypeNode *> &params,
                                                                         const lexer::SourcePosition &pos)
{
    auto &sigParams = signature->GetSignatureInfo()->typeParams;
    auto substitution = Substitution {};
    auto constraintsSubstitution = Substitution {};
    ArenaVector<Type *> instArgs {checker->Allocator()->Adapter()};

    for (size_t ix = 0; ix < params.size(); ++ix) {
        instArgs.push_back(checker::TypeResolver(checker).Resolve(params[ix]));
        if (ix < sigParams.size()) {
            checker->EmplaceSubstituted(&constraintsSubstitution, sigParams[ix]->AsTypeParameter(), instArgs[ix]);
        }
    }
    for (size_t ix = instArgs.size(); ix < sigParams.size(); ++ix) {
        auto typeParam = sigParams[ix]->AsTypeParameter();
        auto *dflt = typeParam->GetDefaultType();
        if (dflt == nullptr) {
            break;
        }

        dflt = dflt->Substitute(checker->Relation(), &constraintsSubstitution);
        instArgs.push_back(dflt);
        checker->EmplaceSubstituted(&constraintsSubstitution, typeParam, instArgs[ix]);
    }
    if (sigParams.size() != instArgs.size()) {
        checker->LogError(diagnostic::RTYPE_PARAM_COUNT_MISMATCH, {sigParams.size(), instArgs.size()}, pos);
        return std::nullopt;
    }

    for (size_t ix = 0; ix < sigParams.size(); ix++) {
        if (!IsCompatibleTypeArgument(checker, sigParams[ix]->AsTypeParameter(), instArgs[ix],
                                      &constraintsSubstitution)) {
            auto *constraintType = sigParams[ix]->AsTypeParameter()->GetConstraintType()->Substitute(
                checker->Relation(), &constraintsSubstitution);
            checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING, {instArgs[ix], constraintType}, pos);

            return std::nullopt;
        }
        checker->EmplaceSubstituted(&substitution, sigParams[ix]->AsTypeParameter(), instArgs[ix]);
    }
    return substitution;
}

static Signature *MaybeSubstituteTypeParameters(
    Checker *checker, std::tuple<Signature *, const ir::TSTypeParameterInstantiation *, TypeRelationFlag, bool> info,
    const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos)
{
    auto [signature, typeArguments, flags, _] = info;
    if (typeArguments == nullptr && signature->GetSignatureInfo()->typeParams.empty()) {
        return signature;
    }

    const std::optional<Substitution> substitution =
        (typeArguments != nullptr)
            ? BuildExplicitSubstitutionForArguments(checker, signature, typeArguments->Params(), pos)
            : BuildImplicitSubstitutionForArguments(checker, signature, arguments, pos);

    return (!substitution.has_value()) ? nullptr : signature->Substitute(checker->Relation(), &substitution.value());
}

static varbinder::Scope *NodeScope(ir::AstNode *ast)
{
    if (ast->IsBlockStatement()) {
        return ast->AsBlockStatement()->Scope();
    }
    if (ast->IsBlockExpression()) {
        return ast->AsBlockExpression()->Scope();
    }
    if (ast->IsDoWhileStatement()) {
        return ast->AsDoWhileStatement()->Scope();
    }
    if (ast->IsForInStatement()) {
        return ast->AsForInStatement()->Scope();
    }
    if (ast->IsForOfStatement()) {
        return ast->AsForOfStatement()->Scope();
    }
    if (ast->IsForUpdateStatement()) {
        return ast->AsForUpdateStatement()->Scope();
    }
    if (ast->IsSwitchStatement()) {
        return ast->AsSwitchStatement()->Scope();
    }
    if (ast->IsWhileStatement()) {
        return ast->AsWhileStatement()->Scope();
    }
    if (ast->IsCatchClause()) {
        return ast->AsCatchClause()->Scope();
    }
    if (ast->IsClassDefinition()) {
        return ast->AsClassDefinition()->Scope();
    }
    if (ast->IsScriptFunction()) {
        return ast->AsScriptFunction()->Scope()->ParamScope();
    }
    return nullptr;
}

// NOTE: #14993 merge with InstantiationContext::ValidateTypeArg
static bool IsCompatibleTypeArgument(Checker *checker, TypeParameter *typeParam, Type *typeArgument,
                                     const Substitution *substitution)
{
    if (typeArgument->IsTypeError()) {
        return true;
    }
    ES2PANDA_ASSERT(Checker::IsReferenceType(typeArgument));
    auto constraint = typeParam->GetConstraintType()->Substitute(checker->Relation(), substitution);
    return checker->Relation()->IsSupertypeOf(constraint, typeArgument->Substitute(checker->Relation(), substitution));
}

static bool EnhanceSubstitutionForType(Checker *checker, const ArenaVector<Type *> &typeParams, Type *paramType,
                                       Type *argumentType, Substitution *substitution);

static bool EnhanceSubstitutionForReadonly(Checker *checker, const ArenaVector<Type *> &typeParams,
                                           ReadonlyType *paramType, Type *argumentType, Substitution *substitution)
{
    return EnhanceSubstitutionForType(checker, typeParams, paramType->GetUnderlying(),
                                      checker->GetReadonlyType(argumentType), substitution);
}

static bool ValidateTypeSubstitution(Checker *checker, const ArenaVector<Type *> &typeParams, Type *ctype,
                                     Type *argumentType, Substitution *substitution)
{
    if (!EnhanceSubstitutionForType(checker, typeParams, ctype, argumentType, substitution)) {
        return false;
    }
    return !ctype->IsTypeParameter() ||
           (substitution->count(ctype->AsTypeParameter()) > 0 &&
            checker->Relation()->IsAssignableTo(argumentType, substitution->at(ctype->AsTypeParameter())));
}

static bool EnhanceSubstitutionForUnion(Checker *checker, const ArenaVector<Type *> &typeParams, UnionType *paramUn,
                                        Type *argumentType, Substitution *substitution)
{
    if (!argumentType->IsUnionType()) {
        bool foundValid = false;
        for (Type *ctype : paramUn->ConstituentTypes()) {
            foundValid |= ValidateTypeSubstitution(checker, typeParams, ctype, argumentType, substitution);
        }
        return foundValid;
    }
    auto *const argUn = argumentType->AsUnionType();

    std::vector<Type *> paramWlist;
    std::vector<Type *> argWlist;

    bool isIdenticalUpToTypeParams = false;
    for (auto *pc : paramUn->ConstituentTypes()) {
        for (auto *ac : argUn->ConstituentTypes()) {
            {
                // Type parameters are inferred separately, here we check the equality of the base classes
                SavedTypeRelationFlagsContext savedFlagsCtx(checker->Relation(),
                                                            TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
                isIdenticalUpToTypeParams = checker->Relation()->IsIdenticalTo(pc, ac);
            }

            if (!isIdenticalUpToTypeParams) {
                paramWlist.push_back(pc);
                argWlist.push_back(ac);
                continue;
            }

            if (!EnhanceSubstitutionForType(checker, typeParams, pc, ac, substitution)) {
                return false;
            }
        }
    }
    auto *const newArg = checker->CreateUnionType(std::move(argWlist));

    for (auto *pc : paramWlist) {
        if (!EnhanceSubstitutionForType(checker, typeParams, pc, newArg, substitution)) {
            return false;
        }
    }
    return true;
}

static bool ProcessUntypedParameter(Checker *checker, size_t paramIndex, Signature *paramSig, Signature *argSig,
                                    Substitution *substitution)
{
    auto declNode = argSig->Params()[paramIndex]->Declaration()->Node();
    if (!declNode->IsParameterExpression() || !checker->Analyzer().HasStatus(CheckerStatus::IN_TYPE_INFER)) {
        return false;
    }

    auto *paramExpr = declNode->AsParameterExpression();
    if (paramExpr->Ident()->TypeAnnotation() != nullptr) {
        return false;
    }

    Type *paramType = paramSig->Params()[paramIndex]->TsType();
    Type *inferredType = paramType->Substitute(checker->Relation(), substitution);

    varbinder::Variable *argParam = argSig->Params()[paramIndex];
    argParam->SetTsType(inferredType);
    paramExpr->Ident()->SetTsType(inferredType);
    paramExpr->Ident()->Variable()->SetTsType(inferredType);

    return true;
}

static void RemoveInvalidTypeMarkers(ir::AstNode *node) noexcept
{
    std::function<void(ir::AstNode *)> doNode = [&](ir::AstNode *nn) {
        if (nn->IsTyped() && !(nn->IsExpression() && nn->AsExpression()->IsTypeNode()) &&
            nn->AsTyped()->TsType() != nullptr && nn->AsTyped()->TsType()->IsTypeError()) {
            nn->AsTyped()->SetTsType(nullptr);
        }
        if (nn->IsIdentifier() && nn->AsIdentifier()->TsType() != nullptr &&
            nn->AsIdentifier()->TsType()->IsTypeError()) {
            nn->AsIdentifier()->SetVariable(nullptr);
        }
        if (!nn->IsTypeReference()) {
            nn->Iterate([&](ir::AstNode *child) { doNode(child); });
        }
    };

    doNode(node);
}

static void ResetInferredTypeInArrowBody(ir::AstNode *body, Checker *checker,
                                         std::unordered_set<varbinder::Variable *> &inferredVarSet)
{
    checker::ScopeContext scopeCtx(checker, body->Parent()->Scope());
    std::function<void(ir::AstNode *)> doNode = [&](ir::AstNode *node) {
        if (node->IsIdentifier()) {
            auto *id = node->AsIdentifier();
            if (inferredVarSet.count(id->Variable()) == 0U) {
                return;
            }

            ir::AstNode *checkNode = id;
            while (checkNode->Parent()->IsTyped() && checkNode->Parent()->AsTyped()->TsType() == nullptr &&
                   checkNode->Parent() != body) {
                checkNode = checkNode->Parent();
            }
            checker->Analyzer().CheckNode(checkNode);
        }
        if (node->IsVariableDeclarator()) {
            auto *id = node->AsVariableDeclarator()->Id();
            inferredVarSet.emplace(id->Variable());
            checker->Analyzer().CheckNode(node);
        }
    };
    body->IterateRecursively(doNode);
}

static void ResetInferredNode(Checker *checker, std::unordered_set<varbinder::Variable *> &inferredVarSet)
{
    auto relation = checker->Relation();
    auto resetFuncState = [](ir::ArrowFunctionExpression *expr) {
        auto *func = expr->Function();
        func->SetSignature(nullptr);
        func->ClearReturnStatements();
        expr->SetTsType(nullptr);
    };

    const bool hasValidNode = relation->GetNode() != nullptr && relation->GetNode()->IsArrowFunctionExpression();
    if (!checker->Analyzer().HasStatus(CheckerStatus::IN_TYPE_INFER) || !hasValidNode) {
        return;
    }

    auto *arrowFunc = relation->GetNode()->AsArrowFunctionExpression();
    relation->SetNode(nullptr);

    RemoveInvalidTypeMarkers(arrowFunc);
    ResetInferredTypeInArrowBody(arrowFunc->Function()->Body(), checker, inferredVarSet);
    resetFuncState(arrowFunc);
    checker->Analyzer().CheckNode(arrowFunc);
}

static bool EnhanceSubstitutionForNonNullish(Checker *checker, const ArenaVector<Type *> &typeParams,
                                             NonNullishType *paramType, Type *argumentType, Substitution *substitution)
{
    if (argumentType->IsNonNullishType()) {
        ES2PANDA_ASSERT(argumentType->AsNonNullishType()->GetUnderlying() != nullptr);
        return EnhanceSubstitutionForType(checker, typeParams, paramType->GetUnderlying(),
                                          argumentType->AsNonNullishType()->GetUnderlying(), substitution);
    }
    return EnhanceSubstitutionForType(checker, typeParams, paramType->GetUnderlying(), argumentType, substitution);
}

static bool EnhanceSubstitutionTypeParameter(Checker *checker, TypeParameter *paramType, Type *argumentType,
                                             Substitution *substitution)
{
    auto *const originalTparam = paramType->GetOriginal();
    if (argumentType->IsTypeParameter() && argumentType->AsTypeParameter()->GetOriginal() == originalTparam) {
        return false;
    }
    if (!Checker::IsReferenceType(argumentType)) {
        checker->LogError(diagnostic::INFERENCE_TYPE_INCOMPAT, {paramType, argumentType},
                          paramType->GetDeclNode()->Start());
        return false;
    }

    // #23068 substitution happens before the constraint check, should be restored
    auto trialSubstitution = *substitution;
    checker->EmplaceSubstituted(&trialSubstitution, originalTparam, argumentType);
    if (!IsCompatibleTypeArgument(checker, paramType, argumentType, &trialSubstitution)) {
        return false;
    }
    checker->EmplaceSubstituted(substitution, originalTparam, argumentType);
    return true;
}

static bool EnhanceSubstitutionForFunction(Checker *checker, const ArenaVector<Type *> &typeParams,
                                           FunctionType *paramType, Type *argumentType, Substitution *substitution)
{
    auto const enhance = [checker, &typeParams, substitution](Type *ptype, Type *atype) {
        return EnhanceSubstitutionForType(checker, typeParams, ptype, atype, substitution);
    };

    if (!argumentType->IsFunctionType()) {
        return true;
    }

    auto *paramSig = paramType->ArrowSignature();
    auto *argSig = argumentType->AsFunctionType()->ArrowSignature();
    auto *const argFunction = argSig->HasFunction() && argSig->Function()->Signature() == argSig
                                  ? argSig->Function()
                                  : nullptr;

    if (paramSig->MinArgCount() < argSig->MinArgCount()) {
        return false;
    }

    bool res = true;
    const size_t commonArity = std::min(argSig->ArgCount(), paramSig->ArgCount());

    std::unordered_set<varbinder::Variable *> inferredVarSet;
    for (size_t idx = 0; idx < commonArity; idx++) {
        auto *declNode = argSig->Params()[idx]->Declaration()->Node();
        if (ProcessUntypedParameter(checker, idx, paramSig, argSig, substitution)) {
            inferredVarSet.emplace(declNode->AsParameterExpression()->Ident()->Variable());
            continue;
        }
        res &= enhance(paramSig->Params()[idx]->TsType(), argSig->Params()[idx]->TsType());
    }

    ResetInferredNode(checker, inferredVarSet);
    if (argFunction != nullptr) {
        argSig = argFunction->Signature();
        if (argSig == nullptr) {
            return false;
        }
    }

    if (argSig->HasRestParameter() && paramSig->HasRestParameter()) {
        res &= enhance(paramSig->RestVar()->TsType(), argSig->RestVar()->TsType());
    }
    res &= enhance(paramSig->ReturnType(), argSig->ReturnType());

    return res;
}

static bool EnhanceSubstitutionForAwaited(Checker *checker, const ArenaVector<Type *> &typeParams,
                                          AwaitedType *paramType, Type *argumentType, Substitution *substitution)
{
    auto *argumentAwaitedType =
        argumentType->IsAwaitedType() ? argumentType->AsAwaitedType()->GetUnderlying() : argumentType;
    auto *paramAwaitedType = paramType->GetUnderlying();
    return EnhanceSubstitutionForType(checker, typeParams, paramAwaitedType, argumentAwaitedType, substitution);
}

// Try to find the base type somewhere in object subtypes. Incomplete, yet safe
static ObjectType *FindEnhanceTargetInSupertypes(ObjectType *object, ObjectType *base)
{
    ES2PANDA_ASSERT(base == base->GetOriginalBaseType());
    if (object->GetConstOriginalBaseType() == base) {
        return object;
    }
    auto const traverse = [base](ObjectType *v) { return FindEnhanceTargetInSupertypes(v, base); };

    for (auto itf : object->Interfaces()) {
        auto res = traverse(itf);
        if (res != nullptr) {
            return res;
        }
    }

    if (object->SuperType() != nullptr) {
        auto res = traverse(object->SuperType());
        if (res != nullptr) {
            return res;
        }
    }
    return nullptr;
}

static bool EnhanceSubstitutionForObject(Checker *checker, const ArenaVector<Type *> &typeParams, ObjectType *paramType,
                                         Type *argumentType, Substitution *substitution)
{
    auto const enhance = [checker, &typeParams, substitution](Type *ptype, Type *atype) {
        return EnhanceSubstitutionForType(checker, typeParams, ptype, atype, substitution);
    };

    if (!argumentType->IsObjectType()) {
        return true;
    }
    auto enhanceType = FindEnhanceTargetInSupertypes(argumentType->AsObjectType(), paramType->GetOriginalBaseType());
    if (enhanceType == nullptr) {
        return true;
    }
    ES2PANDA_ASSERT(enhanceType->GetOriginalBaseType() == paramType->GetOriginalBaseType());
    bool res = true;
    for (size_t i = 0; i < enhanceType->TypeArguments().size(); i++) {
        res &= enhance(paramType->TypeArguments()[i], enhanceType->TypeArguments()[i]);
    }
    return res;
}

static bool EnhanceSubstitutionForArray(Checker *checker, const ArenaVector<Type *> &typeParams,
                                        ArrayType *const paramType, Type *const argumentType,
                                        Substitution *const substitution)
{
    auto *const elementType = argumentType->IsArrayType() ? argumentType->AsArrayType()->ElementType() : argumentType;

    return EnhanceSubstitutionForType(checker, typeParams, paramType->ElementType(), elementType, substitution);
}

static bool EnhanceSubstitutionForResizableArray(Checker *checker, const ArenaVector<Type *> &typeParams,
                                                 ResizableArrayType *const paramType, Type *const argumentType,
                                                 Substitution *const substitution)
{
    auto *const elementType =
        argumentType->IsResizableArrayType() ? argumentType->AsResizableArrayType()->ElementType() : argumentType;

    return EnhanceSubstitutionForType(checker, typeParams, paramType->ElementType(), elementType, substitution);
}

static bool EnhanceSubstitutionForReturnTypeUtilityType(Checker *checker, const ArenaVector<Type *> &typeParams,
                                                        const ReturnTypeUtilityType *paramType, Type *argumentType,
                                                        Substitution *substitution)
{
    // If the argument is not a ReturnType<T> type, then the best infer about T, is that it is a function type.
    // (It can be a union of them, never type etc..., but these can be achieved with explicit instantiation)
    auto *argumentReturnTypeType = argumentType->IsReturnTypeUtilityType()
                                       ? argumentType->AsReturnTypeUtilityType()->GetUnderlying()
                                       : static_cast<Type *>(checker->GlobalBuiltinFunctionType());
    Type *paramReturnTypeType = paramType->IsReturnTypeUtilityType()
                                    ? paramType->GetUnderlying()
                                    : static_cast<Type *>(checker->GlobalBuiltinFunctionType());
    return EnhanceSubstitutionForType(checker, typeParams, paramReturnTypeType, argumentReturnTypeType, substitution);
}

static bool EnhanceSubstitutionForUtilityType(Checker *checker, const ArenaVector<Type *> &typeParams, Type *paramType,
                                              Type *argumentType, Substitution *substitution)
{
    if (paramType->IsReadonlyType()) {
        return EnhanceSubstitutionForReadonly(checker, typeParams, paramType->AsReadonlyType(), argumentType,
                                              substitution);
    }
    if (paramType->IsAwaitedType()) {
        return EnhanceSubstitutionForAwaited(checker, typeParams, paramType->AsAwaitedType(), argumentType,
                                             substitution);
    }
    if (paramType->IsReturnTypeUtilityType()) {
        return EnhanceSubstitutionForReturnTypeUtilityType(checker, typeParams, paramType->AsReturnTypeUtilityType(),
                                                           argumentType, substitution);
    }
    if (paramType->IsNonNullishType()) {
        return EnhanceSubstitutionForNonNullish(checker, typeParams, paramType->AsNonNullishType(), argumentType,
                                                substitution);
    }

    return true;
}

/* A very rough and imprecise partial type inference */
// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
static bool EnhanceSubstitutionForType(Checker *checker, const ArenaVector<Type *> &typeParams, Type *paramType,
                                       Type *argumentType, Substitution *substitution)
{
    ES2PANDA_ASSERT(argumentType != nullptr);
    if (paramType->IsTypeParameter()) {
        auto *const originalTparam = paramType->AsTypeParameter()->GetOriginal();
        if (std::find(typeParams.begin(), typeParams.end(), originalTparam) != typeParams.end() &&
            substitution->count(originalTparam) == 0) {
            return EnhanceSubstitutionTypeParameter(checker, paramType->AsTypeParameter(), argumentType, substitution);
        }
    }
    if (paramType->IsFunctionType()) {
        return EnhanceSubstitutionForFunction(checker, typeParams, paramType->AsFunctionType(), argumentType,
                                              substitution);
    }
    if (paramType->IsUnionType()) {
        return EnhanceSubstitutionForUnion(checker, typeParams, paramType->AsUnionType(), argumentType, substitution);
    }
    if (paramType->IsResizableArrayType()) {
        return EnhanceSubstitutionForResizableArray(checker, typeParams, paramType->AsResizableArrayType(),
                                                    argumentType, substitution);
    }
    if (paramType->IsObjectType()) {
        return EnhanceSubstitutionForObject(checker, typeParams, paramType->AsObjectType(), argumentType, substitution);
    }
    if (paramType->IsArrayType()) {
        return EnhanceSubstitutionForArray(checker, typeParams, paramType->AsArrayType(), argumentType, substitution);
    }

    return EnhanceSubstitutionForUtilityType(checker, typeParams, paramType, argumentType, substitution);
}

bool Checker::EnhanceSubstitutionForType(const ArenaVector<Type *> &typeParams, Type *paramType, Type *argumentType,
                                         Substitution *substitution)
{
    return checker::EnhanceSubstitutionForType(this, typeParams, paramType, argumentType, substitution);
}

// #22952: optional arrow leftovers
static bool CheckLambdaAssignable(Checker *checker, ir::Expression *expr, Type *paramType, ir::ScriptFunction *lambda);

static bool CheckLambdaAssignableUnion(Checker *checker, ir::Expression *expr, UnionType *paramType,
                                       ir::ScriptFunction *lambda)
{
    for (auto *type : paramType->ConstituentTypes()) {
        if (CheckLambdaAssignable(checker, expr, type, lambda)) {
            return true;
        }
    }
    return false;
}

static bool CheckLambdaTypeParameter(Checker *checker, ir::ScriptFunction *lambda)
{
    if (lambda->Params().empty()) {
        return true;
    }
    for (auto param : lambda->Params()) {
        if (param->IsParameterExpression() && param->AsParameterExpression()->Ident()->TypeAnnotation() == nullptr &&
            param->AsParameterExpression()->Ident()->TsType()->IsTypeError()) {
            checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {param->AsParameterExpression()->Ident()->Name()},
                              param->Start());
            return false;
        }
    }
    return true;
}

// #22952: optional arrow leftovers
static bool CheckLambdaAssignable(Checker *checker, ir::Expression *expr, Type *paramType, ir::ScriptFunction *lambda)
{
    if (paramType->IsTypeAliasType()) {
        paramType = paramType->AsTypeAliasType()->GetTargetType();
    }

    if (!paramType->IsArrowType()) {
        // the surrounding function is made so we can *bypass* the typecheck in the "inference" context,
        // however the body of the function has to be checked in any case
        if (paramType->IsUnionType()) {
            return CheckLambdaAssignableUnion(checker, expr, paramType->AsUnionType(), lambda);
        }

        if (checker->Relation()->IsSupertypeOf(paramType, checker->GlobalBuiltinFunctionType())) {
            ES2PANDA_ASSERT(lambda->Parent()->IsArrowFunctionExpression());
            lambda->Parent()->AsArrowFunctionExpression()->SetPreferredType(nullptr);
            checker->Analyzer().CheckNode(lambda->Parent());
            return true;
        }
        return false;
    }

    // Workaround for lambda with type param, should be removed after preferred type regularization
    ir::AstNode *typeAnn = expr->AsParameterExpression()->Ident()->TypeAnnotation();
    if (typeAnn == nullptr) {
        return false;
    }
    if (typeAnn->IsTypeReference() && !typeAnn->AsTypeReference()->TsType()->IsArrayType()) {
        typeAnn = util::Helpers::DerefTypeReference(typeAnn);
    }
    if (typeAnn->IsTSTypeParameter() && !CheckLambdaTypeParameter(checker, lambda)) {
        return false;
    }

    auto *calleeType = paramType->AsFunctionType();
    const size_t restVarCount = calleeType->ArrowSignature()->RestVar() != nullptr ? 1 : 0;
    return lambda->Params().size() <= calleeType->ArrowSignature()->Params().size() + restVarCount;
}

// #22952: remove optional arrow leftovers
static bool CheckOptionalLambdaFunction(Checker *checker, ir::Expression *argument, Signature *substitutedSig,
                                        size_t index)
{
    auto param = substitutedSig->Params()[index]->Declaration()->Node()->AsParameterExpression();
    if (argument->IsArrowFunctionExpression()) {
        auto *const arrowFuncExpr = argument->AsArrowFunctionExpression();
        ir::ScriptFunction *const lambda = arrowFuncExpr->Function();

        return CheckLambdaAssignable(checker, param, substitutedSig->Params()[index]->TsType(), lambda);
    }

    return true;
}

static bool IsInvalidArgumentAsIdentifier(varbinder::Scope *scope, const ir::Identifier *identifier)
{
    auto result = scope->Find(identifier->Name());
    return result.variable != nullptr &&
           (result.variable->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE_OR_ENUM |
                                     varbinder::VariableFlags::TYPE_ALIAS));
}

static bool CheckArrowFunctionParamIfNeeded(Checker *checker, Signature *substitutedSig,
                                            const ArenaVector<ir::Expression *> &arguments, TypeRelationFlag flags)
{
    if ((flags & TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA) != 0 && arguments.back()->IsArrowFunctionExpression()) {
        ir::ScriptFunction *const lambda = arguments.back()->AsArrowFunctionExpression()->Function();
        auto targetParm = substitutedSig->GetSignatureInfo()->params.back()->Declaration()->Node();
        auto targetParmType = substitutedSig->GetSignatureInfo()->params.back()->TsType();
        if (!CheckLambdaAssignable(checker, targetParm->AsParameterExpression(), targetParmType, lambda)) {
            return false;
        }
    }
    return true;
}

// Note: (Issue27688) if lambda is trailing lambda transferred, it must be in recheck.
// in signature matching, foo(()=>void) should be the same with foo() {}
static bool HasTransferredTrailingLambda(const ArenaVector<ir::Expression *> &arguments)
{
    return !arguments.empty() && arguments.back()->IsArrowFunctionExpression() &&
           arguments.back()->AsArrowFunctionExpression()->Function()->IsTrailingLambda();
}

bool ValidateRestParameter(Checker *checker, Signature *signature, const ArenaVector<ir::Expression *> &arguments,
                           const lexer::SourcePosition &pos, TypeRelationFlag flags)
{
    size_t const argCount = arguments.size();
    size_t compareCount = argCount;
    auto const hasRestParameter = signature->HasRestParameter();
    if ((flags & TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA) != 0 && !signature->Params().empty() &&
        signature->Params().back()->Declaration()->Node()->AsParameterExpression()->IsOptional()) {
        compareCount = compareCount - 1;
    }

    if (!hasRestParameter && argCount > 0 && arguments[argCount - 1]->IsSpreadElement()) {
        checker->LogError(diagnostic::ERROR_ARKTS_SPREAD_ONLY_WITH_REST, {}, pos);
        return false;
    }
    if (compareCount < signature->MinArgCount() || (argCount > signature->ArgCount() && !hasRestParameter)) {
        checker->LogError(diagnostic::PARAM_COUNT_MISMATCH, {signature->MinArgCount(), argCount}, pos);
        return false;
    }
    if (hasRestParameter &&
        (((flags & TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA) != 0) || HasTransferredTrailingLambda(arguments))) {
        return false;
    }
    return !(argCount > signature->ArgCount() && hasRestParameter &&
             (flags & TypeRelationFlag::IGNORE_REST_PARAM) != 0);
}

// NOTE(dkofanov): Mimics type inferrence for integer literals. Also relies on the implicit widening which occurs
// later in checker and 'CheckCastLiteral' during 'ConstantExpressionLowering'.
static void InferTypeForNumberLiteral(Checker *checker, ir::NumberLiteral *argumentLiteral, Type *paramType)
{
    if (argumentLiteral->IsFolded() || argumentLiteral->IsNarrowingBlocked()) {
        return;
    }
    argumentLiteral->SetTsType(nullptr);
    argumentLiteral->SetPreferredType(paramType);
    auto &number = argumentLiteral->AsNumberLiteral()->Number();

    auto *typeRel = checker->Relation();
    if (typeRel->IsSupertypeOf(checker->GlobalLongBuiltinType(), paramType)) {
        number.TryNarrowTo<int64_t>();
    } else if (typeRel->IsSupertypeOf(checker->GlobalIntBuiltinType(), paramType)) {
        number.TryNarrowTo<int32_t>();
    } else if (typeRel->IsSupertypeOf(checker->GlobalShortBuiltinType(), paramType)) {
        number.TryNarrowTo<int16_t>();
    } else if (typeRel->IsSupertypeOf(checker->GlobalByteBuiltinType(), paramType)) {
        number.TryNarrowTo<int8_t>();
    }
}

static bool SetPreferredTypeForArrayArgument(Checker *checker, ir::ArrayExpression *arrayExpr,
                                             Signature *substitutedSig);

static bool IsValidRestArgument(Checker *checker, ir::Expression *const argument, Signature *const substitutedSig,
                                const TypeRelationFlag flags, const std::size_t index)
{
    auto *restParamType = substitutedSig->RestVar()->TsType();
    if (restParamType->IsTupleType()) {
        return false;
    }
    if (argument->IsObjectExpression()) {
        argument->SetPreferredType(checker->GetElementTypeOfArray(restParamType));
        // Object literals should be checked separately afterwards after call resolution
        return true;
    }

    // Set preferred type for array expressions before checking, similar to spread elements
    if (argument->IsArrayExpression()) {
        if (!SetPreferredTypeForArrayArgument(checker, argument->AsArrayExpression(), substitutedSig)) {
            return false;
        }
    }

    const auto argumentType = checker->Analyzer().CheckNode(argument);

    auto targetType = checker->GetElementTypeOfArray(restParamType);
    auto const invocationCtx = checker::InvocationContext(
        checker->Relation(), argument, argumentType, targetType, argument->Start(),
        {{diagnostic::REST_PARAM_INCOMPAT_AT, {argumentType, targetType, index + 1}}}, flags);

    bool result = invocationCtx.IsInvocable();
    // Clear preferred type if invocation fails, similar to spread elements
    if (!result && argument->IsArrayExpression()) {
        checker->ModifyPreferredType(argument->AsArrayExpression(), nullptr);
    }

    return result;
}

static bool SetPreferredTypeForArrayArgument(Checker *checker, ir::ArrayExpression *arrayExpr,
                                             Signature *substitutedSig)
{
    auto *const restVarType = substitutedSig->RestVar()->TsType();
    if (!restVarType->IsArrayType() && !restVarType->IsResizableArrayType()) {
        return true;
    }
    auto targetType = checker->GetElementTypeOfArray(restVarType);
    // Validate tuple size before setting preferred type
    if (targetType->IsTupleType()) {
        auto *tupleType = targetType->AsTupleType();
        if (tupleType->GetTupleSize() != arrayExpr->Elements().size()) {
            // Size mismatch - don't set preferred type, this will cause a type error
            return false;
        }
    }
    arrayExpr->SetPreferredType(targetType);
    return true;
}

static void PrepareComparisonTypes(Checker *checker, Type **argumentType, Type **targetType)
{
    if (!util::Helpers::IsArrayType(*argumentType) && !(*argumentType)->IsTupleType()) {
        *argumentType = checker->GetElementTypeOfSpreadType(*argumentType);
        if (util::Helpers::IsArrayType(*targetType)) {
            *targetType = checker->GetElementTypeOfArray(*targetType);
        }
    }

    while (util::Helpers::IsArrayType(*targetType) &&
           (util::Helpers::IsArrayType(*argumentType) || (*argumentType)->IsTupleType())) {
        if ((*argumentType)->IsTupleType()) {
            *argumentType = util::Helpers::CreateUnionOfTupleConstituentTypes(checker, (*argumentType)->AsTupleType());
        } else {
            *argumentType = checker->GetElementTypeOfArray(*argumentType);
        }
        *targetType = checker->GetElementTypeOfArray(*targetType);
    }
}

static bool ValidateSpreadRestArgument(Checker *checker, ir::Expression *argument, Signature *substitutedSig,
                                       TypeRelationFlag flags, [[maybe_unused]] size_t index)
{
    auto *const restArgument = argument->AsSpreadElement()->Argument();
    Type *targetType = substitutedSig->RestVar()->TsType();

    argument->SetPreferredType(targetType);
    Type *argumentType = checker->Analyzer().CheckNode(argument);

    // Types comparison here should be performed without error generation on fail
    // because it may be a search of valid signature in the set of overloaded methods
    PrepareComparisonTypes(checker, &argumentType, &targetType);
    auto const invocationCtx = checker::InvocationContext(checker->Relation(), restArgument, argumentType, targetType,
                                                          argument->Start(), {}, flags);
    if (!invocationCtx.IsInvocable()) {
        if (restArgument->IsArrayExpression()) {
            checker->ModifyPreferredType(restArgument->AsArrayExpression(), nullptr);
            argument->SetTsType(nullptr);
        }
        return false;
    }
    return true;
}

static bool SetPreferredTypeBeforeValidate(Checker *checker, ir::Expression *argument, Type *paramType,
                                           TypeRelationFlag flags, bool isRestParam = false);

static bool ValidateSignatureRestParams(Checker *checker, Signature *substitutedSig,
                                        const ArenaVector<ir::Expression *> &arguments, TypeRelationFlag flags)
{
    size_t const argumentCount = arguments.size();
    auto const commonArity = std::min(substitutedSig->ArgCount(), argumentCount);
    auto restParamType = substitutedSig->RestVar()->TsType();
    if (argumentCount == commonArity && restParamType->IsTupleType()) {
        return false;
    }

    for (size_t index = commonArity; index < argumentCount; ++index) {
        auto &argument = arguments[index];
        auto preferredType =
            restParamType->IsTupleType() ? restParamType : checker->GetElementTypeOfArray(restParamType);
        if (!SetPreferredTypeBeforeValidate(checker, argument, preferredType, flags, true)) {
            return false;
        }

        if (!argument->IsSpreadElement()) {
            if (!IsValidRestArgument(checker, argument, substitutedSig, flags, index)) {
                return false;
            }
            continue;
        }

        if (!ValidateSpreadRestArgument(checker, argument, substitutedSig, flags, index)) {
            return false;
        }
    }

    return true;
}

bool IsSignatureAccessible(Signature *sig, ObjectType *containingClass, TypeRelation *relation)
{
    // NOTE(vivienvoros): this check can be removed if signature is implicitly declared as public according to the
    // spec.
    if (!sig->HasSignatureFlag(SignatureFlags::PUBLIC | SignatureFlags::PROTECTED | SignatureFlags::PRIVATE)) {
        return true;
    }

    if (sig->HasSignatureFlag(SignatureFlags::PUBLIC) || sig->Owner() == containingClass ||
        (sig->HasSignatureFlag(SignatureFlags::PROTECTED) && relation->IsSupertypeOf(sig->Owner(), containingClass))) {
        return true;
    }

    return false;
}

static std::vector<bool> FindTypeInferenceArguments(const ArenaVector<ir::Expression *> &arguments)
{
    std::vector<bool> argTypeInferenceRequired(arguments.size());
    size_t index = 0;
    auto isNeedInterLambda = [](ir::AstNode *arg) {
        if (arg->IsArrowFunctionExpression()) {
            ir::ScriptFunction *const lambda = arg->AsArrowFunctionExpression()->Function();
            return Checker::NeedTypeInference(lambda);
        }
        return false;
    };
    for (ir::Expression *arg : arguments) {
        if (arg->IsArrayExpression()) {
            if (arg->IsAnyChild(isNeedInterLambda)) {
                argTypeInferenceRequired[index] = true;
            }
        } else {
            argTypeInferenceRequired[index] = isNeedInterLambda(arg);
        }
        ++index;
    }
    return argTypeInferenceRequired;
}

static bool CheckLambdaInfer(Checker *checker, ir::AstNode *typeAnnotation,
                             ir::ArrowFunctionExpression *const arrowFuncExpr, Type *const subParameterType)
{
    if (typeAnnotation->IsTypeReference()) {
        typeAnnotation = util::Helpers::DerefTypeReference(typeAnnotation);
    }

    if (typeAnnotation->IsTSTypeParameter()) {
        return true;
    }

    if (!typeAnnotation->IsFunctionType()) {
        return false;
    }

    ir::ScriptFunction *const lambda = arrowFuncExpr->Function();
    auto calleeType = typeAnnotation->AsFunctionType();

    checker->InferTypesForLambda(lambda, calleeType, subParameterType->AsFunctionType()->ArrowSignature());

    return true;
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
static bool CheckLambdaTypeAnnotation(Checker *checker, ir::ParameterExpression *param,
                                      ir::ArrowFunctionExpression *const arrowFuncExpr, Type *const parameterType,
                                      TypeRelationFlag flags)
{
    ir::AstNode *typeAnnotation = param->Ident()->TypeAnnotation();
    if (typeAnnotation->IsTypeReference()) {
        typeAnnotation = util::Helpers::DerefTypeReference(typeAnnotation);
    }
    auto checkInvocable = [&arrowFuncExpr, &parameterType, checker](TypeRelationFlag functionFlags) {
        arrowFuncExpr->SetPreferredType(parameterType);
        Type *const argumentType = checker->Analyzer().CheckNode(arrowFuncExpr);

        checker::InvocationContext invocationCtx(checker->Relation(), arrowFuncExpr, argumentType, parameterType,
                                                 arrowFuncExpr->Start(), std::nullopt, functionFlags);
        return invocationCtx.IsInvocable();
    };

    //  process `single` type as usual.
    if (!typeAnnotation->IsUnionType()) {
        // #22952: infer optional parameter heuristics
        auto nonNullishParam = param->IsOptional() ? checker->GetNonNullishType(parameterType) : parameterType;
        ES2PANDA_ASSERT(nonNullishParam != nullptr);
        if (!nonNullishParam->IsFunctionType()) {
            checker->Analyzer().CheckNode(arrowFuncExpr);
            return true;
        }

        return CheckLambdaInfer(checker, typeAnnotation, arrowFuncExpr, nonNullishParam) && checkInvocable(flags);
    }

    // Preserve actual lambda types
    ir::ScriptFunction *const lambda = arrowFuncExpr->Function();
    std::vector<ir::TypeNode *> lambdaParamTypes {};
    for (auto *const lambdaParam : lambda->Params()) {
        lambdaParamTypes.emplace_back(lambdaParam->AsParameterExpression()->Ident()->TypeAnnotation());
    }
    auto *const lambdaReturnTypeAnnotation = lambda->ReturnTypeAnnotation();

    if (!parameterType->IsUnionType() ||
        parameterType->AsUnionType()->ConstituentTypes().size() != typeAnnotation->AsUnionType()->Types().size()) {
        Type *const argumentType = checker->Analyzer().CheckNode(arrowFuncExpr);
        return checker->Relation()->IsSupertypeOf(parameterType, argumentType);
    }

    const auto typeAnnsOfUnion = typeAnnotation->AsUnionType()->Types();
    const auto typeParamOfUnion = parameterType->AsUnionType()->ConstituentTypes();
    for (size_t ix = 0; ix < typeAnnsOfUnion.size(); ++ix) {
        auto *typeNode = typeAnnsOfUnion[ix];
        auto *paramNode = typeParamOfUnion[ix];

        if (CheckLambdaInfer(checker, typeNode, arrowFuncExpr, paramNode) && checkInvocable(flags)) {
            return true;
        }

        //  Restore inferring lambda types:
        for (std::size_t i = 0U; i < lambda->Params().size(); ++i) {
            if (lambdaParamTypes[i] == nullptr) {
                lambda->Params()[i]->AsParameterExpression()->Ident()->SetTsTypeAnnotation(nullptr);
            }
        }
        if (lambdaReturnTypeAnnotation == nullptr) {
            lambda->SetReturnTypeAnnotation(nullptr);
        }
    }

    return false;
}

static bool ResolveLambdaArgumentType(Checker *checker, Signature *signature, size_t paramPosition,
                                      std::pair<ir::Expression *, size_t> argumentInfo,
                                      TypeRelationFlag resolutionFlags)
{
    auto [argument, argumentPosition] = argumentInfo;
    if (!argument->IsArrowFunctionExpression()) {
        return true;
    }

    auto arrowFuncExpr = argument->AsArrowFunctionExpression();
    bool typeValid = true;
    ir::ScriptFunction *const lambda = arrowFuncExpr->Function();
    // Note: (Issue27688) if lambda is trailing lambda transferred, it must be in recheck.
    // its type was cleared before the check, so here we need recheck it.
    if (!checker->NeedTypeInference(lambda) && !lambda->IsTrailingLambda()) {
        return typeValid;
    }

    arrowFuncExpr->SetTsType(nullptr);
    arrowFuncExpr->SetPreferredType(nullptr);
    auto *const param =
        signature->GetSignatureInfo()->params[paramPosition]->Declaration()->Node()->AsParameterExpression();
    Type *const parameterType = signature->Params()[paramPosition]->TsType();

    bool rc = CheckLambdaTypeAnnotation(checker, param, arrowFuncExpr, parameterType, resolutionFlags);
    if (!rc) {
        Type *const argumentType = checker->Analyzer().CheckNode(arrowFuncExpr);
        checker->LogError(diagnostic::TYPE_MISMATCH_AT_IDX, {argumentType, parameterType, argumentPosition + 1},
                          arrowFuncExpr->Start());
        rc = false;
    } else if ((lambda->Signature() != nullptr) && !lambda->HasReturnStatement() && !lambda->HasThrowStatement()) {
        //  Need to check void return type here if there are no return statement(s) in the body.

        if (!AssignmentContext(
                 // CC-OFFNXT(G.FMT.06-CPP) project code style
                 checker->Relation(), checker->ProgramAllocNode<ir::Identifier>(checker->Allocator()),
                 checker->GlobalUndefinedType(), lambda->Signature()->ReturnType(), lambda->Start(), std::nullopt,
                 checker::TypeRelationFlag::DIRECT_RETURN)
                 .IsAssignable()) {  // CC-OFF(G.FMT.02-CPP) project code style
            checker->LogError(diagnostic::ARROW_TYPE_MISMATCH,
                              {checker->GlobalUndefinedType(), lambda->Signature()->ReturnType()},
                              lambda->Body()->Start());
            rc = false;
        }
    }

    typeValid &= rc;

    return typeValid;
}

static bool TypeInference(Checker *checker, Signature *signature, const ArenaVector<ir::Expression *> &arguments,
                          TypeRelationFlag inferenceFlags)
{
    bool typeConsistent = true;
    auto const argumentCount = arguments.size();
    auto const minArity = std::min(signature->ArgCount(), argumentCount);

    for (size_t idx = 0U; idx < minArity; ++idx) {
        auto const &argument = arguments[idx];

        if (idx == argumentCount - 1 && (inferenceFlags & TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA) != 0) {
            continue;
        }

        const bool valid = ResolveLambdaArgumentType(checker, signature, idx, {argument, idx}, inferenceFlags);
        typeConsistent &= valid;
    }

    return typeConsistent;
}

void Checker::LogSignatureMismatch(ArenaVector<Signature *> const &signatures,
                                   const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                                   std::string_view signatureKind)
{
    if (!arguments.empty() && !signatures.empty()) {
        std::string msg {};
        auto someSignature = signatures[0];

        if (someSignature->HasFunction()) {
            if (someSignature->Function()->IsConstructor()) {
                msg += util::Helpers::GetClassDefinition(someSignature->Function())->InternalName().Utf8();
            } else {
                msg += someSignature->Function()->Id()->Name().Utf8();
            }
        }

        msg += '(';

        for (std::size_t index = 0U; index < arguments.size(); ++index) {
            auto const &argument = arguments[index];
            Type const *const argumentType = Analyzer().CheckNode(argument);
            if (argumentType != nullptr && !ContainsTypeError(argumentType)) {
                msg += argumentType->ToString();
            } else {
                //  NOTE (DZ): extra cases for some specific nodes can be added here (as for
                //  'ArrowFunctionExpression')
                msg += argument->ToString();
            }

            if (index == arguments.size() - 1U) {
                msg += ')';
                LogError(diagnostic::NO_MATCHING_SIG, {signatureKind, msg.c_str()}, pos);
                return;
            }

            msg += ", ";
        }
    }

    LogError(diagnostic::NO_MATCHING_SIG_2, {signatureKind}, pos);
}

static bool IsLastParameterLambdaWithReceiver(Signature const *sig)
{
    auto const &params = sig->Function()->Params();

    return !params.empty() && (params.back()->AsParameterExpression()->TypeAnnotation() != nullptr) &&
           params.back()->AsParameterExpression()->TypeAnnotation()->IsFunctionType() &&
           params.back()->AsParameterExpression()->TypeAnnotation()->AsFunctionType()->IsExtensionFunction();
}

static bool TrailingLambdaTypeInference(Checker *checker, Signature *signature,
                                        const ArenaVector<ir::Expression *> &arguments)
{
    if (arguments.empty() || signature->GetSignatureInfo()->params.empty()) {
        return false;
    }
    ES2PANDA_ASSERT(arguments.back()->IsArrowFunctionExpression());
    const size_t lastParamPos = signature->GetSignatureInfo()->params.size() - 1;

    return ResolveLambdaArgumentType(checker, signature, lastParamPos, {arguments.back(), arguments.size() - 1},
                                     TypeRelationFlag::NONE);
}

static ArenaVector<ir::Expression *> ExtendArgumentsWithFakeLamda(Checker *checker, ir::CallExpression *callExpr);
static void TransformTraillingLambda(Checker *checker, ir::CallExpression *callExpr, Signature *sig);
static void EnsureValidCurlyBrace(Checker *checker, ir::CallExpression *callExpr);

Signature *Checker::ResolveConstructExpression(ObjectType *type, ir::NewClassInstanceExpression *expr)
{
    const ArenaVector<ir::Expression *> &arguments = expr->GetArguments();
    auto *var = type->GetProperty(this, compiler::Signatures::CONSTRUCTOR_NAME, PropertySearchFlags::SEARCH_STATIC_METHOD);
    Signature *sig = nullptr;
    if (var != nullptr && var->TsType()->IsFunctionType()) {
        sig = MatchOrderSignatures(var->TsType()->AsFunctionType()->CallSignatures(), arguments, expr,
                                   TypeRelationFlag::NONE, "construct");
    } else {
        sig = MatchOrderSignatures(type->ConstructSignatures(this), arguments, expr, TypeRelationFlag::NONE, "construct");
    }
    return sig;
}

// Note: this function is extracted to reduce the size of `BuildMethodSignature`
static bool CollectOverload(checker::Checker *checker, ir::MethodDefinition *method, FunctionType *funcType)
{
    std::vector<FunctionType *> overloads {};

    for (ir::MethodDefinition *const currentFunc : method->Overloads()) {
        currentFunc->Function()->Id()->SetVariable(currentFunc->Id()->Variable());
        checker->BuildFunctionSignature(currentFunc->Function(), method->IsConstructor());
        if (currentFunc->Function()->Signature() == nullptr) {
            auto *methodId = method->Id();
            ES2PANDA_ASSERT(methodId != nullptr);
            methodId->Variable()->SetTsType(checker->GlobalTypeError());
            return false;
        }

        auto *const overloadType = checker->BuildMethodType(currentFunc->Function());
        checker->CheckIdenticalOverloads(funcType, overloadType, currentFunc);

        if (currentFunc->TsType() == nullptr) {
            currentFunc->SetTsType(overloadType);
        }

        auto overloadSig = currentFunc->Function()->Signature();
        funcType->AddCallSignature(overloadSig);
        overloads.push_back(overloadType);
    }
    return true;
}

checker::Type *Checker::BuildMethodSignature(ir::MethodDefinition *method)
{
    if (method->TsType() != nullptr) {
        return method->TsType();
    }
    auto *methodId = method->Id();
    method->Function()->Id()->SetVariable(methodId->Variable());
    BuildFunctionSignature(method->Function(), method->IsConstructor());
    if (method->Function()->Signature() == nullptr) {
        return methodId->Variable()->SetTsType(GlobalTypeError());
    }
    auto *funcType = BuildMethodType(method->Function());
    if (!CollectOverload(this, method, funcType)) {
        return GlobalTypeError();
    }

    return methodId->Variable()->SetTsType(funcType);
}

static bool CheckRestParamOverload(Signature *funcSig, Signature *overloadSig, TypeRelation *relation)
{
    if (std::abs(static_cast<int32_t>(funcSig->ArgCount() - overloadSig->ArgCount())) != 1) {
        return true;
    }
    if (!relation->NoReturnTypeCheck() && !relation->IsIdenticalTo(funcSig->ReturnType(), overloadSig->ReturnType())) {
        return true;
    }

    for (size_t idx = 0; idx < std::min(funcSig->ArgCount(), overloadSig->ArgCount()); ++idx) {
        if (!relation->IsIdenticalTo(funcSig->Params()[idx]->TsType(), overloadSig->Params()[idx]->TsType())) {
            return true;
        }
    }

    auto isLastParamIdentical = [relation](Signature *withRest, Signature *withArray) {
        if (withArray->Params().empty()) {
            return false;
        }
        auto *lastParamType = withArray->Params().back()->TsType();
        bool isArray = lastParamType->IsArrayType() || lastParamType->IsResizableArrayType();
        return isArray && relation->IsIdenticalTo(lastParamType, withRest->RestVar()->TsType());
    };
    if ((funcSig->HasRestParameter() && isLastParamIdentical(funcSig, overloadSig)) ||
        (overloadSig->HasRestParameter() && isLastParamIdentical(overloadSig, funcSig))) {
        return false;  // NOLINT(readability-simplify-boolean-expr)
    }
    return true;
}

bool Checker::CheckIdenticalOverloads(FunctionType *func, FunctionType *overload,
                                      const ir::MethodDefinition *const currentFunc, bool omitSameAsm,
                                      TypeRelationFlag relationFlags)
{
    // Don't necessary to check overload for invalid functions
    if (func->Name().Is(ERROR_LITERAL)) {
        ES2PANDA_ASSERT(IsAnyError());
        return false;
    }

    SavedTypeRelationFlagsContext savedFlagsCtx(Relation(), relationFlags);

    auto *funcSig = func->CallSignatures()[0];
    auto *overloadSig = overload->CallSignatures()[0];
    Relation()->SignatureIsIdenticalTo(funcSig, overloadSig);
    if (Relation()->IsTrue() && funcSig->GetSignatureInfo()->restVar == overloadSig->GetSignatureInfo()->restVar) {
        LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {overload->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    if (funcSig->HasRestParameter() != overloadSig->HasRestParameter() &&
        !CheckRestParamOverload(funcSig, overloadSig, Relation())) {
        LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {overload->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    bool const returnTypeCheck = (relationFlags & TypeRelationFlag::NO_RETURN_TYPE_CHECK) ==
                                 static_cast<std::underlying_type_t<TypeRelationFlag>>(0U);
    if (!HasSameAssemblySignatures(func, overload, returnTypeCheck)) {
        return false;
    }

    if (!omitSameAsm) {
        LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {func->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    return true;
}

Signature *Checker::ComposeSignature(ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                                     varbinder::Variable *nameVar)
{
    auto *signature = CreateSignature(signatureInfo, returnType, func);
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return nullptr;
    }
    signature->SetOwner(Analyzer().State().ContainingClass());
    signature->SetOwnerVar(nameVar);

    const auto *returnTypeAnnotation = func->ReturnTypeAnnotation();
    if (returnTypeAnnotation == nullptr && func->HasReturnStatement()) {
        signature->AddSignatureFlag(SignatureFlags::NEED_RETURN_TYPE);
    }

    if (returnTypeAnnotation != nullptr && returnTypeAnnotation->IsTSThisType()) {
        // #22951: the original signature retains the arbitrary this type
        // (sometimes GLOBAL_CLASS_NAME). should be resolved woth proper `this` functions support
        signature->AddSignatureFlag(SignatureFlags::THIS_RETURN_TYPE);
    }

    if (signature->Owner() != nullptr && signature->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        signature->AddSignatureFlag(SignatureFlags::FINAL);
    }
    return signature;
}

Type *Checker::ComposeReturnType(ir::TypeNode *typeAnnotation, bool isAsync)
{
    if (typeAnnotation != nullptr) {
        return checker::TypeResolver(this).Resolve(typeAnnotation);
    }
    return isAsync ? CreatePromiseOf(GlobalUndefinedType()) : GlobalUndefinedType();
}

static varbinder::LocalVariable *SetupSignatureParameter(ir::ParameterExpression *param, Type *type)
{
    auto *const variable = param->Ident()->Variable();  // #23134
    if (variable == nullptr) {
        return nullptr;
    }
    param->Ident()->SetTsType(type);
    variable->SetTsType(type);
    return variable->AsLocalVariable();
}

// Should be moved to original ComposeSignatureInfo after AST fix
static bool AppendSignatureInfoParam(Checker *checker, SignatureInfo *sigInfo, ir::ParameterExpression *param)
{
    auto variable = SetupSignatureParameter(param, [checker, param]() {
        if (param->TypeAnnotation() != nullptr) {
            auto type = checker::TypeResolver(checker).Resolve(param->TypeAnnotation());
            return param->IsOptional() ? checker->CreateUnionType({type, checker->GlobalUndefinedType()}) : type;
        }
        if (param->Ident()->TsType() != nullptr) {
            return param->Ident()->TsType();
        }

        if (!param->Ident()->IsErrorPlaceHolder() && !checker->Analyzer().HasStatus(checker::CheckerStatus::IN_TYPE_INFER)) {
            checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {param->Ident()->Name()}, param->Start());
        }

        return checker->GlobalTypeError();
    }());
    if (variable == nullptr) {  // #23134
        return false;
    }
    if (param->IsRestParameter()) {
        return true;
    }

    sigInfo->params.push_back(variable);
    if (!param->IsOptional()) {
        ++sigInfo->minArgCount;
    }
    ERROR_SANITY_CHECK(checker,
                       !param->IsOptional() || param->Ident()->TsType()->IsTypeError() ||
                           checker->Relation()->IsSupertypeOf(param->Ident()->TsType(), checker->GlobalUndefinedType()),
                       return false);
    return true;
}

static void InitializeSignatureTypeParameters(Checker *checker, SignatureInfo *signatureInfo,
                                              ir::TSTypeParameterDeclaration *typeParams)
{
    if (typeParams == nullptr) {
        return;
    }

    auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(typeParams);
    ES2PANDA_ASSERT(signatureInfo != nullptr);
    signatureInfo->typeParams = std::move(typeParamTypes);
    if (ok) {
        ok = checker->PrecheckTypeParameterConstraintCycles(typeParams);
    }
    if (ok) {
        checker->AssignTypeParameterConstraints(typeParams);
    }
}

static bool AppendSignatureInfoParams(Checker *checker, SignatureInfo *signatureInfo,
                                      ArenaVector<ir::Expression *> const &params)
{
    for (auto *const paramExpr : params) {
        if (!paramExpr->IsParameterExpression()) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }

        auto *const param = paramExpr->AsParameterExpression();
        checker->CheckAnnotations(param);
        if (!AppendSignatureInfoParam(checker, signatureInfo, param)) {  // #23134
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }
    }

    return true;
}

static Type *ResolveRestParameterType(Checker *checker, ir::ParameterExpression *param)
{
    Type *paramType = nullptr;
    if (param->TypeAnnotation() != nullptr) {
        paramType = checker::TypeResolver(checker).Resolve(param->RestParameter()->TypeAnnotation());
    } else if (param->Ident()->TsType() != nullptr) {
        paramType = param->Ident()->TsType();
    }

    if (paramType == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());  // #23134
    } else if (paramType->IsTypeParameter()) {
        paramType = paramType->AsTypeParameter()->GetConstraintType();
    }

    return paramType;
}

static bool FinalizeRestParameter(Checker *checker, SignatureInfo *signatureInfo,
                                  ArenaVector<ir::Expression *> const &params)
{
    auto *const lastParam = params.empty() ? nullptr : params.back()->AsParameterExpression();
    if (lastParam == nullptr || !lastParam->IsRestParameter()) {
        return true;
    }

    Type *restParamType = ResolveRestParameterType(checker, lastParam);
    if (restParamType == nullptr) {
        return false;
    }

    ES2PANDA_ASSERT(restParamType != nullptr);
    if (!restParamType->IsAnyArrayOrTupleType()) {
        checker->LogError(diagnostic::ONLY_ARRAY_OR_TUPLE_FOR_REST, {}, lastParam->Start());
        restParamType = checker->GlobalTypeError();
    }

    signatureInfo->restVar = SetupSignatureParameter(lastParam, restParamType);
    ES2PANDA_ASSERT(signatureInfo->restVar != nullptr);

    size_t nOpt =
        std::count_if(signatureInfo->params.begin(), signatureInfo->params.end(), [](varbinder::LocalVariable *var) {
            return var->Declaration()->Node()->AsParameterExpression()->IsOptional();
        });
    if (signatureInfo->restVar->TsType()->IsTupleType()) {
        signatureInfo->minArgCount += nOpt;
    }

    return true;
}

SignatureInfo *Checker::ComposeSignatureInfo(ir::TSTypeParameterDeclaration *typeParams,
                                             ArenaVector<ir::Expression *> const &params)
{
    auto *const signatureInfo = CreateSignatureInfo();
    InitializeSignatureTypeParameters(this, signatureInfo, typeParams);

    if (!AppendSignatureInfoParams(this, signatureInfo, params)) {
        return nullptr;
    }

    if (!FinalizeRestParameter(this, signatureInfo, params)) {
        return nullptr;
    }

    return signatureInfo;
}

static void ValidateMainSignature(Checker *checker, ir::ScriptFunction *func)
{
    if (func->Params().size() >= 2U) {
        checker->LogError(diagnostic::MAIN_INVALID_ARG_COUNT, {}, func->Start());
        return;
    }

    if (func->Params().size() == 1) {
        auto const *const param = func->Params()[0]->AsParameterExpression();

        if (param->IsRestParameter()) {
            checker->LogError(diagnostic::MAIN_WITH_REST, {}, param->Start());
        }

        const auto paramType = param->Variable()->TsType();
        if (!paramType->IsArrayType() || !paramType->AsArrayType()->ElementType()->IsStringType()) {
            checker->LogError(diagnostic::MAIN_PARAM_NOT_ARR_OF_STRING, {}, param->Start());
        }
    }
}

void Checker::BuildFunctionSignature(ir::ScriptFunction *func, bool isConstructSig)
{
    ES2PANDA_ASSERT(func != nullptr);
    bool isArrow = func->IsArrow();
    // note(Ekko): For extenal function overload, need to not change ast tree, for arrow type, need perferred type.
    if (func->Signature() != nullptr && !isArrow) {
        return;
    }
    auto *nameVar = isArrow ? nullptr : func->Id()->Variable();
    auto funcName = nameVar == nullptr ? util::StringView() : nameVar->Name();

    if (func->IsConstructor() && func->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        LogError(diagnostic::INVALID_DECORATOR_CONSTRUCTOR, {}, func->Start());
        return;
    }

    if ((func->IsConstructor() || !func->HasAnyModifier(ir::ModifierFlags::STATIC)) && !func->IsArrow()) {
        if (!func->Scope()->ParamScope()->Params().empty()) {
            func->Scope()->ParamScope()->Params().front()->SetTsType(Analyzer().State().ContainingClass());
        }
    }
    auto *signatureInfo = ComposeSignatureInfo(func->TypeParams(), func->Params());

    Type *returnType = func->GetPreferredReturnType() != nullptr
                           ? func->GetPreferredReturnType()
                           : ComposeReturnType(func->ReturnTypeAnnotation(), func->IsAsyncFunc());

    auto *signature = ComposeSignature(func, signatureInfo, returnType, nameVar);
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return;
    }

    func->SetSignature(signature);

    if (isConstructSig) {
        signature->AddSignatureFlag(SignatureFlags::CONSTRUCT);
    } else {
        signature->AddSignatureFlag(SignatureFlags::CALL);
    }

    if (funcName.Is(compiler::Signatures::MAIN) &&
        func->Scope()->Name().Utf8().find(compiler::Signatures::GLOBAL_CLASS) != std::string::npos) {
        func->AddFlag(ir::ScriptFunctionFlags::ENTRY_POINT);
    }
    if (func->IsEntryPoint()) {
        ValidateMainSignature(this, func);
    }

    Binder()->BuildFunctionName(func);
}

checker::FunctionType *Checker::BuildMethodType(ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(!func->IsArrow());
    ES2PANDA_ASSERT(func != nullptr);
    auto *ident = func->Id();
    FunctionType *funcType = CreateMethodType(ident->Name(), {{func->Signature()}, Allocator()->Adapter()});
    funcType->SetVariable(ident->Variable());
    return funcType;
}

static bool IsOverridableIn(Signature *signature)
{
    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
        return false;
    }

    if (signature->HasSignatureFlag(SignatureFlags::PUBLIC)) {
        return true;
    }

    return signature->HasSignatureFlag(SignatureFlags::PROTECTED);
}

static bool IsMethodOverridesOther(Checker *checker, Signature *base, Signature *derived)
{
    if (derived->Function()->IsConstructor()) {
        return false;
    }

    if (base == derived) {
        return true;
    }

    if (derived->HasSignatureFlag(SignatureFlags::STATIC) != base->HasSignatureFlag(SignatureFlags::STATIC)) {
        return false;
    }

    if (IsOverridableIn(base)) {
        SavedTypeRelationFlagsContext savedFlagsCtx(checker->Relation(), TypeRelationFlag::NO_RETURN_TYPE_CHECK |
                                                                             TypeRelationFlag::OVERRIDING_CONTEXT);
        if (checker->Relation()->SignatureIsSupertypeOf(base, derived)) {
            if (derived->HasSignatureFlag(SignatureFlags::STATIC)) {
                return false;
            }

            derived->Function()->AddModifiers(ir::ModifierFlags::OVERRIDE);
            return true;
        }
    }

    return false;
}

enum class OverrideErrorCode {
    NO_ERROR,
    OVERRIDDEN_FINAL,
    INCOMPATIBLE_RETURN,
    INCOMPATIBLE_TYPEPARAM,
    OVERRIDDEN_WEAKER,
};

static OverrideErrorCode CheckOverride(Checker *checker, Signature *signature, Signature *other)
{
    if (other->HasSignatureFlag(SignatureFlags::STATIC)) {
        ES2PANDA_ASSERT(signature->HasSignatureFlag(SignatureFlags::STATIC));
        return OverrideErrorCode::NO_ERROR;
    }

    if (other->IsFinal()) {
        return OverrideErrorCode::OVERRIDDEN_FINAL;
    }
    if (signature->ProtectionFlag() > other->ProtectionFlag()) {
        return OverrideErrorCode::OVERRIDDEN_WEAKER;
    }

    // Return type substitutability is checked via the type relation system.
    // Any is handled correctly: it is only a subtype of itself.
    if (!checker->IsReturnTypeSubstitutable(signature, other)) {
        return OverrideErrorCode::INCOMPATIBLE_RETURN;
    }

    return OverrideErrorCode::NO_ERROR;
}

Signature *Checker::AdjustForTypeParameters(Signature *source, Signature *target)
{
    auto &sourceTypeParams = source->GetSignatureInfo()->typeParams;
    auto &targetTypeParams = target->GetSignatureInfo()->typeParams;
    if (sourceTypeParams.size() != targetTypeParams.size()) {
        return nullptr;
    }
    if (sourceTypeParams.empty()) {
        return target;
    }
    auto substitution = Substitution {};
    for (size_t ix = 0; ix < sourceTypeParams.size(); ix++) {
        if (!targetTypeParams[ix]->IsTypeParameter()) {
            continue;
        }
        EmplaceSubstituted(&substitution, targetTypeParams[ix]->AsTypeParameter(), sourceTypeParams[ix]);
    }
    return target->Substitute(Relation(), &substitution);
}

static void ReportOverrideError(Checker *checker, Signature *signature, Signature *overriddenSignature,
                                const OverrideErrorCode &errorCode)
{
    switch (errorCode) {
        case OverrideErrorCode::OVERRIDDEN_FINAL: {
            checker->LogError(diagnostic::CANNOT_OVERRIDE_OVERRIDDEN_FINAL,
                              {signature->Function()->Id()->Name(), signature->ReturnType(), signature->Owner(),
                               overriddenSignature->Function()->Id()->Name(), overriddenSignature->ReturnType(),
                               overriddenSignature->Owner()},
                              signature->Function()->Start());
            return;
        }
        case OverrideErrorCode::INCOMPATIBLE_RETURN: {
            if (overriddenSignature->Owner()->HasObjectFlag(ObjectFlags::INTERFACE)) {
                checker->LogError(diagnostic::CANNOT_IMPLEMENT_INCOMPATIBLE_RETURN,
                                  {signature->Function()->Id()->Name(), signature->ReturnType(), signature->Owner(),
                                   overriddenSignature->Function()->Id()->Name(), overriddenSignature->ReturnType(),
                                   overriddenSignature->Owner()},
                                  signature->Function()->Start());
                return;
            }
            checker->LogError(diagnostic::CANNOT_OVERRIDE_INCOMPATIBLE_RETURN,
                              {signature->Function()->Id()->Name(), signature->ReturnType(), signature->Owner(),
                               overriddenSignature->Function()->Id()->Name(), overriddenSignature->ReturnType(),
                               overriddenSignature->Owner()},
                              signature->Function()->Start());
            return;
        }
        case OverrideErrorCode::OVERRIDDEN_WEAKER: {
            checker->LogError(diagnostic::CANNOT_OVERRIDE_OVERRIDDEN_WEAKER,
                              {signature->Function()->Id()->Name(), signature->ReturnType(), signature->Owner(),
                               overriddenSignature->Function()->Id()->Name(), overriddenSignature->ReturnType(),
                               overriddenSignature->Owner()},
                              signature->Function()->Start());
            return;
        }
        case OverrideErrorCode::INCOMPATIBLE_TYPEPARAM: {
            checker->LogError(diagnostic::CANNOT_OVERRIDE_INCOMPATIBLE_TYPEPARAM,
                              {signature->Function()->Id()->Name(), signature->ReturnType(), signature->Owner(),
                               overriddenSignature->Function()->Id()->Name(), overriddenSignature->ReturnType(),
                               overriddenSignature->Owner()},
                              signature->Function()->Start());
            return;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

static bool CheckOverride(Checker *checker, Signature *signature, ObjectType *site)
{
    PropertySearchFlags flags =
        PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *target = site->GetProperty(checker, signature->Function()->Id()->Name(), flags);
    bool isOverridingAnySignature = false;

    if (target == nullptr || target->TsType() == nullptr || target->TsType()->IsTypeError()) {
        return isOverridingAnySignature;
    }

    for (auto *it : target->TsType()->AsFunctionType()->CallSignatures()) {
        bool typeParamError = false;
        if (!checker->Relation()->CheckTypeParameterConstraints(signature->TypeParams(), it->TypeParams())) {
            typeParamError = true;
        }

        auto *itSubst = checker->AdjustForTypeParameters(signature, it);

        if (itSubst == nullptr) {
            continue;
        }

        if (itSubst->HasSignatureFlag(SignatureFlags::ABSTRACT) || site->HasObjectFlag(ObjectFlags::INTERFACE)) {
            if ((itSubst->Function()->IsSetter() && !signature->Function()->IsSetter()) ||
                (itSubst->Function()->IsGetter() && !signature->Function()->IsGetter())) {
                continue;
            }
        }

        if (!IsMethodOverridesOther(checker, itSubst, signature)) {
            continue;
        }

        if (typeParamError) {
            ReportOverrideError(checker, signature, it, OverrideErrorCode::INCOMPATIBLE_TYPEPARAM);
            return false;
        }

        if (auto err = CheckOverride(checker, signature, itSubst); err != OverrideErrorCode::NO_ERROR) {
            ReportOverrideError(checker, signature, it, err);
            return false;
        }

        isOverridingAnySignature = true;
    }

    return isOverridingAnySignature;
}

static bool CheckInterfaceOverride(Checker *const checker, ObjectType *const interface, Signature *const signature)
{
    bool isOverriding = CheckOverride(checker, signature, interface);

    for (auto *const superInterface : interface->Interfaces()) {
        isOverriding |= CheckInterfaceOverride(checker, superInterface, signature);
    }

    return isOverriding;
}

static bool HasMultipleOverridesOfSameSuperInterfaceMethod(Checker *const checker, ObjectType *const interface,
                                                           Signature *const first, Signature *const second,
                                                           Signature **const conflictingSuperMethod)
{
    PropertySearchFlags const flags =
        PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *const target = interface->GetProperty(checker, first->Function()->Id()->Name(), flags);
    if (target == nullptr || target->TsType() == nullptr || target->TsType()->IsTypeError()) {
        for (auto *const superInterface : interface->Interfaces()) {
            if (HasMultipleOverridesOfSameSuperInterfaceMethod(checker, superInterface, first, second,
                                                               conflictingSuperMethod)) {
                return true;
            }
        }
        return false;
    }

    for (auto *const base : target->TsType()->AsFunctionType()->CallSignatures()) {
        auto *const firstSubst = checker->AdjustForTypeParameters(first, base);
        auto *const secondSubst = checker->AdjustForTypeParameters(second, base);
        if (firstSubst == nullptr || secondSubst == nullptr) {
            continue;
        }

        if (IsMethodOverridesOther(checker, firstSubst, first) &&
            IsMethodOverridesOther(checker, secondSubst, second)) {
            if (conflictingSuperMethod != nullptr) {
                *conflictingSuperMethod = base;
            }
            return true;
        }
    }

    for (auto *const superInterface : interface->Interfaces()) {
        if (HasMultipleOverridesOfSameSuperInterfaceMethod(checker, superInterface, first, second,
                                                           conflictingSuperMethod)) {
            return true;
        }
    }
    return false;
}

static bool ShouldSkipOverrideConflictCandidate(Signature *const current, Signature *const other)
{
    auto const currentPos = current->Function()->Start();
    auto const otherPos = other->Function()->Start();
    auto const sameProgram = currentPos.Program() == otherPos.Program();
    auto const hasPositionInfo = currentPos.line != 0 && otherPos.line != 0;
    if (sameProgram && hasPositionInfo) {
        return (currentPos.line < otherPos.line) ||
               (currentPos.line == otherPos.line && currentPos.index <= otherPos.index);
    }
    return other < current;
}

static Signature *FindConflictingSuperInterfaceMethod(Checker *const checker, ObjectType *const owner,
                                                      Signature *const signature, Signature *const other)
{
    Signature *conflictingSuperMethod = nullptr;
    for (auto *const superInterface : owner->Interfaces()) {
        if (HasMultipleOverridesOfSameSuperInterfaceMethod(checker, superInterface, signature, other,
                                                           &conflictingSuperMethod)) {
            return conflictingSuperMethod != nullptr ? conflictingSuperMethod : other;
        }
    }
    return nullptr;
}

static void ReportMultipleInterfaceOverrideConflict(Checker *const checker, Signature *const signature,
                                                    Signature *const other, Signature *const conflictingSuperMethod)
{
    checker->LogError(diagnostic::CONFLICTING_INTERFACE_OVERRIDE_OF_SAME_SUPER_METHOD,
                      {signature->Function()->Id()->Name(), signature, signature->Owner(), signature->Owner(),
                       other->Function()->Id()->Name(), other, other->Owner(),
                       conflictingSuperMethod->Function()->Id()->Name(), conflictingSuperMethod,
                       conflictingSuperMethod->Owner()},
                      signature->Function()->Start());
}

static bool CheckMultipleInterfaceOverrides(Checker *const checker, Signature *const signature)
{
    auto *const owner = signature->Owner();
    ES2PANDA_ASSERT(owner != nullptr);
    if (!owner->HasObjectFlag(ObjectFlags::INTERFACE) || owner->Interfaces().empty()) {
        return false;
    }

    PropertySearchFlags const flags =
        PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *const target = owner->GetProperty(checker, signature->Function()->Id()->Name(), flags);
    if (target == nullptr || target->TsType() == nullptr || target->TsType()->IsTypeError()) {
        return false;
    }

    for (auto *const other : target->TsType()->AsFunctionType()->CallSignatures()) {
        if (other == signature || other->Function()->HasAnyModifier(ir::ModifierFlags::STATIC) != signature->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
            continue;
        }
        // Report only on the second declaration.
        if (ShouldSkipOverrideConflictCandidate(signature, other)) {
            continue;
        }

        auto *const conflictingSuperMethod = FindConflictingSuperInterfaceMethod(checker, owner, signature, other);
        if (conflictingSuperMethod != nullptr) {
            ReportMultipleInterfaceOverrideConflict(checker, signature, other, conflictingSuperMethod);
            return true;
        }
    }

    return false;
}

void Checker::CheckOverride(Signature *signature)
{
    ES2PANDA_ASSERT(signature != nullptr);
    auto *owner = signature->Owner();
    ES2PANDA_ASSERT(owner != nullptr);
    bool isOverriding = false;

    if (!owner->HasObjectFlag(ObjectFlags::CLASS | ObjectFlags::INTERFACE)) {
        return;
    }

    if (CheckMultipleInterfaceOverrides(this, signature)) {
        return;
    }

    for (auto *const interface : owner->Interfaces()) {
        isOverriding |= CheckInterfaceOverride(this, interface, signature);
    }

    ObjectType *iter = owner->SuperType();
    while (iter != nullptr) {
        isOverriding |= checker::CheckOverride(this, signature, iter);

        for (auto *const interface : iter->Interfaces()) {
            isOverriding |= CheckInterfaceOverride(this, interface, signature);
        }

        iter = iter->SuperType();
    }
    lexer::SourcePosition ownerPos = signature->Owner()->GetDeclNode()->Start();
    lexer::SourcePosition signaturePos = signature->Function()->Start();
    lexer::SourcePosition pos = signaturePos.line == 0 && signaturePos.index == 0 ? ownerPos : signaturePos;
    if (!isOverriding && signature->Function()->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
        LogError(diagnostic::OVERRIDE_DOESNT_OVERRIDE,
                 {signature->Function()->Id()->Name(), signature, signature->Owner()}, pos);
    }
}

Signature *Checker::GetSignatureFromMethodDefinition(const ir::MethodDefinition *methodDef)
{
    if (methodDef->TsType()->IsTypeError()) {
        return nullptr;
    }
    ES2PANDA_ASSERT_POS(methodDef->TsType() && methodDef->TsType()->IsFunctionType(), methodDef->Start());
    for (auto *it : methodDef->TsType()->AsFunctionType()->CallSignatures()) {
        if (it->Function() == methodDef->Function()) {
            return it;
        }
    }

    return nullptr;
}

static bool NeedToVerifySignatureVisibility(Checker *checker, Signature *signature, const lexer::SourcePosition &pos)
{
    if (signature == nullptr) {
        checker->LogError(diagnostic::SIG_UNAVAILABLE, {}, pos);
        return false;
    }

    return (checker->Analyzer().State().Status() & CheckerStatus::IGNORE_VISIBILITY) == 0U &&
           (signature->HasSignatureFlag(SignatureFlags::PRIVATE) ||
            signature->HasSignatureFlag(SignatureFlags::PROTECTED));
}

void Checker::ValidateSignatureAccessibility(ObjectType *callee, Signature *signature, const lexer::SourcePosition &pos,
                                             const MaybeDiagnosticInfo &maybeErrorInfo)
{
    if (!NeedToVerifySignatureVisibility(this, signature, pos)) {
        return;
    }
    const auto *declNode = callee->GetDeclNode();
    auto *containingClass = Analyzer().State().ContainingClass();
    bool isContainingSignatureInherited = containingClass->IsSignatureInherited(signature);
    ES2PANDA_ASSERT(declNode && (declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration()));

    if (declNode->IsTSInterfaceDeclaration()) {
        if (containingClass == declNode->AsTSInterfaceDeclaration()->TsType() && isContainingSignatureInherited) {
            return;
        }
    }
    if (containingClass == declNode->AsClassDefinition()->TsType() && isContainingSignatureInherited) {
        return;
    }

    bool isSignatureInherited = callee->IsSignatureInherited(signature);
    const auto *currentOutermost = containingClass->OutermostClass();
    if (!signature->HasSignatureFlag(SignatureFlags::PRIVATE) &&
        ((signature->HasSignatureFlag(SignatureFlags::PROTECTED) &&
          // CC-OFFNXT(G.FMT.02-CPP) project code style
          (containingClass->IsDescendantOf(callee) || callee->IsDescendantOf(containingClass))) ||
         // CC-OFFNXT(G.FMT.02-CPP) project code style
         (currentOutermost != nullptr && currentOutermost == callee->OutermostClass())) &&
        isSignatureInherited) {
        return;
    }

    // Allow static methods to access private members through derived class instances
    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
        auto *signatureOwner = signature->Owner();
        if (signatureOwner == containingClass && callee->IsDescendantOf(containingClass)) {
            auto *containingSignature = Analyzer().State().ContainingSignature();
            if (containingSignature != nullptr && containingSignature->Function()->HasAnyModifier(ir::ModifierFlags::STATIC)) {
                return;
            }
        }
    }

    if (!maybeErrorInfo.has_value()) {
        LogError(diagnostic::SIG_INVISIBLE, {signature->Function()->Id()->Name(), signature}, pos);
        return;
    }
    const auto [diagnostic, diagnosticParams] = *maybeErrorInfo;
    LogError(diagnostic, diagnosticParams, pos);
}

bool Checker::IsReturnTypeSubstitutable(Signature *const s1, Signature *const s2)
{
    if (s2->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE)) {
        Analyzer().CheckNode(s2->Function()->Parent()->Parent());
    }
    auto *const r1 = s1->ReturnType();
    auto *const r2 = s2->ReturnType();

    // A method declaration d1 with return type R1 is return-type-substitutable for another method d2 with return
    // type R2 if any of the following is true:

    if (r1->IsNeverType()) {
        return true;
    }

    // - If R1 is a primitive type then R2 is identical to R1.
    if (r1->IsPrimitiveType() || r2->IsPrimitiveType()) {
        return Relation()->IsIdenticalTo(r2, r1);
    }

    auto const hasThisReturnType = [](Signature *s) {
        auto *retAnn = s->Function()->ReturnTypeAnnotation();
        return retAnn != nullptr && retAnn->IsTSThisType();
    };
    // - If S2 is a 'this' type(polymorphic) and S1 must be also 'this'
    // If the overridden method (s2) has a 'this' return type, then the overriding method (s1) must also have it.
    bool s1HasThisType = hasThisReturnType(s1);
    bool s2HasThisType = hasThisReturnType(s2);
    if (!s1HasThisType && s2HasThisType) {
        return false;
    }

    // - If R1 is a reference type then R1, adapted to the type parameters of d2 (link to generic methods), is a
    //   subtype of R2.
    ES2PANDA_ASSERT(IsReferenceType(r1));
    return Relation()->IsSupertypeOf(r2, r1);
}

std::string Checker::GetAsyncImplName(const util::StringView &name)
{
    std::string newName =
        util::NameMangler::CreateMangledNameByTypeAndName(util::NameMangler::ASYNC, name);
    return newName;
}

std::string Checker::GetAsyncImplName(ir::MethodDefinition *asyncMethod)
{
    ir::ScriptFunction *scriptFunc = asyncMethod->Function();
    CHECK_NOT_NULL(scriptFunc);
    ir::Identifier *asyncName = scriptFunc->Id();
    ES2PANDA_ASSERT_POS(asyncName != nullptr, asyncMethod->Start());
    return GetAsyncImplName(asyncName->Name());
}

ir::MethodDefinition *Checker::CreateMethod(const util::StringView &name, ir::ModifierFlags modifiers,
                                            ir::ScriptFunctionFlags flags, ArenaVector<ir::Expression *> &&params,
                                            varbinder::FunctionParamScope *paramScope, ir::TypeNode *returnType,
                                            ir::AstNode *body)
{
    auto *nameId = ProgramAllocNode<ir::Identifier>(name, Allocator());

    auto *scope = Allocator()->New<varbinder::FunctionScope>(Allocator(), paramScope);
    // clang-format off

    auto *const func = ProgramAllocNode<ir::ScriptFunction>(
        Allocator(), ir::ScriptFunction::ScriptFunctionData {
            // CC-OFFNXT(G.FMT.05-CPP) project codestyle clang format off
            body, ir::FunctionSignature(nullptr, std::move(params), returnType), flags, modifiers});
    // clang-format on
    ES2PANDA_ASSERT(func != nullptr);
    func->SetScope(scope);
    func->SetIdent(nameId);
    if (body != nullptr && body->IsBlockStatement()) {
        body->AsBlockStatement()->SetScope(scope);
    }
    ES2PANDA_ASSERT(scope != nullptr);
    scope->BindNode(func);
    paramScope->BindNode(func);
    scope->BindParamScope(paramScope);
    paramScope->BindFunctionScope(scope);

    if (!func->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        auto classDef = Binder()->GetScope()->AsClassScope()->Node()->AsClassDefinition();
        Binder()->AddFunctionThisParam(func);
        func->Scope()->Find(varbinder::Binder::MANDATORY_PARAM_THIS).variable->SetTsType(classDef->TsType());
    }

    auto *funcExpr = ProgramAllocNode<ir::FunctionExpression>(func);

    auto *nameClone = nameId->Clone(Allocator(), nullptr);

    auto *method = util::NodeAllocator::ForceSetParent<ir::MethodDefinition>(
        Allocator(), ir::MethodDefinitionKind::METHOD, nameClone, funcExpr, modifiers, Allocator(), false);

    return method;
}

varbinder::FunctionParamScope *Checker::CopyParams(
    const ArenaVector<ir::Expression *> &params, ArenaVector<ir::Expression *> &outParams,
    ArenaUnorderedMap<varbinder::Variable *, varbinder::Variable *> *paramVarMap)
{
    auto paramCtx = varbinder::LexicalScope<varbinder::FunctionParamScope>(Binder());

    for (auto *const it : params) {
        auto *const paramOld = it->AsParameterExpression();

        auto *typeOld = paramOld->Clone(Allocator(), paramOld->Parent());
        ES2PANDA_ASSERT(typeOld != nullptr);
        auto *const paramNew = typeOld->AsParameterExpression();

        varbinder::Variable *var = Binder()->AddParamDecl(paramNew);
        Type *paramType = paramOld->Variable()->TsType();
        var->SetTsType(paramType);
        var->SetScope(paramCtx.GetScope());

        paramNew->SetVariable(var);
        paramNew->SetTsType(paramType);

        if (auto *newTypeAnno = paramNew->TypeAnnotation(); newTypeAnno != nullptr) {
            newTypeAnno->SetTsType(paramOld->TypeAnnotation()->TsType());
            compiler::ScopesInitPhase::RunExternalNode(newTypeAnno, Binder());
        }

        if (paramVarMap != nullptr) {
            paramVarMap->insert({paramOld->Ident()->Variable(), var});
        }
        outParams.emplace_back(paramNew);
    }

    return paramCtx.GetScope();
}

void Checker::ReplaceScope(ir::AstNode *root, ir::AstNode *oldNode, varbinder::Scope *newScope)
{
    if (root == nullptr) {
        return;
    }

    root->Iterate([this, oldNode, newScope](ir::AstNode *child) {
        auto *scope = NodeScope(child);
        if (scope != nullptr) {
            while (scope->Parent() != nullptr && scope->Parent()->Node() != oldNode) {
                scope = scope->Parent();
            }
            scope->SetParent(newScope);
        } else {
            ReplaceScope(child, oldNode, newScope);
        }
    });
}

static void MoveTrailingBlockToEnclosingBlockStatement(ir::CallExpression *callExpr)
{
    if (callExpr == nullptr) {
        return;
    }

    ir::AstNode *parent = callExpr->Parent();
    ir::AstNode *current = callExpr;
    while (parent != nullptr) {
        if (!parent->IsBlockStatement()) {
            current = parent;
            parent = parent->Parent();
        } else {
            // Collect trailing block, insert it only when block statements traversal ends to avoid order mismatch.
            parent->AsBlockStatement()->AddTrailingBlock(current, callExpr->TrailingBlock());
            callExpr->TrailingBlock()->SetParent(parent);
            callExpr->SetTrailingBlock(nullptr);
            break;
        }
    }
}

static ir::ScriptFunction *CreateLambdaFunction(Checker *checker, ir::BlockStatement *trailingBlock, Signature *sig)
{
    auto *funcParamScope = varbinder::LexicalScope<varbinder::FunctionParamScope>(checker->Binder()).GetScope();
    auto paramCtx =
        varbinder::LexicalScope<varbinder::FunctionParamScope>::Enter(checker->Binder(), funcParamScope, false);

    auto funcCtx = varbinder::LexicalScope<varbinder::FunctionScope>(checker->Binder());
    auto *funcScope = funcCtx.GetScope();
    funcScope->BindParamScope(funcParamScope);
    funcParamScope->BindFunctionScope(funcScope);
    funcParamScope->SetParent(trailingBlock->Scope()->Parent());

    for (auto [_, var] : trailingBlock->Scope()->Bindings()) {
        (void)_;
        if (var->GetScope() == trailingBlock->Scope()) {
            var->SetScope(funcScope);
            funcScope->InsertBinding(var->Name(), var);
        }
    }

    ArenaVector<ir::Expression *> params(checker->Allocator()->Adapter());
    ir::ScriptFunctionFlags flags = ir::ScriptFunctionFlags::ARROW;
    bool trailingLambdaHasReceiver = false;
    if (IsLastParameterLambdaWithReceiver(sig)) {
        auto *actualLambdaType =
            sig->Function()->Params().back()->AsParameterExpression()->TypeAnnotation()->AsFunctionType();

        auto *receiverOfTrailingBlock =
            actualLambdaType->Params()[0]->Clone(checker->Allocator(), nullptr)->AsExpression();
        auto *receiverVar = receiverOfTrailingBlock->AsParameterExpression()->Ident()->Variable();
        auto *receiverVarClone =
            checker->Allocator()->New<varbinder::LocalVariable>(receiverVar->Declaration(), receiverVar->Flags());
        receiverVarClone->SetTsType(receiverVar->TsType());
        receiverVarClone->SetScope(funcParamScope);
        funcScope->InsertBinding(receiverVarClone->Name(), receiverVarClone);
        receiverOfTrailingBlock->AsParameterExpression()->Ident()->SetVariable(receiverVarClone);
        params.emplace_back(receiverOfTrailingBlock);
        trailingLambdaHasReceiver = true;
    }

    auto *funcNode = checker->ProgramAllocNode<ir::ScriptFunction>(
        checker->Allocator(),
        ir::ScriptFunction::ScriptFunctionData {
            trailingBlock, ir::FunctionSignature(nullptr, std::move(params), nullptr, trailingLambdaHasReceiver),
            flags});
    funcNode->SetScope(funcScope);
    funcScope->BindNode(funcNode);
    funcParamScope->BindNode(funcNode);

    trailingBlock->SetScope(funcScope);

    return funcNode;
}

static void TransformTraillingLambda(Checker *checker, ir::CallExpression *callExpr, Signature *sig)
{
    auto *trailingBlock = callExpr->TrailingBlock();
    ES2PANDA_ASSERT(trailingBlock != nullptr);

    auto *funcNode = CreateLambdaFunction(checker, trailingBlock, sig);
    funcNode->AddFlag(ir::ScriptFunctionFlags::TRAILING_LAMBDA);
    checker->ReplaceScope(funcNode->Body(), trailingBlock, funcNode->Scope());
    callExpr->SetTrailingBlock(nullptr);

    auto *arrowFuncNode = checker->ProgramAllocNode<ir::ArrowFunctionExpression>(funcNode, checker->Allocator());
    arrowFuncNode->SetRange(trailingBlock->Range());
    arrowFuncNode->SetParent(callExpr);
    // Add the undefined parameter before the trailinglambda parameter if need.
    auto missingArgs = sig->Params().size() - callExpr->Arguments().size();
    for (size_t i = 0; i < missingArgs - 1; ++i) {
        auto undefArg = checker->Allocator()->New<ir::UndefinedLiteral>();
        ES2PANDA_ASSERT(undefArg != nullptr);
        undefArg->SetTsType(checker->GlobalUndefinedType());
        callExpr->Arguments().push_back(undefArg);
        undefArg->SetParent(callExpr);
    }
    callExpr->Arguments().push_back(arrowFuncNode);
}

static ArenaVector<ir::Expression *> ExtendArgumentsWithFakeLamda(Checker *checker, ir::CallExpression *callExpr)
{
    auto funcCtx = varbinder::LexicalScope<varbinder::FunctionScope>(checker->Binder());
    auto *funcScope = funcCtx.GetScope();
    ArenaVector<ir::Expression *> params(checker->Allocator()->Adapter());

    ArenaVector<ir::Statement *> statements(checker->Allocator()->Adapter());
    auto *body = checker->ProgramAllocNode<ir::BlockStatement>(checker->Allocator(), std::move(statements));
    ES2PANDA_ASSERT(body != nullptr);
    body->SetScope(funcScope);

    auto *funcNode = checker->ProgramAllocNode<ir::ScriptFunction>(
        checker->Allocator(),
        ir::ScriptFunction::ScriptFunctionData {body, ir::FunctionSignature(nullptr, std::move(params), nullptr),
                                                ir::ScriptFunctionFlags::ARROW});
    ES2PANDA_ASSERT(funcNode != nullptr);
    funcNode->SetScope(funcScope);
    funcScope->BindNode(funcNode);

    auto *arrowFuncNode = checker->ProgramAllocNode<ir::ArrowFunctionExpression>(funcNode, checker->Allocator());
    ES2PANDA_ASSERT(arrowFuncNode != nullptr);
    arrowFuncNode->SetParent(callExpr);

    ArenaVector<ir::Expression *> fakeArguments = callExpr->Arguments();
    fakeArguments.push_back(arrowFuncNode);
    return fakeArguments;
}

static void EnsureValidCurlyBrace(Checker *checker, ir::CallExpression *callExpr)
{
    if (callExpr->TrailingBlock() == nullptr) {
        return;
    }

    if (callExpr->IsTrailingBlockInNewLine()) {
        MoveTrailingBlockToEnclosingBlockStatement(callExpr);
        return;
    }

    checker->LogError(diagnostic::NO_SUCH_SIG_WITH_TRAILING_LAMBDA, {}, callExpr->Start());
}

ObjectType *Checker::GetCachedFunctionalInterface(ir::FunctionType *type)
{
    auto hash = GetHashFromFunctionType(type);
    auto it = Queries().functionalInterfaceCache_.find(hash);
    if (it == Queries().functionalInterfaceCache_.cend()) {
        return nullptr;
    }
    return it->second;
}

void Checker::CacheFunctionalInterface(ir::FunctionType *type, ObjectType *ifaceType)
{
    auto hash = GetHashFromFunctionType(type);
    ES2PANDA_ASSERT(Queries().functionalInterfaceCache_.find(hash) == Queries().functionalInterfaceCache_.cend());
    Queries().functionalInterfaceCache_.emplace(hash, ifaceType);
}

void Checker::CollectReturnStatements(ir::AstNode *parent)  // NOTE: remove with #28178
{
    parent->Iterate([this](ir::AstNode *childNode) -> void {
        if (childNode->IsScriptFunction()) {
            return;
        }

        auto scope = Scope();
        if (childNode->IsBlockStatement()) {
            scope = childNode->AsBlockStatement()->Scope();
        }
        checker::ScopeContext scopeCtx(this, scope);

        if (childNode->IsReturnStatement()) {
            ir::ReturnStatement *returnStmt = childNode->AsReturnStatement();
            Analyzer().CheckNode(returnStmt);
        }

        CollectReturnStatements(childNode);
    });
}

std::vector<ConstraintCheckRecord> &Checker::PendingConstraintCheckRecords()
{
    return root_.pendingConstraintCheckRecords_;
}

size_t &Checker::ConstraintCheckScopesCount()
{
    return root_.constraintCheckScopesCount_;
}

bool Checker::HasSameAssemblySignature(Signature const *const sig1, Signature const *const sig2,
                                       bool returnTypeCheck) noexcept
{
    if (returnTypeCheck) {
        if (sig1->ReturnType()->ToAssemblerTypeWithRank() != sig2->ReturnType()->ToAssemblerTypeWithRank()) {
            return false;
        }
    }

    if (sig1->ArgCount() != sig2->ArgCount()) {
        return false;
    }

    for (size_t ix = 0U; ix < sig1->Params().size(); ++ix) {
        if (sig1->Params()[ix]->TsType()->ToAssemblerTypeWithRank() !=
            sig2->Params()[ix]->TsType()->ToAssemblerTypeWithRank()) {
            return false;
        }
    }

    auto *rv1 = sig1->RestVar();
    auto *rv2 = sig2->RestVar();
    if (rv1 == nullptr && rv2 == nullptr) {
        return true;
    }
    if (rv1 == nullptr || rv2 == nullptr) {  // exactly one of them is null
        return false;
    }

    return (rv1->TsType()->ToAssemblerTypeWithRank() == rv2->TsType()->ToAssemblerTypeWithRank());
}

bool Checker::HasSameAssemblySignatures(FunctionType const *const func1, FunctionType const *const func2,
                                        bool returnTypeCheck) noexcept
{
    for (auto const *sig1 : func1->CallSignatures()) {
        for (auto const *sig2 : func2->CallSignatures()) {
            if (HasSameAssemblySignature(sig1, sig2, returnTypeCheck)) {
                return true;
            }
        }
    }
    return false;
}

static Signature *ResolveTrailingLambda(Checker *checker, ArenaVector<Signature *> &signatures,
                                        ir::CallExpression *callExpr);

Signature *Checker::FirstMatchSignatures(ArenaVector<Signature *> &signatures, ir::CallExpression *expr)
{
    auto typeRelationFlag =
        IsOverloadDeclaration(expr->Callee()) ? TypeRelationFlag::OVERLOADING_CONTEXT : TypeRelationFlag::NONE;

    if (expr->TrailingBlock() == nullptr) {
        auto *signature = MatchOrderSignatures(signatures, expr->Arguments(), expr, typeRelationFlag);
        if (signature == nullptr) {
            return nullptr;
        }
        UpdateDeclarationFromSignature(this, expr, signature);
        return signature;
    }

    return ResolveTrailingLambda(this, signatures, expr);
}

static void CleanArgumentsInformation(const ArenaVector<ir::Expression *> &arguments)
{
    if (arguments.empty()) {
        return;
    }
    for (auto *argument : arguments) {
        argument->CleanCheckInformation();
    }
}

static void LogOverloadMismatch(Checker *checker, util::StringView callName,
                                const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                                std::string_view signatureKind);

static Signature *ValidateOrderSignature(
    Checker *checker, std::tuple<Signature *, const ir::TSTypeParameterInstantiation *, TypeRelationFlag, bool> info,
    const ArenaVector<ir::Expression *> &arguments, const lexer::SourceRange &range,
    const std::vector<bool> &argTypeInferenceRequired);

static util::StringView GetInvocationTargetName(const ir::Expression *expr)
{
    if (expr->IsCallExpression() && expr->AsCallExpression()->Callee()->TsType() == nullptr) {
        auto callee = expr->AsCallExpression()->Callee();
        if (callee->IsMemberExpression()) {
            auto prop = callee->AsMemberExpression()->Property();
            ES2PANDA_ASSERT(prop->IsIdentifier());
            return prop->AsIdentifier()->Name();
        }
        return util::StringView("");
    }
    if (expr->IsCallExpression() && expr->AsCallExpression()->Callee()->TsType()->IsFunctionType() &&
        !expr->AsCallExpression()->Callee()->TsType()->IsArrowType()) {
        return expr->AsCallExpression()->Callee()->TsType()->AsFunctionType()->Name();
    }
    if (expr->IsNewClassInstanceExpression() && expr->AsNewClassInstanceExpression()->TsType()->IsObjectType()) {
        return expr->AsNewClassInstanceExpression()->TsType()->AsObjectType()->AssemblerName();
    }
    return util::StringView("");
}

Signature *Checker::MatchOrderSignatures(ArenaVector<Signature *> &signatures,
                                         const ArenaVector<ir::Expression *> &arguments, const ir::Expression *expr,
                                         TypeRelationFlag validateFlags, std::string_view signatureKind)
{
    Signature *notVisibleSignature = nullptr;
    std::vector<bool> argTypeInferenceRequired = FindTypeInferenceArguments(arguments);

    const ir::TSTypeParameterInstantiation *typeArguments =
        expr->IsCallExpression() ? expr->AsCallExpression()->TypeParams() : nullptr;

    const lexer::SourcePosition &pos = expr->Start();
    auto const signaturesNumber = signatures.size();

    for (std::size_t i = 0U; i < signaturesNumber;) {
        auto *sig = signatures[i];
        bool const reportErrorsWhileChecking = signaturesNumber == ++i;

        if (notVisibleSignature != nullptr && !IsSignatureAccessible(sig, Analyzer().State().ContainingClass(), Relation())) {
            continue;
        }
        auto *concreteSig =

            ValidateOrderSignature(this, std::make_tuple(sig, typeArguments, validateFlags, reportErrorsWhileChecking),
                                   arguments, expr->Range(), argTypeInferenceRequired);
        if (concreteSig == nullptr) {
            if (!reportErrorsWhileChecking) {
                CleanArgumentsInformation(arguments);
            }
            continue;
        }
        if (notVisibleSignature == nullptr && !IsSignatureAccessible(sig, Analyzer().State().ContainingClass(), Relation())) {
            if (!reportErrorsWhileChecking) {
                CleanArgumentsInformation(arguments);
            }
            notVisibleSignature = concreteSig;
        } else {
            return concreteSig;
        }
    };

    if (notVisibleSignature != nullptr) {
        LogError(diagnostic::SIG_INVISIBLE, {notVisibleSignature->Function()->Id()->Name(), notVisibleSignature}, pos);
    }

    if (!signatureKind.empty()) {
        util::StringView name = GetInvocationTargetName(expr);
        if (!name.Empty()) {
            LogOverloadMismatch(this, name, arguments, pos, signatureKind);
        } else {
            LogSignatureMismatch(signatures, arguments, pos, signatureKind);
        }
    }

    return nullptr;
}

static bool ValidateOrderSignatureRequiredParams(Checker *checker, Signature *substitutedSig,
                                                 const ArenaVector<ir::Expression *> &arguments, TypeRelationFlag flags,
                                                 const std::vector<bool> &argTypeInferenceRequired);

static Signature *ValidateOrderSignature(
    Checker *checker, std::tuple<Signature *, const ir::TSTypeParameterInstantiation *, TypeRelationFlag, bool> info,
    const ArenaVector<ir::Expression *> &arguments, const lexer::SourceRange &range,
    const std::vector<bool> &argTypeInferenceRequired)
{
    auto [baseSignature, typeArguments, flags, reportErrors] = info;

    // When considering overload variants, if the current signature is not matched, do not log TypeError
    InferMatchContext signatureMatchContext(checker, util::DiagnosticType::SEMANTIC, range, reportErrors);

    Signature *const signature = MaybeSubstituteTypeParameters(checker, info, arguments, range.start);
    if (signature == nullptr) {
        return nullptr;
    }

    size_t const argCount = arguments.size();
    auto const hasRestParameter = signature->RestVar() != nullptr;

    if (!ValidateRestParameter(checker, signature, arguments, range.start, flags)) {
        return nullptr;
    }

    auto count = std::min(signature->ArgCount(), argCount);
    // Check all required formal parameter(s) first

    if (!ValidateOrderSignatureRequiredParams(checker, signature, arguments, flags, argTypeInferenceRequired) ||
        !signatureMatchContext.ValidMatchStatus()) {
        return nullptr;
    }

    // Check rest parameter(s) if any exists
    if (!hasRestParameter || (count >= argCount && !signature->RestVar()->TsType()->IsTupleType())) {
        return signature;
    }
    if (!ValidateSignatureRestParams(checker, signature, arguments, flags) ||
        !signatureMatchContext.ValidMatchStatus()) {
        return nullptr;
    }

    return signature;
}

static bool SetPreferredTypeBeforeValidate(Checker *checker, ir::Expression *argument, Type *paramType,
                                           TypeRelationFlag flags, bool isRestParam)
{
    if (argument->IsObjectExpression()) {
        argument->AsObjectExpression()->SetPreferredType(paramType);
    }

    if (argument->IsMemberExpression()) {
        checker->SetArrayPreferredTypeForNestedMemberExpressions(argument->AsMemberExpression(), paramType);
    } else if (argument->IsSpreadElement() && !isRestParam) {
        checker->LogError(diagnostic::SPREAD_ONTO_SINGLE_PARAM, {}, argument->Start());
        return false;
    } else if (argument->IsNumberLiteral()) {
        InferTypeForNumberLiteral(checker, argument->AsNumberLiteral(), paramType);
    }

    if (argument->IsArrayExpression()) {
        argument->AsArrayExpression()->SetPreferredTypeBasedOnFuncParam(checker, paramType, flags);
    }

    if (argument->IsNewArrayInstanceExpression()) {
        argument->AsNewArrayInstanceExpression()->SetPreferredTypeBasedOnFuncParam(checker, paramType, flags);
    }

    if (argument->IsNewMultiDimArrayInstanceExpression()) {
        argument->AsNewMultiDimArrayInstanceExpression()->SetPreferredTypeBasedOnFuncParam(checker, paramType, flags);
    }

    return true;
}

static bool ValidateOrderSignatureInvocationContext(Checker *checker, Signature *substitutedSig,
                                                    ir::Expression *argument, std::size_t index,
                                                    TypeRelationFlag flags);

static bool ValidateTypeInferenceRequiredArgument(Checker *checker, Signature *substitutedSig,
                                                  const ArenaVector<ir::Expression *> &arguments,
                                                  const std::tuple<ir::Expression *, Type *, ir::AstNode *> &argInfo,
                                                  TypeRelationFlag flags)
{
    auto [argument, paramType, targetParm] = argInfo;

    if (argument->IsArrowFunctionExpression()) {
        // Note: If the signatures are from lambdas, then they have no `Function`.
        ir::ScriptFunction *const lambda = argument->AsArrowFunctionExpression()->Function();
        ERROR_SANITY_CHECK(checker, targetParm->IsParameterExpression(), return false);
        return CheckLambdaAssignable(checker, targetParm->AsParameterExpression(), paramType, lambda) &&
               TypeInference(checker, substitutedSig, arguments, flags);
    }

    if (!argument->IsArrayExpression() || !ContainsTypeError(paramType)) {
        return true;
    }

    checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {targetParm->AsParameterExpression()->Ident()->Name()},
                      argument->Start());
    return false;
}

static bool ValidateOrderSignatureRequiredParams(Checker *checker, Signature *substitutedSig,
                                                 const ArenaVector<ir::Expression *> &arguments, TypeRelationFlag flags,
                                                 const std::vector<bool> &argTypeInferenceRequired)
{
    auto commonArity = std::min(arguments.size(), substitutedSig->ArgCount());
    if ((flags & TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA) != 0) {
        if (commonArity == 0) {
            ES2PANDA_ASSERT(substitutedSig->GetSignatureInfo()->params.empty());
            return false;
        }
        commonArity = commonArity - 1;
    }
    for (size_t index = 0; index < commonArity; ++index) {
        auto &argument = arguments[index];
        auto const paramType = checker->GetNonNullishType(substitutedSig->Params()[index]->TsType());
        if (!SetPreferredTypeBeforeValidate(checker, argument, paramType, flags)) {
            return false;
        }

        auto *targetParm = substitutedSig->GetSignatureInfo()->params[index]->Declaration()->Node();
        if (argTypeInferenceRequired[index] &&
            !ValidateTypeInferenceRequiredArgument(checker, substitutedSig, arguments,
                                                   std::make_tuple(argument, paramType, targetParm), flags)) {
            return false;
        }

        if (argument->IsIdentifier() && IsInvalidArgumentAsIdentifier(checker->Scope(), argument->AsIdentifier())) {
            checker->LogError(diagnostic::ARG_IS_CLASS_ID, {}, argument->Start());
            return false;
        }

        if (!ValidateOrderSignatureInvocationContext(checker, substitutedSig, argument, index, flags)) {
            return false;
        }
    }

    return CheckArrowFunctionParamIfNeeded(checker, substitutedSig, arguments, flags);
}

static bool ValidateOrderSignatureInvocationContext(Checker *checker, Signature *substitutedSig,
                                                    ir::Expression *argument, std::size_t index, TypeRelationFlag flags)
{
    Type *targetType = substitutedSig->Params()[index]->TsType();

    Type *argumentType = checker->Analyzer().CheckNode(argument);

    if ((flags & TypeRelationFlag::OVERLOADING_CONTEXT) == 0) {
        InferMatchContext sctx {checker, util::DiagnosticType::SEMANTIC, argument->Range(), false};
        if (!CheckOptionalLambdaFunction(checker, argument, substitutedSig, index)) {
            return false;
        }
    }

    auto const invocationCtx =
        checker::InvocationContext(checker->Relation(), argument, argumentType, targetType, argument->Start(),
                                   {{diagnostic::TYPE_MISMATCH_AT_IDX, {argumentType, targetType, index + 1}}}, flags);

    return invocationCtx.IsInvocable();
}

static Signature *ResolvePotentialTrailingLambda(Checker *checker, ir::CallExpression *callExpr,
                                                 ArenaVector<Signature *> const &signatures,
                                                 ArenaVector<ir::Expression *> &arguments);

static Signature *ResolveTrailingLambda(Checker *checker, ArenaVector<Signature *> &signatures,
                                        ir::CallExpression *callExpr)
{
    auto arguments = ExtendArgumentsWithFakeLamda(checker, callExpr);

    auto sig = ResolvePotentialTrailingLambda(checker, callExpr, signatures, arguments);
    if (sig != nullptr) {
        TransformTraillingLambda(checker, callExpr, sig);

        TrailingLambdaTypeInference(checker, sig, callExpr->Arguments());
        UpdateDeclarationFromSignature(checker, callExpr, sig);
        callExpr->SetIsTrailingCall(true);
        return sig;
    }

    sig = checker->MatchOrderSignatures(signatures, callExpr->Arguments(), callExpr, TypeRelationFlag::NONE);
    if (sig != nullptr) {
        EnsureValidCurlyBrace(checker, callExpr);
    }

    UpdateDeclarationFromSignature(checker, callExpr, sig);
    return sig;
}

static Signature *ResolvePotentialTrailingLambda(Checker *checker, ir::CallExpression *callExpr,
                                                 ArenaVector<Signature *> const &signatures,
                                                 ArenaVector<ir::Expression *> &arguments)
{
    auto *trailingLambda = arguments.back()->AsArrowFunctionExpression();
    ArenaVector<Signature *> normalSig(checker->Allocator()->Adapter());
    ArenaVector<Signature *> sigContainLambdaWithReceiverAsParam(checker->Allocator()->Adapter());
    for (auto sig : signatures) {
        if (!sig->HasFunction()) {
            continue;
        }
        if (!IsLastParameterLambdaWithReceiver(sig)) {
            normalSig.emplace_back(sig);
            continue;
        }

        auto *candidateFunctionType =
            sig->Function()->Params().back()->AsParameterExpression()->TypeAnnotation()->AsFunctionType();
        auto *currentReceiver = candidateFunctionType->Params()[0];
        trailingLambda->Function()->EmplaceParams(currentReceiver);
        sigContainLambdaWithReceiverAsParam.emplace_back(sig);

        InferMatchContext sctx {checker, util::DiagnosticType::SEMANTIC, callExpr->Range(), false};

        auto signature =

            checker->MatchOrderSignatures(sigContainLambdaWithReceiverAsParam, arguments, callExpr,
                                          TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA);
        if (signature != nullptr && sctx.ValidMatchStatus()) {
            return signature;
        }
        sigContainLambdaWithReceiverAsParam.clear();
        trailingLambda->Function()->ClearParams();
    }

    InferMatchContext sctx {checker, util::DiagnosticType::SEMANTIC, callExpr->Range(), false};

    auto signature =
        checker->MatchOrderSignatures(normalSig, arguments, callExpr, TypeRelationFlag::NO_CHECK_TRAILING_LAMBDA);
    if (!sctx.ValidMatchStatus()) {
        return nullptr;
    }
    return signature;
}

std::optional<Substitution> Checker::CheckTypeParamsAndBuildSubstitutionIfValid(
    Signature *signature, const ArenaVector<ir::TypeNode *> &params, const lexer::SourcePosition &pos)
{
    return BuildExplicitSubstitutionForArguments(this, signature, params, pos);
}

static void LogOverloadMismatch(Checker *checker, util::StringView callName,
                                const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                                std::string_view signatureKind)
{
    std::string msg = callName.Mutf8();
    msg += '(';

    for (std::size_t index = 0U; index < arguments.size(); ++index) {
        auto const &argument = arguments[index];
        Type const *const argumentType = checker->Analyzer().CheckNode(argument);
        if (argumentType != nullptr && !ContainsTypeError(argumentType)) {
            msg += argumentType->ToString();
        } else {
            //  NOTE (DZ): extra cases for some specific nodes can be added here (as for 'ArrowFunctionExpression')
            msg += argument->ToString();
        }

        if (index != arguments.size() - 1U) {
            msg += ", ";
        }
    }
    msg += ')';
    checker->LogError(diagnostic::NO_MATCHING_SIG, {signatureKind, msg.c_str()}, pos);
}

}  // namespace ark::es2panda::checker
