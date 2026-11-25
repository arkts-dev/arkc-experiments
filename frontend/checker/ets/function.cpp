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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/type.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/catchClause.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/functionType.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/forInStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/whileStatement.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/token/sourceLocation.h"
#include "parser/program/program.h"
#include "util/helpers.h"
#include "util/nameMangler.h"
#include "util/ustring.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <cstddef>
#include <cstdlib>
#include <iterator>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <tuple>
#include <unordered_map>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static bool HasSameAssemblySignatures(Checker *checker, MethodType const *const func1, MethodType const *const func2,
                                      bool returnTypeCheck) noexcept;

static bool InferTypeArguments(Checker *checker, const ArenaVector<Type *> &typeParams, Type *paramType,
                               Type *argumentType, Substitution *substitution);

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
                                     size_t argIndex, bool spread)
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

    if (restType->IsTupleType() && !spread) {
        auto *tuple = restType->AsTupleType();
        auto offset = argIndex - signature->ArgCount();
        return offset < tuple->GetTupleSize() ? tuple->GetTypeAtIndex(offset) : nullptr;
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
            checker->Analyzer().DiscardUnreachableChecks(arg);
            arg->CleanCheckInformation();
            return {nullptr, true};
        }
        return {argType, false};
    }

    return {GetArgumentType(checker, arg), false};
}

static Substitution RenameParameters(Checker *checker, Signature const *signature)
{
    auto res = Substitution {};
    for (auto *tp : signature->TypeParams()) {
        auto *tpar = tp->AsTypeParameter();
        // Fresh variables belong to this call, not to the declaration's identity.
        auto *newTpar = checker->Allocator()->New<TypeParameter>(checker->Types(), tpar->GetDeclNode(),
                                                                 tpar->AllowsUnsafeVariance(), tpar->GetVariance());
        newTpar->SetVariable(tpar->Variable());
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

static void InferArguments(Signature const *signature, const ArenaVector<ir::Expression *> &arguments, Checker *checker,
                           Substitution *substitution);

static bool IsCompatibleTypeArgument(Checker *checker, TypeParameter *typeParam, Type *typeArgument,
                                     const Substitution *substitution);

static bool ContainsLocalParameter(Type const *type, ArenaVector<Type *> const &parameters)
{
    return type != nullptr && type->TypeExpressionContains([&](Type const *candidate) {
        return candidate->IsTypeParameter() &&
               std::find(parameters.begin(), parameters.end(), candidate->AsTypeParameter()->GetOriginal()) !=
                   parameters.end();
    });
}

static bool DiscardProvisionalTypes(ir::AstNode *node, ArenaVector<Type *> const &parameters)
{
    bool invalid = false;
    node->Iterate([&](ir::AstNode *child) { invalid = DiscardProvisionalTypes(child, parameters) || invalid; });
    if (!node->IsTyped())
        return invalid;
    auto *typed = node->AsTyped();
    bool const provisionalType = ContainsLocalParameter(typed->TsType(), parameters);
    bool const provisionalContext = ContainsLocalParameter(typed->PreferredType(), parameters);
    auto *variable = typed->Variable();
    bool const provisionalVariable = variable != nullptr && ContainsLocalParameter(variable->TsType(), parameters);
    // An unused preferred-type hint must not discard a resolved overload.
    invalid = invalid || provisionalType || provisionalVariable;
    // A stable result type can still cache work depending on a provisional
    // child. Invalidate the path to that child so ordinary checking revisits it.
    if (invalid) {
        typed->SetTsType(nullptr);
        if (node->IsCallExpression()) {
            auto *call = node->AsCallExpression();
            call->SetSignature(nullptr);
            if (call->Callee()->IsMemberExpression() &&
                !call->Callee()->AsMemberExpression()->GetComponentTypeMemberAccessors().Empty()) {
                // LEGACY contextual inference still checks lambda bodies with
                // temporary parameters before checking the selected context.
                // Union invocation bindings depend on argument types, even
                // when the callee's declaration type contains no temporary
                // parameter. Invalidating only the call result would let
                // ResolveSignature reuse those old applications and leak a
                // temporary T into the completed lambda. Make ordinary member
                // checking rebuild the bindings from the completed operands.
                call->Callee()->SetTsType(nullptr);
            }
        }
    }
    if (provisionalContext)
        typed->SetPreferredType(nullptr);
    if (provisionalVariable)
        variable->SetTsType(nullptr);
    return invalid;
}

static void DiscardProvisionalArgumentTypes(Checker *checker, ArenaVector<ir::Expression *> const &arguments,
                                            ArenaVector<Type *> const &parameters)
{
    // Argument checking already runs again with the selected signature. Discard
    // this call's temporary answers and their dependents, keeping syntax and
    // bindings intact. The normal checker publishes completed contextual types.
    for (auto *argument : arguments) {
        // An unchecked dead operand can depend on a temporary parameter even
        // when its enclosing live result does not. It must be checked in the
        // selected completed context, never after borrowing this inference scope.
        if (checker->Analyzer().DiscardUnreachableChecks(argument)) {
            argument->CleanCheckInformation();
        } else {
            DiscardProvisionalTypes(argument, parameters);
        }
    }
}

// Inference can bind R to a still-local T before T is determined by another
// argument. Resolve those dependencies here; optimistic relation answers used
// to hide them and allowed temporary parameters to escape the call.
static bool ResolveInferredArguments(Checker *checker, Signature const *signature, Substitution *substitution,
                                     lexer::SourcePosition const &pos)
{
    auto const &parameters = signature->TypeParams();
    auto containsLocal = [&](Type *type) { return ContainsLocalParameter(type, parameters); };
    // An acyclic dependency graph of N parameters resolves within N passes.
    // Cyclic or undetermined bindings are inference failure, not subtype facts.
    for (size_t pass = 0; pass <= parameters.size(); ++pass) {
        bool complete = true;
        for (auto &[parameter, value] : *substitution) {
            if (containsLocal(value)) {
                value = value->Substitute(checker->Relation(), substitution);
                complete = !containsLocal(value) && complete;
            }
        }
        if (complete)
            return true;
    }
    for (auto const &[parameter, value] : *substitution) {
        if (containsLocal(value)) {
            checker->LogError(diagnostic::GENERIC_TYPE_PARAM_INFERENCE_FAILED,
                              {parameter, signature->Function()->Id()->Name()}, pos);
            break;
        }
    }
    return false;
}

static bool CompleteInferredConstraints(Checker *checker, Substitution *substitution, const lexer::SourcePosition &pos)
{
    // An inferred upper parameter must contain the arguments constrained below
    // it. For <T extends D, D>(x: T, y: D), x and y supply lower bounds for D;
    // two distinct string literal arguments therefore infer their union for D,
    // rather than requiring the first literal to be the second one. These are
    // call-local candidates. Propagate only direct parameter bounds and then
    // prove every declared constraint normally, including D's own upper bound.
    // An acyclic chain of N parameters reaches its fixed point within N passes.
    for (size_t pass = 0; pass < substitution->size(); ++pass) {
        bool changed = false;
        for (auto const &[parameter, argument] : *substitution) {
            auto *bound = parameter->GetConstraintType();
            if (bound == nullptr || !bound->IsTypeParameter()) {
                continue;
            }
            auto upper = substitution->find(bound->AsTypeParameter()->GetOriginal());
            if (upper == substitution->end() || checker->Relation()->IsSubtypeOf(argument, upper->second)) {
                continue;
            }
            upper->second = checker::CreateUnionType(checker, {upper->second, argument});
            changed = true;
        }
        if (!changed) {
            break;
        }
    }
    for (auto it = substitution->begin(); it != substitution->end(); ++it) {
        auto *constraintType = it->second;
        auto *typeParameter = it->first->AsTypeParameter();

        if (typeParameter->GetConstraintType() == nullptr) {
            // Bound construction failed before this application. The owning
            // declaration diagnosed it; an absent bound cannot be printed as
            // a type or establish a successful application.
            return false;
        }
        if (!IsCompatibleTypeArgument(checker, typeParameter, constraintType, substitution)) {
            checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING,
                              {constraintType, typeParameter->GetConstraintType()}, pos);
            return false;
        }
    }
    return true;
}

static void ReportUninferredLambdaParameters(Checker *checker, ir::AstNode *node)
{
    // Provisional signature construction suppresses these diagnostics while
    // other arguments can still supply context. If inference ends in an error
    // type, report the unresolved source parameters rather than inferring from
    // error-recovery types or inventing a missing generic argument.
    if (node->IsArrowFunctionExpression()) {
        for (auto *parameter : node->AsArrowFunctionExpression()->Function()->Params()) {
            auto *identifier = parameter->AsParameterExpression()->Ident();
            if (identifier->TypeAnnotation() == nullptr && identifier->TsType() != nullptr &&
                identifier->TsType()->IsTypeError()) {
                checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {identifier->Name()}, parameter->Start());
            }
        }
    }
    node->Iterate([&](ir::AstNode *child) { ReportUninferredLambdaParameters(checker, child); });
}

static std::optional<Substitution> BuildImplicitSubstitutionForArguments(Checker *checker, Signature const *signature,
                                                                         const ArenaVector<ir::Expression *> &arguments,
                                                                         const lexer::SourcePosition &pos)
{
    auto substitution = Substitution {};
    auto paramRenamer = RenameParameters(checker, signature);
    auto sigRenamed = signature->Substitute(checker->Relation(), &paramRenamer);
    auto *sigInfo = sigRenamed->GetSignatureInfo();
    auto &sigParams = sigInfo->typeParams;
    ArgumentInferenceScope inference {checker->Analyzer(), sigParams};

    InferArguments(sigRenamed, arguments, checker, &substitution);
    if (std::any_of(arguments.begin(), arguments.end(), [](auto *argument) {
            return argument->TsType() != nullptr && ContainsTypeError(argument->TsType());
        })) {
        // An erroneous argument supplies no type evidence. Keep its primary
        // diagnostic instead of reporting invented missing generic arguments.
        for (auto *argument : arguments) {
            ReportUninferredLambdaParameters(checker, argument);
        }
        return std::nullopt;
    }

    auto const &sigArgs = signature->Params();
    auto noNeverArg = std::all_of(sigArgs.begin(), sigArgs.end(),
                                  [](SignatureParameter const *param) { return !param->TsType()->IsNeverType(); });
    if (substitution.size() == sigParams.size()) {
        if (!ResolveInferredArguments(checker, sigRenamed, &substitution, pos) ||
            !CompleteInferredConstraints(checker, &substitution, pos) || !inference.Check(substitution)) {
            return std::nullopt;
        }
        DiscardProvisionalArgumentTypes(checker, arguments, sigParams);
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
        if (!InferTypeArguments(checker, sigInfo->typeParams, newTypeParam, dflt, &substitution)) {
            return std::nullopt;
        }
    }
    if (substitution.size() != sigParams.size() &&
        (signature->Function()->ReturnTypeAnnotation() == nullptr ||
         sigRenamed->Function()->ReturnTypeAnnotation()->TsType() == nullptr || sigRenamed->ReturnType() == nullptr ||
         !InferTypeArguments(checker, sigInfo->typeParams, sigRenamed->Function()->ReturnTypeAnnotation()->TsType(),
                             sigRenamed->ReturnType(), &substitution))) {
        return std::nullopt;
    }

    if (!ResolveInferredArguments(checker, sigRenamed, &substitution, pos) ||
        !CompleteInferredConstraints(checker, &substitution, pos) || !inference.Check(substitution)) {
        return std::nullopt;
    }
    DiscardProvisionalArgumentTypes(checker, arguments, sigParams);
    return ComposeTemporarySubstitution(checker, &paramRenamer, &substitution);
}

static std::optional<Substitution> BuildExplicitSubstitutionForArguments(Checker *checker, Signature const *signature,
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

static std::optional<Substitution> BuildSignatureSubstitution(
    Checker *checker, std::tuple<Signature const *, const ir::TSTypeParameterInstantiation *, CallMode, bool> info,
    const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos)
{
    auto [signature, typeArguments, flags, _] = info;
    if (typeArguments == nullptr && signature->TypeParams().empty()) {
        return Substitution {};
    }

    return (typeArguments != nullptr)
               ? BuildExplicitSubstitutionForArguments(checker, signature, typeArguments->Params(), pos)
               : BuildImplicitSubstitutionForArguments(checker, signature, arguments, pos);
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

// NOTE: #14993 share type-argument validation with declaration instantiation.
static bool IsCompatibleTypeArgument(Checker *checker, TypeParameter *typeParam, Type *typeArgument,
                                     const Substitution *substitution)
{
    if (typeArgument->IsTypeError()) {
        return true;
    }
    ES2PANDA_ASSERT(Checker::IsReferenceType(typeArgument));
    auto *bound = typeParam->GetConstraintType();
    if (bound == nullptr) {
        // An unfinished or invalid binder cannot prove an inference candidate.
        return false;
    }
    auto *constraint = bound->Substitute(checker->Relation(), substitution);
    return checker->Relation()->IsSubtypeOf(typeArgument->Substitute(checker->Relation(), substitution), constraint);
}

namespace {

// Candidate bounds belong to a call. Alternative parameter arms keep separate
// candidates, and each complete candidate must satisfy the original argument
// obligations before it can become a substitution.
class ArgumentConstraints final {
public:
    ArgumentConstraints(Checker *checker, ArenaVector<Type *> const &parameters, Substitution const &initial)
        : checker_(checker), parameters_(parameters), initial_(initial)
    {
        ResetCandidates();
    }

    bool Add(Type *parameter, Type *argument)
    {
        inputs_.emplace_back(parameter, argument);
        if (AddConstraint(parameter, argument)) {
            return true;
        }
        if (includeBareAlternatives_) {
            return false;
        }
        auto retry = *this;
        if (!retry.RetryAllAlternatives()) {
            return false;
        }
        candidates_ = std::move(retry.candidates_);
        includeBareAlternatives_ = true;
        return true;
    }

    bool AddTupleSpread(Type *parameter, TupleType const *tuple)
    {
        auto saved = candidates_;
        auto inputCount = inputs_.size();
        bool includedBareAlternatives = includeBareAlternatives_;
        for (auto *element : tuple->GetTupleTypesList()) {
            if (!Add(parameter, element)) {
                candidates_ = std::move(saved);
                inputs_.resize(inputCount);
                includeBareAlternatives_ = includedBareAlternatives;
                return false;
            }
        }
        return true;
    }

    struct Solution {
        Substitution arguments;
        bool satisfiesConstraints;
    };

    std::optional<Solution> Resolve() const
    {
        auto result = ResolveCandidates();
        if (!result.has_value() || result->satisfiesConstraints || includeBareAlternatives_) {
            return result;
        }
        // Constructor matches remain the preferred inference attempt. Only a
        // failed complete attempt reopens its bare-parameter alternatives. This
        // keeps factored input unions linear on the ordinary successful path,
        // while later arguments can invalidate the initial constructor choice.
        auto retry = *this;
        return retry.RetryAllAlternatives() ? retry.ResolveCandidates() : result;
    }

private:
    std::optional<Solution> ResolveCandidates() const
    {
        std::vector<Substitution> viable;
        std::optional<Substitution> diagnostic;
        size_t determined = 0;
        for (auto const &candidate : candidates_) {
            auto boundsByParameter = candidate.bounds;
            PropagateDependentBounds(boundsByParameter);
            Substitution solution;
            bool valid = true;
            for (auto const &[parameter, bounds] : boundsByParameter) {
                Type *value = nullptr;
                if (!bounds.equal.empty()) {
                    value = bounds.equal.front();
                    for (auto *other : bounds.equal) {
                        valid = valid && checker_->Relation()->IsIdenticalTo(value, other);
                    }
                } else if (!bounds.lower.empty()) {
                    value = checker_->GetNormalizedType(CreateUnionType(checker_, Span<Type *const>(bounds.lower)));
                    if (!bounds.upper.empty()) {
                        auto *upper = checker_->GetNormalizedType(
                            CreateIntersectionType(checker_, Span<Type *const>(bounds.upper)));
                        if (value->IsNeverType()) {
                            // A callback producing no value does not narrow its
                            // input domain. Prefer the domain inferred from its
                            // parameters when there is no non-bottom result.
                            value = upper;
                        } else if (!ContainsLocalParameter(value, parameters_) &&
                                   !ContainsLocalParameter(upper, parameters_) &&
                                   !checker_->Relation()->IsSubtypeOf(value, upper)) {
                            // Keep the input contract as the diagnostic proposal.
                            // The original invocation/return checks will explain
                            // which produced value violates that contract.
                            value = upper;
                            valid = false;
                        }
                    }
                } else if (!bounds.upper.empty()) {
                    value =
                        checker_->GetNormalizedType(CreateIntersectionType(checker_, Span<Type *const>(bounds.upper)));
                }
                if (value != nullptr) {
                    solution.emplace(parameter, value);
                }
            }
            auto hasLocal = [&](Type const *type) { return ContainsLocalParameter(type, parameters_); };
            bool declaredBoundsValid = true;
            for (auto const &[parameter, bounds] : boundsByParameter) {
                auto found = solution.find(parameter);
                if (found == solution.end()) {
                    continue;
                }
                auto *value = found->second->Substitute(checker_->Relation(), &solution);
                if (hasLocal(value)) {
                    continue;
                }
                for (auto *lower : bounds.lower) {
                    lower = lower->Substitute(checker_->Relation(), &solution);
                    valid = valid && (hasLocal(lower) || checker_->Relation()->IsSubtypeOf(lower, value));
                }
                for (auto *upper : bounds.upper) {
                    upper = upper->Substitute(checker_->Relation(), &solution);
                    valid = valid && (hasLocal(upper) || checker_->Relation()->IsSubtypeOf(value, upper));
                }
                auto *bound = parameter->GetConstraintType();
                if (bound != nullptr) {
                    bound = bound->Substitute(checker_->Relation(), &solution);
                    declaredBoundsValid =
                        declaredBoundsValid && (hasLocal(bound) || checker_->Relation()->IsSubtypeOf(value, bound));
                }
            }
            for (auto const &[parameter, argument] : candidate.obligations) {
                auto *target = parameter->Substitute(checker_->Relation(), &solution);
                auto *source = argument->Substitute(checker_->Relation(), &solution);
                valid = valid &&
                        (hasLocal(target) || hasLocal(source) || checker_->Relation()->IsAssignableTo(source, target));
            }
            if (valid && declaredBoundsValid) {
                if (determined < solution.size()) {
                    viable.clear();
                    determined = solution.size();
                }
                if (determined == solution.size()) {
                    viable.push_back(std::move(solution));
                }
            } else if (!diagnostic.has_value() || diagnostic->size() < solution.size()) {
                diagnostic = std::move(solution);
            }
        }
        for (auto &candidate : viable) {
            if (std::all_of(viable.begin(), viable.end(),
                            [&](auto const &other) { return IsPreferredSolution(candidate, other); })) {
                return Solution {std::move(candidate), true};
            }
        }
        if (!viable.empty() || !diagnostic.has_value()) {
            return std::nullopt;
        }
        // A failed proposal is used only for ordinary bound/argument diagnostics.
        // It never supplies a contextual preferred type or accepts an invocation.
        return Solution {std::move(*diagnostic), false};
    }

    enum class Direction { LOWER, UPPER, EQUAL };
    struct Bounds {
        std::vector<Type *> lower;
        std::vector<Type *> upper;
        std::vector<Type *> equal;
    };
    struct Candidate {
        std::map<TypeParameter *, Bounds> bounds;
        std::vector<std::pair<Type *, Type *>> obligations;
        std::set<std::pair<TypeParameter *, Type *>> expandedBounds;
    };
    using Candidates = std::vector<Candidate>;

    void ResetCandidates()
    {
        Candidate candidate;
        for (auto const &[parameter, value] : initial_) {
            candidate.bounds[parameter->AsTypeParameter()->GetOriginal()].equal.push_back(value);
        }
        candidates_ = {std::move(candidate)};
    }

    bool AddConstraint(Type *parameter, Type *argument)
    {
        auto next = Collect(parameter, argument, Direction::LOWER, candidates_);
        for (auto &candidate : next) {
            candidate.obligations.emplace_back(parameter, argument);
        }
        next = ExpandDeclaredBounds(std::move(next));
        if (next.empty()) {
            return false;
        }
        candidates_ = std::move(next);
        return true;
    }

    bool RetryAllAlternatives()
    {
        includeBareAlternatives_ = true;
        ResetCandidates();
        for (auto const &[parameter, argument] : inputs_) {
            if (!AddConstraint(parameter, argument)) {
                return false;
            }
        }
        return true;
    }

    TypeParameter *LocalParameter(Type const *type) const
    {
        if (!type->IsTypeParameter()) {
            return nullptr;
        }
        auto *binder = type->AsTypeParameter()->GetOriginal();
        return std::find(parameters_.begin(), parameters_.end(), binder) == parameters_.end() ? nullptr : binder;
    }

    void RecordEmptyInput(Type const *pattern, Candidates &candidates) const
    {
        for (auto *type : parameters_) {
            auto *binder = type->AsTypeParameter()->GetOriginal();
            if (binder->GetDefaultType() != nullptr || !pattern->TypeExpressionContains([binder](Type const *part) {
                    return part->IsTypeParameter() && part->AsTypeParameter()->GetOriginal() == binder;
                })) {
                continue;
            }
            for (auto &candidate : candidates) {
                if (candidate.bounds.count(binder) == 0) {
                    candidate.bounds[binder].lower.push_back(checker_->GlobalNeverType());
                }
            }
        }
    }

    bool IsPreferredSolution(Substitution const &candidate, Substitution const &other) const
    {
        // Minimize determined arguments in declaration order. Distinct protocols
        // that happen to be mutually subtype-related remain distinct candidates.
        // Incomparable minimal solutions require explicit type arguments.
        for (auto *parameter : parameters_) {
            auto *binder = parameter->AsTypeParameter()->GetOriginal();
            auto left = candidate.find(binder);
            auto right = other.find(binder);
            if (left == candidate.end() || right == other.end()) {
                if (left != candidate.end() || right != other.end()) {
                    return false;
                }
                continue;
            }
            if (checker_->Relation()->IsIdenticalTo(left->second, right->second)) {
                continue;
            }
            return checker_->Relation()->IsSubtypeOf(left->second, right->second) &&
                   !checker_->Relation()->IsSubtypeOf(right->second, left->second);
        }
        return true;
    }

    Candidates ExpandDeclaredBounds(Candidates pending) const
    {
        Candidates completed;
        while (!pending.empty()) {
            auto candidate = std::move(pending.back());
            pending.pop_back();
            Type *pattern = nullptr;
            Type *source = nullptr;
            for (auto const &[parameter, bounds] : candidate.bounds) {
                auto *bound = parameter->GetConstraintType();
                if (bound == nullptr || !ContainsLocalParameter(bound, parameters_)) {
                    continue;
                }
                for (auto const *facts : {&bounds.lower, &bounds.equal}) {
                    for (auto *fact : *facts) {
                        if (candidate.expandedBounds.emplace(parameter, fact).second) {
                            pattern = bound;
                            source = fact;
                            break;
                        }
                    }
                    if (source != nullptr) {
                        break;
                    }
                }
                if (source != nullptr) {
                    break;
                }
            }
            if (source == nullptr) {
                completed.push_back(std::move(candidate));
                continue;
            }
            Candidates input;
            input.push_back(std::move(candidate));
            auto alternatives = Collect(pattern, source, Direction::LOWER, input);
            if (alternatives.empty()) {
                // Retain the failed declaration obligation for the normal bound
                // validator. A shape mismatch supplies no missing argument facts.
                alternatives = std::move(input);
            }
            pending.insert(pending.end(), std::make_move_iterator(alternatives.begin()),
                           std::make_move_iterator(alternatives.end()));
        }
        return completed;
    }

    static bool AppendBounds(std::vector<Type *> &destination, std::vector<Type *> const &source)
    {
        bool changed = false;
        for (auto *type : source) {
            if (std::find(destination.begin(), destination.end(), type) == destination.end()) {
                destination.push_back(type);
                changed = true;
            }
        }
        return changed;
    }

    void PropagateDependentBounds(std::map<TypeParameter *, Bounds> &bounds) const
    {
        // Expansion already collected lower facts through declared bounds.
        // Direct T <: D edges also send D's upper/equality facts back to T.
        // This finite fact set reaches a fixed point without changing types.
        bool changed = true;
        while (changed) {
            changed = false;
            for (auto *type : parameters_) {
                auto *parameter = type->AsTypeParameter()->GetOriginal();
                auto *bound = parameter->GetConstraintType();
                if (bound == nullptr || !bound->IsTypeParameter()) {
                    continue;
                }
                auto *upperParameter = bound->AsTypeParameter()->GetOriginal();
                if (std::find(parameters_.begin(), parameters_.end(), upperParameter) == parameters_.end() ||
                    upperParameter == parameter) {
                    continue;
                }
                auto &lower = bounds[parameter];
                auto &upper = bounds[upperParameter];
                changed = AppendBounds(lower.upper, upper.upper) || changed;
                changed = AppendBounds(lower.upper, upper.equal) || changed;
            }
        }
    }

    static Direction Reverse(Direction direction)
    {
        return direction == Direction::LOWER   ? Direction::UPPER
               : direction == Direction::UPPER ? Direction::LOWER
                                               : Direction::EQUAL;
    }

    static Direction Compose(Direction direction, TypeParameter::Variance variance)
    {
        if (variance == TypeParameter::Variance::INVARIANT) {
            return Direction::EQUAL;
        }
        return variance == TypeParameter::Variance::IN ? Reverse(direction) : direction;
    }

    static void FindApplications(ObjectType *object, ObjectType const *base, std::vector<ObjectType *> &results,
                                 std::set<ObjectType *> &visited)
    {
        if (!visited.insert(object).second) {
            return;
        }
        if (object->GetConstOriginalBaseType() == base) {
            results.push_back(object);
            return;
        }
        for (auto *interface : object->Interfaces()) {
            FindApplications(interface, base, results, visited);
        }
        if (object->SuperType() != nullptr) {
            FindApplications(object->SuperType(), base, results, visited);
        }
    }

    bool MatchesClosed(Type *parameter, Type *argument, Direction direction) const
    {
        if (direction == Direction::EQUAL) {
            return checker_->Relation()->IsIdenticalTo(parameter, argument);
        }
        return direction == Direction::LOWER ? checker_->Relation()->IsAssignableTo(argument, parameter)
                                             : checker_->Relation()->IsSubtypeOf(parameter, argument);
    }

    Candidates Collect(Type *parameter, Type *argument, Direction direction, Candidates const &input) const
    {
        parameter = checker_->GetNormalizedType(parameter);
        argument = checker_->GetNormalizedType(argument);
        auto key = std::make_tuple(parameter, argument, direction);
        if (std::find(active_.begin(), active_.end(), key) != active_.end()) {
            return {};
        }
        active_.push_back(key);
        struct Pop final {
            std::vector<std::tuple<Type *, Type *, Direction>> &active;
            ~Pop()
            {
                active.pop_back();
            }
        } pop {active_};
        if (parameter->IsTypeParameter()) {
            auto *binder = parameter->AsTypeParameter()->GetOriginal();
            if (std::find(parameters_.begin(), parameters_.end(), binder) != parameters_.end()) {
                if (argument->IsTypeParameter() && argument->AsTypeParameter()->GetOriginal() == binder) {
                    return input;
                }
                if (!Checker::IsReferenceType(argument)) {
                    return {};
                }
                auto output = input;
                for (auto &candidate : output) {
                    auto &bounds = candidate.bounds[binder];
                    auto &values = direction == Direction::LOWER   ? bounds.lower
                                   : direction == Direction::UPPER ? bounds.upper
                                                                   : bounds.equal;
                    if (std::find(values.begin(), values.end(), argument) == values.end()) {
                        values.push_back(argument);
                    }
                }
                return output;
            }
        }
        if (!ContainsLocalParameter(parameter, parameters_)) {
            return MatchesClosed(parameter, argument, direction) ? input : Candidates {};
        }
        if (parameter->IsTypeAliasType()) {
            return Collect(parameter->AsTypeAliasType()->GetTargetType(), argument, direction, input);
        }
        if (argument->IsTypeAliasType()) {
            return Collect(parameter, argument->AsTypeAliasType()->GetTargetType(), direction, input);
        }
        if (parameter->IsUnionType() &&
            (direction == Direction::UPPER || (direction == Direction::LOWER && argument->IsNeverType()))) {
            // For P | Q <: S, collect both P <: S and Q <: S. Keep all of S
            // available to each member: P and Q can fit different members of S.
            // A Never input also fits every member. It supplies a bottom fact
            // for a bare parameter and no payload for a structured type.
            auto output = input;
            for (auto *arm : parameter->AsUnionType()->ConstituentTypes()) {
                output = Collect(arm, argument, direction, output);
            }
            return output;
        }
        if (parameter->IsUnionType() && argument->IsUnionType()) {
            auto const &targets = parameter->AsUnionType()->ConstituentTypes();
            bool const bare = std::all_of(targets.begin(), targets.end(), [&](auto *target) {
                return LocalParameter(target) != nullptr || !ContainsLocalParameter(target, parameters_);
            });
            if (bare) {
                std::vector<Type *> remaining;
                for (auto *source : argument->AsUnionType()->ConstituentTypes()) {
                    bool const covered = std::any_of(targets.begin(), targets.end(), [&](auto *target) {
                        return !ContainsLocalParameter(target, parameters_) && MatchesClosed(target, source, direction);
                    });
                    if (!covered) {
                        remaining.push_back(source);
                    }
                }
                // Bind each possible bare parameter to the whole residual union.
                // Splitting each input independently creates a needless cross
                // product for T | U with a large source union.
                auto *residual = CreateUnionType(checker_, std::move(remaining));
                Candidates output;
                for (auto *target : targets) {
                    if (LocalParameter(target) == nullptr) {
                        continue;
                    }
                    auto alternatives = Collect(target, residual, Direction::LOWER, input);
                    RecordEmptyInput(parameter, alternatives);
                    output.insert(output.end(), std::make_move_iterator(alternatives.begin()),
                                  std::make_move_iterator(alternatives.end()));
                }
                return output;
            }
        }
        if (argument->IsUnionType()) {
            if (direction == Direction::UPPER) {
                Candidates output;
                for (auto *arm : argument->AsUnionType()->ConstituentTypes()) {
                    auto alternatives = Collect(parameter, arm, direction, input);
                    output.insert(output.end(), std::make_move_iterator(alternatives.begin()),
                                  std::make_move_iterator(alternatives.end()));
                }
                return output;
            }
            auto output = input;
            for (auto *arm : argument->AsUnionType()->ConstituentTypes()) {
                output = Collect(parameter, arm, direction, output);
                if (output.empty()) {
                    break;
                }
            }
            return output;
        }
        if (parameter->IsUnionType()) {
            auto const &arms = parameter->AsUnionType()->ConstituentTypes();
            // A closed arm already covers this input and contributes no binder
            // constraints. This preserves T in T | undefined, for example.
            for (auto *arm : arms) {
                if (!ContainsLocalParameter(arm, parameters_) && MatchesClosed(arm, argument, direction)) {
                    auto output = input;
                    RecordEmptyInput(parameter, output);
                    return output;
                }
            }
            Candidates output;
            Candidates bare;
            for (auto *arm : arms) {
                if (!ContainsLocalParameter(arm, parameters_)) {
                    continue;
                }
                auto alternatives =
                    Collect(arm, argument, direction == Direction::EQUAL ? Direction::LOWER : direction, input);
                auto &destination = LocalParameter(arm) == nullptr ? output : bare;
                destination.insert(destination.end(), std::make_move_iterator(alternatives.begin()),
                                   std::make_move_iterator(alternatives.end()));
            }
            if (includeBareAlternatives_) {
                output.insert(output.end(), std::make_move_iterator(bare.begin()),
                              std::make_move_iterator(bare.end()));
            }
            auto chosen = output.empty() ? std::move(bare) : std::move(output);
            RecordEmptyInput(parameter, chosen);
            return chosen;
        }
        if (parameter->IsIntersectionType()) {
            if (direction == Direction::UPPER) {
                Candidates output;
                for (auto *part : parameter->AsIntersectionType()->ConstituentTypes()) {
                    auto alternatives = Collect(part, argument, direction, input);
                    output.insert(output.end(), std::make_move_iterator(alternatives.begin()),
                                  std::make_move_iterator(alternatives.end()));
                }
                return output;
            }
            auto output = input;
            for (auto *part : parameter->AsIntersectionType()->ConstituentTypes()) {
                output = Collect(part, argument, direction, output);
            }
            return output;
        }
        if (argument->IsIntersectionType()) {
            if (direction == Direction::UPPER) {
                auto output = input;
                for (auto *part : argument->AsIntersectionType()->ConstituentTypes()) {
                    output = Collect(parameter, part, direction, output);
                }
                return output;
            }
            Candidates output;
            for (auto *part : argument->AsIntersectionType()->ConstituentTypes()) {
                auto alternatives = Collect(parameter, part, direction, input);
                output.insert(output.end(), std::make_move_iterator(alternatives.begin()),
                              std::make_move_iterator(alternatives.end()));
            }
            return output;
        }
        if (argument->IsDifferenceType()) {
            return Collect(parameter, argument->AsDifferenceType()->Minuend(), direction, input);
        }
        if (argument->IsTypeParameter()) {
            auto *bound = argument->AsTypeParameter()->GetConstraintType();
            return bound == nullptr ? Candidates {} : Collect(parameter, bound, direction, input);
        }
        if (parameter->IsDifferenceType()) {
            // Subtraction is not invertible. The positive operand proposes a
            // candidate; the original difference remains an obligation.
            return Collect(parameter->AsDifferenceType()->Minuend(), argument, direction, input);
        }
        if (parameter->IsReadonlyType()) {
            return Collect(parameter->AsReadonlyType()->GetUnderlying(), checker_->GetReadonlyType(argument), direction,
                           input);
        }
        if (parameter->IsAwaitedType()) {
            // Preserve the declared Awaited contract. Its runtime resolution
            // mismatch is documented in awaitedType.cpp and is independent of
            // choosing arguments for this source-level utility application.
            auto *payload = argument->IsAwaitedType() ? argument->AsAwaitedType()->GetUnderlying() : argument;
            return Collect(parameter->AsAwaitedType()->GetUnderlying(), payload, direction, input);
        }
        if (direction == Direction::LOWER && argument->IsNeverType()) {
            // Algebraic operands above can expose a result binder. A structural
            // constructor cannot: no value means no array element, function
            // signature or class argument from which to infer its parameters.
            auto output = input;
            RecordEmptyInput(parameter, output);
            return output;
        }
        if (parameter->IsReturnTypeUtilityType()) {
            // LEGACY inverse inference: a result type does not determine the
            // function's parameter protocol. Only paired ReturnType terms can
            // supply their original function; other inputs retain the previous
            // builtin Function proposal, checked by the original obligation.
            auto *function = argument->IsReturnTypeUtilityType()
                                 ? argument->AsReturnTypeUtilityType()->GetUnderlying()
                                 : static_cast<Type *>(checker_->GlobalBuiltinFunctionType());
            return Collect(parameter->AsReturnTypeUtilityType()->GetUnderlying(), function, direction, input);
        }
        if (parameter->IsArrowType() && argument->IsArrowType()) {
            auto *target = parameter->AsArrowType()->ArrowSignature();
            auto *source = argument->AsArrowType()->ArrowSignature();
            auto output = input;
            for (size_t i = 0; i < std::min(target->ArgCount(), source->ArgCount()); ++i) {
                output =
                    Collect(target->Params()[i]->TsType(), source->Params()[i]->TsType(), Reverse(direction), output);
            }
            if (target->HasRestParameter() && source->HasRestParameter()) {
                output = Collect(target->RestVar()->TsType(), source->RestVar()->TsType(), Reverse(direction), output);
            }
            return Collect(target->ReturnType(), source->ReturnType(), direction, output);
        }
        if (parameter->IsArrayType() && argument->IsArrayType()) {
            auto *target = parameter->AsArrayType();
            return Collect(target->ElementType(), argument->AsArrayType()->ElementType(),
                           target->IsValueArray() ? Direction::EQUAL : direction, input);
        }
        if (parameter->IsTupleType() && argument->IsTupleType()) {
            auto const &target = parameter->AsTupleType()->GetTupleTypesList();
            auto const &source = argument->AsTupleType()->GetTupleTypesList();
            if (target.size() != source.size()) {
                return {};
            }
            auto output = input;
            for (size_t i = 0; i < target.size(); ++i) {
                output = Collect(target[i], source[i], direction, output);
            }
            return output;
        }
        if (parameter->IsObjectType() && argument->IsObjectType()) {
            auto *target = parameter->AsObjectType();
            auto *base = target->GetOriginalBaseType();
            std::vector<ObjectType *> applications;
            std::set<ObjectType *> visited;
            FindApplications(argument->AsObjectType(), base, applications, visited);
            Candidates output;
            for (auto *source : applications) {
                auto alternatives = input;
                if (target->TypeArguments().size() != source->TypeArguments().size()) {
                    continue;
                }
                for (size_t i = 0; i < target->TypeArguments().size(); ++i) {
                    auto *binder = base->TypeArguments()[i]->AsTypeParameter();
                    alternatives = Collect(target->TypeArguments()[i], source->TypeArguments()[i],
                                           Compose(direction, binder->GetVariance()), alternatives);
                }
                output.insert(output.end(), std::make_move_iterator(alternatives.begin()),
                              std::make_move_iterator(alternatives.end()));
            }
            return output;
        }
        return {};
    }

    Checker *const checker_;
    ArenaVector<Type *> const &parameters_;
    Substitution const initial_;
    std::vector<std::pair<Type *, Type *>> inputs_;
    bool includeBareAlternatives_ {false};
    Candidates candidates_;
    mutable std::vector<std::tuple<Type *, Type *, Direction>> active_;
};

}  // namespace

static bool InferTypeArguments(Checker *checker, ArenaVector<Type *> const &parameters, Type *parameter, Type *argument,
                               Substitution *substitution)
{
    ArgumentConstraints constraints(checker, parameters, *substitution);
    if (!constraints.Add(parameter, argument)) {
        return false;
    }
    auto solution = constraints.Resolve();
    if (!solution.has_value()) {
        return false;
    }
    *substitution = std::move(solution->arguments);
    return true;
}

static void InferArguments(Signature const *signature, const ArenaVector<ir::Expression *> &arguments, Checker *checker,
                           Substitution *substitution)
{
    auto *info = signature->GetSignatureInfo();
    ArgumentConstraints constraints(checker, info->typeParams, *substitution);
    std::vector<bool> inferred(arguments.size(), false);
    bool progress = true;
    checker->Analyzer().AddStatus(CheckerStatus::IN_TYPE_INFER);
    // Contextual expressions can depend on candidates supplied by another
    // argument. Each successful argument contributes constraints once. Knowing
    // every binder does not justify skipping later argument contributions.
    while (progress) {
        progress = false;
        for (size_t i = 0; i < arguments.size(); ++i) {
            auto *argument = arguments[i];
            if (inferred[i] || argument->IsObjectExpression()) {
                continue;
            }
            auto *parameter = GetParamTypeForArgument(signature, checker, info, i, argument->IsSpreadElement());
            if (parameter == nullptr) {
                continue;
            }
            auto *preferred = parameter->Substitute(checker->Relation(), substitution);
            argument->SetPreferredType(preferred);
            auto [type, deferred] = GetArgumentTypeForInfer(checker, argument);
            if (deferred) {
                continue;
            }
            bool accepted;
            if (argument->IsSpreadElement() && type->IsTupleType() && i >= signature->ArgCount() &&
                info->restVar != nullptr && !info->restVar->TsType()->IsTupleType()) {
                accepted = constraints.AddTupleSpread(parameter, type->AsTupleType());
            } else {
                accepted = constraints.Add(parameter, type);
            }
            if (!accepted) {
                continue;
            }
            inferred[i] = true;
            progress = true;
            auto provisional = constraints.Resolve();
            if (provisional.has_value() && provisional->satisfiesConstraints) {
                *substitution = std::move(provisional->arguments);
            } else {
                substitution->clear();
            }
        }
    }
    auto solution = constraints.Resolve();
    if (solution.has_value()) {
        *substitution = std::move(solution->arguments);
    } else {
        substitution->clear();
    }
    checker->Analyzer().RemoveStatus(CheckerStatus::IN_TYPE_INFER);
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
    // LEGACY contextual lambda-shape heuristic. It must inspect the current
    // apparent union/arrow view, including a difference on an alias. This only
    // selects a candidate shape; it cannot prove assignment into an unknown
    // type argument. ValidateOrderSignatureInvocationContext checks the original
    // written parameter type through the ordinary relation afterward.
    paramType = checker->GetApparentType(paramType);

    if (!paramType->IsArrowType()) {
        // the surrounding function is made so we can *bypass* the typecheck in the "inference" context,
        // however the body of the function has to be checked in any case
        if (paramType->IsUnionType()) {
            return CheckLambdaAssignableUnion(checker, expr, paramType->AsUnionType(), lambda);
        }

        if (checker->Relation()->IsSubtypeOf(checker->GlobalBuiltinFunctionType(), paramType)) {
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

    auto *calleeType = paramType->AsArrowType();
    const size_t restVarCount = calleeType->ArrowSignature()->RestVar() != nullptr ? 1 : 0;
    return lambda->Params().size() <= calleeType->ArrowSignature()->Params().size() + restVarCount;
}

// #22952: remove optional arrow leftovers
static bool CheckOptionalLambdaFunction(Checker *checker, ir::Expression *argument, Signature const *substitutedSig,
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

static bool CheckArrowFunctionParamIfNeeded(Checker *checker, Signature const *substitutedSig,
                                            const ArenaVector<ir::Expression *> &arguments, CallMode flags)
{
    if (flags == CallMode::TRAILING_LAMBDA && arguments.back()->IsArrowFunctionExpression()) {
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

bool ValidateRestParameter(Checker *checker, Signature const *signature, const ArenaVector<ir::Expression *> &arguments,
                           const lexer::SourcePosition &pos, CallMode flags)
{
    size_t const argCount = arguments.size();
    size_t compareCount = argCount;
    auto const hasRestParameter = signature->HasRestParameter();
    if (flags == CallMode::TRAILING_LAMBDA && !signature->Params().empty() &&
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
        ((flags == CallMode::TRAILING_LAMBDA) || HasTransferredTrailingLambda(arguments))) {
        return false;
    }
    return true;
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
    if (typeRel->IsSubtypeOf(paramType, checker->GlobalLongBuiltinType())) {
        number.TryNarrowTo<int64_t>();
    } else if (typeRel->IsSubtypeOf(paramType, checker->GlobalIntBuiltinType())) {
        number.TryNarrowTo<int32_t>();
    } else if (typeRel->IsSubtypeOf(paramType, checker->GlobalShortBuiltinType())) {
        number.TryNarrowTo<int16_t>();
    } else if (typeRel->IsSubtypeOf(paramType, checker->GlobalByteBuiltinType())) {
        number.TryNarrowTo<int8_t>();
    }
}

static bool SetPreferredTypeForArrayArgument(Checker *checker, ir::ArrayExpression *arrayExpr,
                                             Signature const *substitutedSig);

static bool IsValidRestArgument(Checker *checker, ir::Expression *const argument, Signature const *const substitutedSig, const std::size_t index)
{
    auto *restParamType = substitutedSig->RestVar()->TsType();
    Type *targetType = nullptr;
    if (restParamType->IsTupleType()) {
        auto *tuple = restParamType->AsTupleType();
        auto offset = index - substitutedSig->ArgCount();
        if (offset >= tuple->GetTupleSize()) {
            return false;
        }
        targetType = tuple->GetTypeAtIndex(offset);
    } else {
        targetType = checker->GetElementTypeOfArray(restParamType);
    }
    if (argument->IsObjectExpression()) {
        argument->SetPreferredType(targetType);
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

    auto const invocationCtx = checker::InvocationContext(
        checker->Relation(), argument, argumentType, targetType, argument->Start(),
        {{diagnostic::REST_PARAM_INCOMPAT_AT, {argumentType, targetType, index + 1}}});

    bool result = invocationCtx.IsInvocable();
    // Clear preferred type if invocation fails, similar to spread elements
    if (!result && argument->IsArrayExpression()) {
        checker->ModifyPreferredType(argument->AsArrayExpression(), nullptr);
    }

    return result;
}

static bool SetPreferredTypeForArrayArgument(Checker *checker, ir::ArrayExpression *arrayExpr,
                                             Signature const *substitutedSig)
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

static bool ValidateSpreadRestArgument(Checker *checker, ir::Expression *argument, Signature const *substitutedSig, [[maybe_unused]] size_t index)
{
    auto *const restArgument = argument->AsSpreadElement()->Argument();
    Type *targetType = substitutedSig->RestVar()->TsType();

    argument->SetPreferredType(targetType);
    Type *argumentType = checker->Analyzer().CheckNode(argument);

    // Types comparison here should be performed without error generation on fail
    // because it may be a search of valid signature in the set of overloaded methods
    if (util::Helpers::IsArrayType(targetType)) {
        // A spread copies one outer packet. Its elements retain their identities
        // and normal assignment rules; peeling nested arrays would admit writes
        // through Array<Dog> as Array<Animal> without copying those inner arrays.
        argumentType = checker->GetElementTypeOfSpreadType(argumentType);
        targetType = checker->GetElementTypeOfArray(targetType);
    }
    auto const invocationCtx = checker::InvocationContext(checker->Relation(), restArgument, argumentType, targetType,
                                                          argument->Start(), {});
    if (!invocationCtx.IsInvocable()) {
        if (restArgument->IsArrayExpression()) {
            checker->ModifyPreferredType(restArgument->AsArrayExpression(), nullptr);
            argument->SetTsType(nullptr);
        }
        return false;
    }
    return true;
}

static std::optional<checker::Type *> ExtractPossiblePreferredType(checker::Type *type)
{
    ES2PANDA_ASSERT(type);
    if (type->IsArrayType() || type->IsTupleType() || type->IsResizableArrayType()) {
        return std::make_optional(type);
    }

    return std::nullopt;
}

static void SetArrayParameterType(Checker *checker, ir::ArrayExpression *array, checker::Type *param)
{
    auto possiblePreferredType = ExtractPossiblePreferredType(param);
    if (!possiblePreferredType.has_value()) {
        return;
    }

    param = possiblePreferredType.value();
    if (param->IsTupleType()) {
        array->SetPreferredType(param);
        return;
    }

    checker::Type *targetType = nullptr;
    if (param->IsArrayType()) {
        targetType = param->AsArrayType()->ElementType();
    } else {
        targetType = param->AsResizableArrayType()->ElementType();
    }

    bool isAssignable = true;

    for (auto *const elem : array->Elements()) {
        if (!elem->IsSpreadElement()) {
            elem->SetPreferredType(targetType);
        }
        checker::Type *elemType = checker->Analyzer().CheckNode(elem);
        if (elem->IsSpreadElement()) {
            elemType = checker->GetElementTypeOfSpreadType(elemType);
        }
        checker::AssignmentContext assignCtx(checker->Relation(), elem, elemType, targetType, elem->Start(),
                                             std::nullopt);
        isAssignable &= assignCtx.IsAssignable();
    }

    if (isAssignable) {
        array->SetPreferredType(param);
    } else {
        for (auto *const elem : array->Elements()) {
            checker->Analyzer().DiscardUnreachableChecks(elem);
            elem->CleanCheckInformation();
        }
    }
}

static void SetArrayArgumentType(Checker *checker, ir::ArrayExpression *array, checker::Type *param)
{
    // NOTE (mmartin): This needs a complete solution
    if (array->PreferredType() != nullptr) {
        return;
    }

    if (param->IsUnionType()) {
        for (checker::Type *typeOfUnion : param->AsUnionType()->ConstituentTypes()) {
            SetArrayParameterType(checker, array, typeOfUnion);
        }
    } else {
        SetArrayParameterType(checker, array, param);
    }
}

static void SetArrayArgumentType(Checker *checker, ir::NewArrayInstanceExpression *array, checker::Type *param)
{
    // NOTE (mmartin): This needs a complete solution
    if (array->PreferredType() != nullptr) {
        return;
    }

    if (!param->IsArrayType()) {
        return;
    }

    auto *elementType = param->AsArrayType()->ElementType();

    auto assignCtx = checker::AssignmentContext(checker->Relation(), array->TypeReference(),
                                                checker::TypeResolver(checker).Resolve(array->TypeReference()),
                                                elementType, array->TypeReference()->Start(), std::nullopt);
    if (assignCtx.IsAssignable()) {
        array->SetPreferredType(param);
    }
}
static void SetArrayArgumentType(Checker *checker, ir::NewMultiDimArrayInstanceExpression *array, checker::Type *param)
{
    // NOTE (mmartin): This needs a complete solution
    if (array->PreferredType() != nullptr) {
        return;
    }
    if (!param->IsArrayType()) {
        return;
    }
    checker::Type *elementType = param->AsArrayType();

    for (size_t i = 0; i < array->Dimensions().size(); i++) {
        if (!elementType->IsArrayType()) {
            return;
        }
        elementType = elementType->AsArrayType()->ElementType();
    }
    auto assignCtx = checker::AssignmentContext(checker->Relation(), array->TypeReference(),
                                                checker::TypeResolver(checker).Resolve(array->TypeReference()),
                                                elementType, array->TypeReference()->Start(), std::nullopt);
    if (assignCtx.IsAssignable()) {
        array->SetPreferredType(param);
    }
}
static bool SetPreferredTypeBeforeValidate(Checker *checker, ir::Expression *argument, Type *paramType, bool isRestParam = false);

static bool ValidateSignatureRestParams(Checker *checker, Signature const *substitutedSig,
                                        const ArenaVector<ir::Expression *> &arguments)
{
    size_t const argumentCount = arguments.size();
    auto const commonArity = std::min(substitutedSig->ArgCount(), argumentCount);
    auto restParamType = substitutedSig->RestVar()->TsType();
    if (restParamType->IsTupleType()) {
        // A fixed rest tuple describes positional parameters, just as it does
        // in arrow subtyping and the generated invoke adapter. A single tuple
        // spread supplies the same positions through the existing spread path.
        bool tupleSpread = argumentCount == commonArity + 1U && arguments.back()->IsSpreadElement();
        bool hasSpread = std::any_of(arguments.begin() + commonArity, arguments.end(),
                                     [](auto *argument) { return argument->IsSpreadElement(); });
        if ((!tupleSpread && hasSpread) ||
            (!tupleSpread && argumentCount - commonArity != restParamType->AsTupleType()->GetTupleSize())) {
            return false;
        }
    }

    for (size_t index = commonArity; index < argumentCount; ++index) {
        auto &argument = arguments[index];
        auto *preferredType = restParamType->IsTupleType()
                                  ? (argument->IsSpreadElement()
                                         ? restParamType
                                         : restParamType->AsTupleType()->GetTypeAtIndex(index - commonArity))
                                  : checker->GetElementTypeOfArray(restParamType);
        if (!SetPreferredTypeBeforeValidate(checker, argument, preferredType, true)) {
            return false;
        }

        if (!argument->IsSpreadElement()) {
            if (!IsValidRestArgument(checker, argument, substitutedSig, index)) {
                return false;
            }
            continue;
        }

        if (!ValidateSpreadRestArgument(checker, argument, substitutedSig, index)) {
            return false;
        }
    }

    return true;
}

bool IsSignatureAccessible(Signature const *sig, ObjectType *containingClass, TypeRelation *relation)
{
    // NOTE(vivienvoros): this check can be removed if signature is implicitly declared as public according to the
    // spec.
    if (!sig->HasSignatureFlag(SignatureFlags::PUBLIC | SignatureFlags::PROTECTED | SignatureFlags::PRIVATE)) {
        return true;
    }

    if (sig->HasSignatureFlag(SignatureFlags::PUBLIC) || sig->Owner() == containingClass ||
        (sig->HasSignatureFlag(SignatureFlags::PROTECTED) && relation->IsSubtypeOf(containingClass, sig->Owner()))) {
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
    checker->InferTypesForLambda(lambda, subParameterType->AsArrowType()->ArrowSignature());

    return true;
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
static bool CheckLambdaTypeAnnotation(Checker *checker, ir::ParameterExpression *param,
                                      ir::ArrowFunctionExpression *const arrowFuncExpr, Type *const parameterType)
{
    ir::AstNode *typeAnnotation = param->Ident()->TypeAnnotation();
    if (typeAnnotation->IsTypeReference()) {
        typeAnnotation = util::Helpers::DerefTypeReference(typeAnnotation);
    }
    auto checkInvocable = [&arrowFuncExpr, &parameterType, checker]() {
        arrowFuncExpr->SetPreferredType(parameterType);
        Type *const argumentType = checker->Analyzer().CheckNode(arrowFuncExpr);

        checker::InvocationContext invocationCtx(checker->Relation(), arrowFuncExpr, argumentType, parameterType,
                                                 arrowFuncExpr->Start(), std::nullopt);
        return invocationCtx.IsInvocable();
    };

    //  process `single` type as usual.
    if (!typeAnnotation->IsUnionType()) {
        // #22952: infer optional parameter heuristics
        auto nonNullishParam = param->IsOptional() ? checker->GetNonNullishType(parameterType) : parameterType;
        ES2PANDA_ASSERT(nonNullishParam != nullptr);
        if (!nonNullishParam->IsArrowType()) {
            checker->Analyzer().CheckNode(arrowFuncExpr);
            return true;
        }

        return CheckLambdaInfer(checker, typeAnnotation, arrowFuncExpr, nonNullishParam) && checkInvocable();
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
        return checker->Relation()->IsSubtypeOf(argumentType, parameterType);
    }

    const auto typeAnnsOfUnion = typeAnnotation->AsUnionType()->Types();
    const auto typeParamOfUnion = parameterType->AsUnionType()->ConstituentTypes();
    for (size_t ix = 0; ix < typeAnnsOfUnion.size(); ++ix) {
        auto *typeNode = typeAnnsOfUnion[ix];
        auto *paramNode = typeParamOfUnion[ix];

        if (CheckLambdaInfer(checker, typeNode, arrowFuncExpr, paramNode) && checkInvocable()) {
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

static bool ResolveLambdaArgumentType(Checker *checker, Signature const *signature, size_t paramPosition,
                                      std::pair<ir::Expression *, size_t> argumentInfo)
{
    auto [argument, argumentPosition] = argumentInfo;
    if (!argument->IsArrowFunctionExpression()) {
        return true;
    }

    auto arrowFuncExpr = argument->AsArrowFunctionExpression();
    ir::ScriptFunction *const lambda = arrowFuncExpr->Function();
    // Note: (Issue27688) if lambda is trailing lambda transferred, it must be in recheck.
    // its type was cleared before the check, so here we need recheck it.
    if (!checker->NeedTypeInference(lambda) && !lambda->IsTrailingLambda()) {
        return true;
    }

    arrowFuncExpr->SetTsType(nullptr);
    arrowFuncExpr->SetPreferredType(nullptr);
    auto *const param =
        signature->GetSignatureInfo()->params[paramPosition]->Declaration()->Node()->AsParameterExpression();
    Type *const parameterType = signature->Params()[paramPosition]->TsType();

    bool rc = CheckLambdaTypeAnnotation(checker, param, arrowFuncExpr, parameterType);
    if (!rc) {
        Type *const argumentType = checker->Analyzer().CheckNode(arrowFuncExpr);
        checker->LogError(diagnostic::TYPE_MISMATCH_AT_IDX, {argumentType, parameterType, argumentPosition + 1},
                          arrowFuncExpr->Start());
        rc = false;
    }
    return rc;
}

static bool TypeInference(Checker *checker, Signature const *signature, const ArenaVector<ir::Expression *> &arguments,
                          CallMode inferenceFlags)
{
    bool typeConsistent = true;
    auto const argumentCount = arguments.size();
    auto const minArity = std::min(signature->ArgCount(), argumentCount);

    for (size_t idx = 0U; idx < minArity; ++idx) {
        auto const &argument = arguments[idx];

        if (idx == argumentCount - 1 && inferenceFlags == CallMode::TRAILING_LAMBDA) {
            continue;
        }

        const bool valid = ResolveLambdaArgumentType(checker, signature, idx, {argument, idx});
        typeConsistent &= valid;
    }

    return typeConsistent;
}

void Checker::LogSignatureMismatch(Span<Signature const *const> signatures,
                                   const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                                   std::string_view signatureKind)
{
    if (!arguments.empty() && !signatures.Empty()) {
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
                msg += checker::TypePrinter::ToString(argumentType);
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

static bool TrailingLambdaTypeInference(Checker *checker, Signature const *signature,
                                        const ArenaVector<ir::Expression *> &arguments)
{
    if (arguments.empty() || signature->GetSignatureInfo()->params.empty()) {
        return false;
    }
    ES2PANDA_ASSERT(arguments.back()->IsArrowFunctionExpression());
    const size_t lastParamPos = signature->GetSignatureInfo()->params.size() - 1;

    return ResolveLambdaArgumentType(checker, signature, lastParamPos, {arguments.back(), arguments.size() - 1});
}

static ArenaVector<ir::Expression *> ExtendArgumentsWithFakeLamda(
    Checker *checker, ir::CallExpression *callExpr, const ArenaVector<ir::Expression *> &arguments);
static void TransformTraillingLambda(Checker *checker, ir::CallExpression *callExpr, Signature const *sig,
                                    size_t suppliedArgumentCount);
static void EnsureValidCurlyBrace(Checker *checker, ir::CallExpression *callExpr);

Signature const *Checker::ResolveConstructExpression(ObjectType *type, ir::NewClassInstanceExpression *expr)
{
    const ArenaVector<ir::Expression *> &arguments = expr->GetArguments();
    auto *var = type->GetProperty(this, compiler::Signatures::CONSTRUCTOR_NAME, PropertySearchFlags::SEARCH_STATIC_METHOD);
    auto const &signatures = var != nullptr && var->TsType()->IsMethodType()
                                 ? var->TsType()->AsMethodType()->CallSignatures()
                                 : type->ConstructSignatures(this);
    auto match =
        MatchOrderSignatures(Span<Signature const *const>(signatures), arguments, expr, CallMode::NORMAL, "construct");
    return match ? match->applied : nullptr;
}

static bool CheckRestParamOverload(Signature const *funcSig, Signature const *overloadSig, TypeRelation *relation, bool checkReturn)
{
    if (std::abs(static_cast<int32_t>(funcSig->ArgCount() - overloadSig->ArgCount())) != 1) {
        return true;
    }
    if (checkReturn && !relation->IsIdenticalTo(funcSig->ReturnType(), overloadSig->ReturnType())) {
        return true;
    }

    for (size_t idx = 0; idx < std::min(funcSig->ArgCount(), overloadSig->ArgCount()); ++idx) {
        if (!relation->IsIdenticalTo(funcSig->Params()[idx]->TsType(), overloadSig->Params()[idx]->TsType())) {
            return true;
        }
    }

    auto isLastParamIdentical = [relation](Signature const *withRest, Signature const *withArray) {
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

bool Checker::CheckIdenticalOverloads(MethodType *func, MethodType *overload,
                                      const ir::MethodDefinition *const currentFunc, bool omitSameAsm,
                                      bool checkReturn)
{
    // Don't necessary to check overload for invalid functions
    if (func->Name().Is(ERROR_LITERAL)) {
        ES2PANDA_ASSERT(IsAnyError());
        return false;
    }

    auto *funcSig = func->CallSignatures()[0];
    auto *overloadSig = overload->CallSignatures()[0];
    if ((checkReturn ? checker::SignatureIsIdenticalTo(Relation(), funcSig, overloadSig)
                     : checker::SignatureParametersIdentical(Relation(), funcSig, overloadSig)) &&
        funcSig->GetSignatureInfo()->restVar == overloadSig->GetSignatureInfo()->restVar) {
        LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {overload->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    if (funcSig->HasRestParameter() != overloadSig->HasRestParameter() &&
        !CheckRestParamOverload(funcSig, overloadSig, Relation(), checkReturn)) {
        LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {overload->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    if (!HasSameAssemblySignatures(this, func, overload, checkReturn)) {
        return false;
    }

    if (!omitSameAsm) {
        LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {func->Name().Utf8()}, currentFunc->Start());
        return false;
    }

    return true;
}

static bool IsOverridableIn(Signature const *signature)
{
    if (signature->HasSignatureFlag(SignatureFlags::PRIVATE)) {
        return false;
    }

    if (signature->HasSignatureFlag(SignatureFlags::PUBLIC)) {
        return true;
    }

    return signature->HasSignatureFlag(SignatureFlags::PROTECTED);
}

static bool IsMethodOverridesOther(Checker *checker, Signature const *base, Signature const *derived)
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
        if (checker::SignatureParametersCanOverride(checker->Relation(), base, derived)) {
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

static OverrideErrorCode CheckOverride(Checker *checker, Signature const *signature, Signature const *other)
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

Signature const *Checker::AdjustForTypeParameters(Signature const *source, Signature const *target)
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

static void ReportOverrideError(Checker *checker, Signature const *signature, Signature const *overriddenSignature,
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

using OverrideMap = std::unordered_map<ir::ScriptFunction const *, std::vector<ir::ScriptFunction const *>>;

static bool CheckOverride(Checker *checker, OverrideMap &overrides, Signature const *signature, ObjectType *site)
{
    PropertySearchFlags flags =
        PropertySearchFlags::SEARCH_METHOD | PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION;
    auto *target = site->GetProperty(checker, signature->Function()->Id()->Name(), flags);
    bool isOverridingAnySignature = false;

    if (target == nullptr || target->TsType() == nullptr || target->TsType()->IsTypeError()) {
        return isOverridingAnySignature;
    }

    for (auto *it : target->TsType()->AsMethodType()->CallSignatures()) {
        bool typeParamError = false;
        if (!checker::CheckTypeParameterConstraints(checker->Relation(),
                                                    Span<Type const *const>(signature->TypeParams()),
                                                    Span<Type const *const>(it->TypeParams()))) {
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

        // Function-valued properties can have signatures without method declarations.
        if (signature->HasFunction() && it->HasFunction()) {
            auto &bases = overrides[signature->Function()];
            if (std::find(bases.begin(), bases.end(), it->Function()) == bases.end()) {
                bases.push_back(it->Function());
            }
        }
        isOverridingAnySignature = true;
    }

    return isOverridingAnySignature;
}

bool Checker::Overrides(ir::ScriptFunction const *derived, ir::ScriptFunction const *base) const
{
    auto const &overrides = Queries().overrides_;
    auto it = overrides.find(derived);
    return it != overrides.end() && std::find(it->second.begin(), it->second.end(), base) != it->second.end();
}

static bool CheckInterfaceOverride(Checker *checker, OverrideMap &overrides, ObjectType *interface,
                                   Signature const *signature)
{
    bool isOverriding = CheckOverride(checker, overrides, signature, interface);

    for (auto *const superInterface : interface->Interfaces()) {
        isOverriding |= CheckInterfaceOverride(checker, overrides, superInterface, signature);
    }

    return isOverriding;
}

static bool HasMultipleOverridesOfSameSuperInterfaceMethod(Checker *const checker, ObjectType *const interface,
                                                           Signature const *const first, Signature const *const second,
                                                           Signature const **const conflictingSuperMethod)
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

    for (auto *const base : target->TsType()->AsMethodType()->CallSignatures()) {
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

static bool ShouldSkipOverrideConflictCandidate(Signature const *const current, Signature const *const other)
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

static Signature const *FindConflictingSuperInterfaceMethod(Checker *const checker, ObjectType *const owner,
                                                      Signature const *const signature, Signature const *const other)
{
    Signature const *conflictingSuperMethod = nullptr;
    for (auto *const superInterface : owner->Interfaces()) {
        if (HasMultipleOverridesOfSameSuperInterfaceMethod(checker, superInterface, signature, other,
                                                           &conflictingSuperMethod)) {
            return conflictingSuperMethod != nullptr ? conflictingSuperMethod : other;
        }
    }
    return nullptr;
}

static void ReportMultipleInterfaceOverrideConflict(Checker *const checker, Signature const *const signature,
                                                    Signature const *const other, Signature const *const conflictingSuperMethod)
{
    checker->LogError(diagnostic::CONFLICTING_INTERFACE_OVERRIDE_OF_SAME_SUPER_METHOD,
                      {signature->Function()->Id()->Name(), signature, signature->Owner(), signature->Owner(),
                       other->Function()->Id()->Name(), other, other->Owner(),
                       conflictingSuperMethod->Function()->Id()->Name(), conflictingSuperMethod,
                       conflictingSuperMethod->Owner()},
                      signature->Function()->Start());
}

static bool CheckMultipleInterfaceOverrides(Checker *const checker, Signature const *const signature)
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

    for (auto *const other : target->TsType()->AsMethodType()->CallSignatures()) {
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

void Checker::CheckOverride(Signature const *signature)
{
    ES2PANDA_ASSERT(signature != nullptr);
    Queries().overrides_.erase(signature->Function());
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
        isOverriding |= CheckInterfaceOverride(this, Queries().overrides_, interface, signature);
    }

    ObjectType *iter = owner->SuperType();
    while (iter != nullptr) {
        isOverriding |= checker::CheckOverride(this, Queries().overrides_, signature, iter);

        for (auto *const interface : iter->Interfaces()) {
            isOverriding |= CheckInterfaceOverride(this, Queries().overrides_, interface, signature);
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

Signature const *Checker::GetSignatureFromMethodDefinition(const ir::MethodDefinition *methodDef)
{
    if (methodDef->TsType()->IsTypeError()) {
        return nullptr;
    }
    ES2PANDA_ASSERT_POS(methodDef->TsType() && methodDef->TsType()->IsMethodType(), methodDef->Start());
    for (auto *it : methodDef->TsType()->AsMethodType()->CallSignatures()) {
        if (it->Function() == methodDef->Function()) {
            return it;
        }
    }

    return nullptr;
}

static bool NeedToVerifySignatureVisibility(Checker *checker, Signature const *signature, const lexer::SourcePosition &pos)
{
    if (signature == nullptr) {
        checker->LogError(diagnostic::SIG_UNAVAILABLE, {}, pos);
        return false;
    }

    return (checker->Analyzer().State().Status() & CheckerStatus::IGNORE_VISIBILITY) == 0U &&
           (signature->HasSignatureFlag(SignatureFlags::PRIVATE) ||
            signature->HasSignatureFlag(SignatureFlags::PROTECTED));
}

void Checker::ValidateSignatureAccessibility(ObjectType *callee, Signature const *signature, const lexer::SourcePosition &pos,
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

bool Checker::IsReturnTypeSubstitutable(Signature const *const s1, Signature const *const s2)
{
    auto *const r1 = ResolveInferredReturnType(this, s1)->ReturnType();
    auto *const r2 = ResolveInferredReturnType(this, s2)->ReturnType();

    // A method declaration d1 with return type R1 is return-type-substitutable for another method d2 with return
    // type R2 if any of the following is true:

    if (r1->IsNeverType()) {
        return true;
    }

    // - If R1 is a primitive type then R2 is identical to R1.
    if (r1->IsPrimitiveType() || r2->IsPrimitiveType()) {
        return Relation()->IsIdenticalTo(r2, r1);
    }

    auto const hasThisReturnType = [](Signature const *s) {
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
    return Relation()->IsSubtypeOf(r1, r2);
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

static ir::ScriptFunction *CreateLambdaFunction(Checker *checker, ir::BlockStatement *trailingBlock, Signature const *sig)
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

static void TransformTraillingLambda(Checker *checker, ir::CallExpression *callExpr, Signature const *sig,
                                    size_t suppliedArgumentCount)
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
    auto missingArgs = sig->Params().size() - suppliedArgumentCount;
    for (size_t i = 0; i < missingArgs - 1; ++i) {
        auto undefArg = checker->Allocator()->New<ir::UndefinedLiteral>();
        ES2PANDA_ASSERT(undefArg != nullptr);
        undefArg->SetTsType(checker->GlobalUndefinedType());
        callExpr->Arguments().push_back(undefArg);
        undefArg->SetParent(callExpr);
    }
    callExpr->Arguments().push_back(arrowFuncNode);
}

static ArenaVector<ir::Expression *> ExtendArgumentsWithFakeLamda(
    Checker *checker, ir::CallExpression *callExpr, const ArenaVector<ir::Expression *> &arguments)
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

    ArenaVector<ir::Expression *> fakeArguments = arguments;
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
    // Compare emitted signature keys, including error-recovery spellings. This
    // collision check is not a relation proof: invalid types never prove one.
    RuntimeTypeQuery query(sig1->Domain());
    sig2->CheckDomain(sig1->Domain());
    if (returnTypeCheck) {
        if (query.Get(sig1->ReturnType()).name != query.Get(sig2->ReturnType()).name) {
            return false;
        }
    }

    if (sig1->ArgCount() != sig2->ArgCount()) {
        return false;
    }

    for (size_t ix = 0U; ix < sig1->Params().size(); ++ix) {
        if (query.Get(sig1->Params()[ix]->TsType()).name != query.Get(sig2->Params()[ix]->TsType()).name) {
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

    return query.Get(rv1->TsType()).name == query.Get(rv2->TsType()).name;
}

static bool HasSameAssemblySignatures(Checker *checker, MethodType const *const func1, MethodType const *const func2,
                                      bool returnTypeCheck) noexcept
{
    for (auto const *sig1 : func1->CallSignatures()) {
        for (auto const *sig2 : func2->CallSignatures()) {
            if (checker->HasSameAssemblySignature(sig1, sig2, returnTypeCheck)) {
                return true;
            }
        }
    }
    return false;
}

// LEGACY: trailing-block resolution still creates and rewrites lambda syntax in
// the checker. This path needs lowering ownership before body-flow integration;
// the match record does not make its speculative AST transformations sound.
static std::optional<SignatureMatch> ResolveTrailingLambda(Checker *checker, Span<Signature const *const> signatures,
                                                           const ArenaVector<ir::Expression *> &suppliedArguments,
                                                           ir::CallExpression *callExpr);

std::optional<SignatureMatch> Checker::FirstMatchSignatures(Span<Signature const *const> signatures,
                                                            const ArenaVector<ir::Expression *> &arguments,
                                                            ir::CallExpression *expr)
{
    auto callMode =
        IsOverloadDeclaration(expr->Callee()) ? CallMode::OVERLOAD : CallMode::NORMAL;

    if (expr->TrailingBlock() == nullptr) {
        return MatchOrderSignatures(signatures, arguments, expr, callMode);
    }

    return ResolveTrailingLambda(this, signatures, arguments, expr);
}

static void CleanArgumentsInformation(Checker *checker, const ArenaVector<ir::Expression *> &arguments)
{
    if (arguments.empty()) {
        return;
    }
    for (auto *argument : arguments) {
        checker->Analyzer().DiscardUnreachableChecks(argument);
        argument->CleanCheckInformation();
    }
}

static void LogOverloadMismatch(Checker *checker, util::StringView callName,
                                const ArenaVector<ir::Expression *> &arguments, const lexer::SourcePosition &pos,
                                std::string_view signatureKind);

static std::optional<SignatureMatch> ValidateOrderSignature(
    Checker *checker, std::tuple<Signature const *, const ir::TSTypeParameterInstantiation *, CallMode, bool> info,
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
    if (expr->IsCallExpression() && expr->AsCallExpression()->Callee()->TsType()->IsMethodType() &&
        !expr->AsCallExpression()->Callee()->TsType()->IsArrowType()) {
        return expr->AsCallExpression()->Callee()->TsType()->AsMethodType()->Name();
    }
    if (expr->IsNewClassInstanceExpression() && expr->AsNewClassInstanceExpression()->TsType()->IsObjectType()) {
        return checker::RuntimeTypeQuery(expr->AsNewClassInstanceExpression()->TsType()->AsObjectType()->Domain())
            .Get(expr->AsNewClassInstanceExpression()->TsType()->AsObjectType())
            .name;
    }
    return util::StringView("");
}

std::optional<SignatureMatch> Checker::MatchOrderSignatures(Span<Signature const *const> signatures,
                                                            const ArenaVector<ir::Expression *> &arguments,
                                                            const ir::Expression *expr, CallMode validateFlags,
                                                            std::string_view signatureKind)
{
    Signature const *notVisibleSignature = nullptr;
    std::vector<bool> argTypeInferenceRequired = FindTypeInferenceArguments(arguments);

    const ir::TSTypeParameterInstantiation *typeArguments =
        expr->IsCallExpression() ? expr->AsCallExpression()->TypeParams() : nullptr;

    const lexer::SourcePosition &pos = expr->Start();
    auto const signaturesNumber = signatures.Size();

    for (std::size_t i = 0U; i < signaturesNumber;) {
        auto *sig = signatures[i];
        bool const reportErrorsWhileChecking = signaturesNumber == ++i;

        if (notVisibleSignature != nullptr && !IsSignatureAccessible(sig, Analyzer().State().ContainingClass(), Relation())) {
            continue;
        }
        auto match =
            ValidateOrderSignature(this, std::make_tuple(sig, typeArguments, validateFlags, reportErrorsWhileChecking),
                                   arguments, expr->Range(), argTypeInferenceRequired);
        if (!match.has_value()) {
            if (!reportErrorsWhileChecking) {
                CleanArgumentsInformation(this, arguments);
            }
            continue;
        }
        if (notVisibleSignature == nullptr && !IsSignatureAccessible(sig, Analyzer().State().ContainingClass(), Relation())) {
            if (!reportErrorsWhileChecking) {
                CleanArgumentsInformation(this, arguments);
            }
            notVisibleSignature = match->applied;
        } else {
            return match;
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
            LogSignatureMismatch(Span<Signature const *const>(signatures), arguments, pos, signatureKind);
        }
    }

    return std::nullopt;
}

static bool ValidateOrderSignatureRequiredParams(Checker *checker, Signature const *substitutedSig,
                                                 const ArenaVector<ir::Expression *> &arguments, CallMode flags,
                                                 const std::vector<bool> &argTypeInferenceRequired);

static SignatureMatch CompleteSignatureMatch(Checker *checker, Signature const *source, Signature const *applied,
                                              Substitution const &substitution)
{
    auto *completed = ResolveInferredReturnType(checker, source);
    if (completed != source) {
        applied = completed->ApplyTypeArguments(checker->Relation(), &substitution);
    }
    Span<Type *const> arguments;
    if (!source->TypeParams().empty()) {
        auto *resolved = checker->Allocator()->New<ArenaVector<Type *>>(checker->Allocator()->Adapter());
        resolved->reserve(source->TypeParams().size());
        for (auto *parameter : source->TypeParams()) {
            auto found = substitution.find(parameter->AsTypeParameter());
            ES2PANDA_ASSERT(found != substitution.end());
            resolved->push_back(found->second);
        }
        arguments = {resolved->data(), resolved->size()};
    }
    return {source, applied, arguments};
}

// Infer from completed operand types, never by revisiting source expressions.
// The ordinary contextual call check remains the sole owner of expression
// inference and conversions; each other receiver gets its own application.
static std::optional<Substitution> InferCheckedCallArguments(Checker *checker, Signature const *signature,
                                                            Span<Type *const> arguments, ir::CallExpression const *call)
{
    if (signature->TypeParams().empty()) {
        return Substitution {};
    }
    auto *relation = checker->Relation();
    auto renaming = RenameParameters(checker, signature);
    auto *fresh = signature->Substitute(relation, &renaming);
    Substitution substitution;
    ArgumentConstraints constraints(checker, fresh->TypeParams(), substitution);
    for (size_t i = 0; i < arguments.Size(); ++i) {
        bool const spread = call->Arguments()[i]->IsSpreadElement();
        auto *parameter = GetParamTypeForArgument(fresh, checker, fresh->GetSignatureInfo(), i, spread);
        if (parameter == nullptr) {
            return std::nullopt;
        }
        auto *argument = arguments[i];
        if (spread && fresh->RestVar() != nullptr && util::Helpers::IsArrayType(fresh->RestVar()->TsType())) {
            argument = checker->GetElementTypeOfSpreadType(argument);
        }
        if (!constraints.Add(parameter, argument)) {
            return std::nullopt;
        }
    }
    auto solution = constraints.Resolve();
    if (!solution.has_value() || !solution->satisfiesConstraints) {
        return std::nullopt;
    }
    auto &inferred = solution->arguments;
    for (auto *parameter : fresh->TypeParams()) {
        auto *binder = parameter->AsTypeParameter();
        if (inferred.count(binder) != 0) {
            continue;
        }
        auto *fallback = binder->GetDefaultType();
        if (fallback == nullptr ||
            !InferTypeArguments(checker, fresh->TypeParams(), binder, fallback->Substitute(relation, &inferred),
                                &inferred)) {
            return std::nullopt;
        }
    }
    if (!ResolveInferredArguments(checker, fresh, &inferred, call->Start()) ||
        !CompleteInferredConstraints(checker, &inferred, call->Start())) {
        return std::nullopt;
    }
    return ComposeTemporarySubstitution(checker, &renaming, &inferred);
}

// A context is chosen only to type source expressions. It is not a synthetic
// common signature or a proof that the union call is applicable. Completed
// operands must still satisfy every independently applied declaration below.
static bool CanContextualizeUnionCall(Checker *checker, Signature const *candidate, Signature const *other,
                                      ir::CallExpression const *call)
{
    if (!other->TypeParams().empty()) {
        if (candidate->TypeParams().empty()) {
            // A concrete context can supply values for subsequent inference.
            return true;
        }
        if (!CheckOverrideTypeParameters(checker, Span<Type const *const>(other->TypeParams()),
                                         Span<Type const *const>(candidate->TypeParams()))) {
            return false;
        }
        other = checker->AdjustForTypeParameters(candidate, other);
        ES2PANDA_ASSERT(other != nullptr);
    } else if (!candidate->TypeParams().empty()) {
        return false;
    }
    size_t const count = call->Arguments().size() + (call->TrailingBlock() != nullptr ? 1U : 0U);
    if (count < candidate->MinArgCount() || (!candidate->HasRestParameter() && count > candidate->ArgCount())) {
        return false;
    }
    for (size_t i = 0; i < count; ++i) {
        bool const spread = i < call->Arguments().size() && call->Arguments()[i]->IsSpreadElement();
        auto *input = GetParamTypeForArgument(candidate, checker, candidate->GetSignatureInfo(), i, spread);
        auto *required = GetParamTypeForArgument(other, checker, other->GetSignatureInfo(), i, spread);
        if (input == nullptr || required == nullptr || !checker->Relation()->IsSubtypeOf(input, required)) {
            return false;
        }
    }
    return true;
}

struct UnionCallApplication final {
    size_t const group;
    Signature const *const source;
    Signature const *const applied;
    Substitution substitution;
};

static bool ValidateCheckedCallArity(Checker *checker, Signature const *signature, ir::CallExpression const *call)
{
    if (!ValidateRestParameter(checker, signature, call->Arguments(), call->Start(), CallMode::NORMAL)) {
        return false;
    }
    if (!signature->HasRestParameter() || !signature->RestVar()->TsType()->IsTupleType()) {
        return true;
    }
    auto const count = call->Arguments().size();
    bool const tupleSpread = count == signature->ArgCount() + 1U && call->Arguments().back()->IsSpreadElement();
    auto const prefixCount = std::min(count, signature->ArgCount());
    return tupleSpread || count - prefixCount == signature->RestVar()->TsType()->AsTupleType()->GetTupleSize();
}

static bool AcceptsCheckedArguments(Checker *checker, Signature const *signature, Span<Type *const> arguments,
                                    ir::CallExpression const *call)
{
    if (!ValidateCheckedCallArity(checker, signature, call)) {
        return false;
    }
    for (size_t i = 0; i < arguments.Size(); ++i) {
        bool const spread = call->Arguments()[i]->IsSpreadElement();
        if (spread && (signature->RestVar() == nullptr || i < signature->ArgCount())) {
            return false;
        }
        auto *target = GetParamTypeForArgument(signature, checker, signature->GetSignatureInfo(), i, spread);
        auto *operand = arguments[i];
        if (spread && util::Helpers::IsArrayType(signature->RestVar()->TsType())) {
            operand = checker->GetElementTypeOfSpreadType(operand);
        }
        if (target == nullptr || !checker->Relation()->IsAssignableTo(operand, target)) {
            return false;
        }
    }
    return true;
}

// Preserve ordinary overload order using completed operand types. Applicability
// may admit an implicit conversion; agreement between receivers is proved only
// after every group has selected its declaration. Never skip an earlier overload
// merely because a later one would agree with a different receiver's conversion.
static std::optional<UnionCallApplication> SelectCheckedUnionOverload(
    Checker *checker, size_t group, MethodType const *method, Span<Type *const> arguments, ir::CallExpression const *call)
{
    auto const &signatures = method->CallSignatures();
    Signature const *invisible = nullptr;
    for (size_t i = 0; i < signatures.size(); ++i) {
        auto *source = signatures[i];
        InferMatchContext diagnostics(checker, util::DiagnosticType::SEMANTIC, call->Range(), i + 1U == signatures.size());
        auto substitution = call->TypeParams() != nullptr
                                ? BuildExplicitSubstitutionForArguments(checker, source, call->TypeParams()->Params(),
                                                                          call->Start())
                                : InferCheckedCallArguments(checker, source, arguments, call);
        if (!substitution.has_value()) {
            continue;
        }
        auto *applied = source->ApplyTypeArguments(checker->Relation(), &*substitution);
        if (!AcceptsCheckedArguments(checker, applied, arguments, call)) {
            continue;
        }
        if (!IsSignatureAccessible(source, checker->Analyzer().State().ContainingClass(), checker->Relation())) {
            invisible = source;
            continue;
        }
        return UnionCallApplication {group, source, applied, std::move(*substitution)};
    }
    if (invisible != nullptr) {
        checker->LogError(diagnostic::SIG_INVISIBLE, {invisible->Function()->Id()->Name(), invisible}, call->Start());
    }
    return std::nullopt;
}

static bool ValidateUnionCallInputs(Checker *checker, ir::CallExpression const *call,
                                     std::vector<UnionCallApplication> const &applications,
                                     std::vector<Type *> const &arguments, Signature const *context)
{
    auto *relation = checker->Relation();
    auto *first = applications.front().applied;
    for (auto const &application : applications) {
        auto *signature = application.applied;
        if (!ValidateCheckedCallArity(checker, signature, call)) {
            return false;
        }
        // Rest packing currently precedes union dispatch. Keep one identical
        // applied packet layout; per-receiver packing is a separate lowering
        // change. Parameter conversions and declaration ABI remain distinct.
        if (signature->HasRestParameter() != first->HasRestParameter() ||
            (signature->HasRestParameter() &&
             (signature->ArgCount() != first->ArgCount() ||
              !relation->IsIdenticalTo(signature->RestVar()->TsType(), first->RestVar()->TsType())))) {
            return false;
        }

    }
    for (size_t i = 0; i < arguments.size(); ++i) {
        bool const spread = call->Arguments()[i]->IsSpreadElement();
        if (spread && (first->RestVar() == nullptr || i < first->ArgCount())) {
            return false;
        }
        auto *operand = arguments[i];
        if (spread && util::Helpers::IsArrayType(first->RestVar()->TsType())) {
            operand = checker->GetElementTypeOfSpreadType(operand);
        }
        if (context != nullptr) {
            auto *converted = GetParamTypeForArgument(context, checker, context->GetSignatureInfo(), i, spread);
            ES2PANDA_ASSERT(converted != nullptr);
            bool const shared = std::all_of(applications.begin(), applications.end(), [&](auto const &other) {
                auto *required = GetParamTypeForArgument(other.applied, checker, other.applied->GetSignatureInfo(),
                                                         i, spread);
                return required != nullptr && relation->IsIdenticalTo(converted, required);
            });
            if (shared) {
                operand = converted;
            }
        }
        // The same source operand must satisfy every selected invocation.
        // Identical applied targets share the ordinary checked conversion.
        // Different targets require an unchanged operand via subtyping.
        for (auto const &application : applications) {
            auto *signature = application.applied;
            auto *target = GetParamTypeForArgument(signature, checker, signature->GetSignatureInfo(), i, spread);
            if (target == nullptr || !relation->IsSubtypeOf(operand, target)) {
                return false;
            }
        }
    }
    return true;
}

bool CheckUnionCall(Checker *checker, ir::CallExpression *call,
                     Span<std::pair<Type *, MethodType *> const> methods)
{
    ES2PANDA_ASSERT(call != nullptr && !methods.Empty());
    if (call->TypeParams() != nullptr) {
        // Resolve source type arguments once with their diagnostics enabled.
        // Candidate-specific bound failures below must not swallow an error
        // by caching a TypeError on the shared source annotation.
        for (auto *argument : call->TypeParams()->Params()) {
            if (ContainsTypeError(TypeResolver(checker).Resolve(argument))) {
                return false;
            }
        }
    }
    std::vector<UnionCallApplication> candidates;
    auto *relation = checker->Relation();
    for (size_t group = 0; group < methods.Size(); ++group) {
        auto const &signatures = methods[group].second->CallSignatures();
        if (!signatures.empty() && std::none_of(signatures.begin(), signatures.end(), [&](auto *signature) {
                return IsSignatureAccessible(signature, checker->Analyzer().State().ContainingClass(), relation);
            })) {
            // An inaccessible group cannot admit this call. Use the ordinary
            // diagnostic path once, preserving its argument context; an
            // unannotated lambda must not acquire an invented inference error.
            checker->FirstMatchSignatures(Span<Signature const *const>(signatures), call->Arguments(), call);
            return false;
        }
        for (auto *source : signatures) {
            if (!IsSignatureAccessible(source, checker->Analyzer().State().ContainingClass(), relation)) {
                continue;
            }
            InferMatchContext diagnostics(checker, util::DiagnosticType::SEMANTIC, call->Range(), false);
            Substitution substitution;
            if (call->TypeParams() != nullptr) {
                auto explicitArguments = BuildExplicitSubstitutionForArguments(checker, source,
                                                                                call->TypeParams()->Params(), call->Start());
                if (!explicitArguments.has_value()) {
                    continue;
                }
                substitution = std::move(*explicitArguments);
            }
            auto *input = call->TypeParams() != nullptr ? source->ApplyTypeArguments(relation, &substitution) : source;
            candidates.push_back({group, source, input, {}});
        }
    }
    auto context = std::find_if(candidates.begin(), candidates.end(), [&](auto const &candidate) {
        for (size_t group = 0; group < methods.Size(); ++group) {
            if (std::none_of(candidates.begin(), candidates.end(), [&](auto const &other) {
                    return other.group == group && CanContextualizeUnionCall(checker, candidate.applied, other.applied, call);
                })) {
                return false;
            }
        }
        return true;
    });
    std::optional<SignatureMatch> checked;
    size_t const checkedGroup = context != candidates.end() ? context->group : methods.Size();
    if (context != candidates.end()) {
        // LEGACY boundary: ordinary ordered overload resolution still has
        // contextual lambda backtracking and checker-side trailing-block
        // transformations. Invoke it once for one source group. Other receiver
        // selections must not clear/recheck operands or repeat those AST effects.
        auto const &signatures = methods[checkedGroup].second->CallSignatures();
        auto match = checker->FirstMatchSignatures(Span<Signature const *const>(signatures), call->Arguments(), call);
        if (!match.has_value()) {
            return false;
        }
        checked.emplace(*match);
    } else if (call->TrailingBlock() != nullptr) {
        return false;
    }
    std::vector<Type *> arguments;
    arguments.reserve(call->Arguments().size());
    for (auto *argument : call->Arguments()) {
        auto *type = checked.has_value() ? argument->TsType() : checker->Analyzer().CheckNode(argument);
        if (ContainsTypeError(type)) {
            return false;
        }
        if (argument->IsIdentifier() && IsInvalidArgumentAsIdentifier(checker->Scope(), argument->AsIdentifier())) {
            checker->LogError(diagnostic::ARG_IS_CLASS_ID, {}, argument->Start());
            return false;
        }
        arguments.push_back(type);
    }
    std::vector<UnionCallApplication> applications;
    applications.reserve(methods.Size());
    for (size_t group = 0; group < methods.Size(); ++group) {
        if (group == checkedGroup) {
            applications.push_back({group, checked->source, checked->applied, {}});
            continue;
        }
        auto application = SelectCheckedUnionOverload(checker, group, methods[group].second,
                                                       Span<Type *const>(arguments), call);
        if (!application.has_value()) {
            return false;
        }
        applications.push_back(std::move(*application));
    }
    if (!ValidateUnionCallInputs(checker, call, applications, arguments,
                                 checked.has_value() ? checked->applied : nullptr)) {
        return false;
    }
    auto *member = call->Callee()->AsMemberExpression();
    auto publish = [&](UnionCallApplication const &application) {
        auto match = application.group == checkedGroup
                         ? *checked
                         : CompleteSignatureMatch(checker, application.source, application.applied,
                                                    application.substitution);
        member->AddComponentTypeMemberAccessor(methods[application.group].first,
                                               checker->Allocator()->New<SignatureMatch>(match));
        return match.applied;
    };
    size_t const selected = checked.has_value() ? checkedGroup : 0U;
    call->SetSignature(publish(applications[selected]));
    for (size_t i = 0; i < applications.size(); ++i) {
        if (i != selected) {
            publish(applications[i]);
        }
    }
    return true;
}

static std::optional<SignatureMatch> ValidateOrderSignature(
    Checker *checker, std::tuple<Signature const *, const ir::TSTypeParameterInstantiation *, CallMode, bool> info,
    const ArenaVector<ir::Expression *> &arguments, const lexer::SourceRange &range,
    const std::vector<bool> &argTypeInferenceRequired)
{
    auto [baseSignature, typeArguments, flags, reportErrors] = info;

    // When considering overload variants, if the current signature is not matched, do not log TypeError
    InferMatchContext signatureMatchContext(checker, util::DiagnosticType::SEMANTIC, range, reportErrors);

    auto substitution = BuildSignatureSubstitution(checker, info, arguments, range.start);
    if (!substitution.has_value()) {
        return std::nullopt;
    }
    auto *signature = baseSignature->ApplyTypeArguments(checker->Relation(), &substitution.value());

    size_t const argCount = arguments.size();
    auto const hasRestParameter = signature->RestVar() != nullptr;

    if (!ValidateRestParameter(checker, signature, arguments, range.start, flags)) {
        return std::nullopt;
    }

    auto count = std::min(signature->ArgCount(), argCount);
    // Check all required formal parameter(s) first

    if (!ValidateOrderSignatureRequiredParams(checker, signature, arguments, flags, argTypeInferenceRequired) ||
        !signatureMatchContext.ValidMatchStatus()) {
        return std::nullopt;
    }

    // Check rest parameter(s) if any exists
    if (hasRestParameter && (count < argCount || signature->RestVar()->TsType()->IsTupleType()) &&
        (!ValidateSignatureRestParams(checker, signature, arguments) || !signatureMatchContext.ValidMatchStatus())) {
        return std::nullopt;
    }

    // Return inference belongs to the applicable declaration, not every overload
    // considered along the way. Completing an inapplicable recursive overload
    // would incorrectly diagnose a cycle before its parameters reject the call.
    return CompleteSignatureMatch(checker, baseSignature, signature, *substitution);
}

static bool SetPreferredTypeBeforeValidate(Checker *checker, ir::Expression *argument, Type *paramType, bool isRestParam)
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
        SetArrayArgumentType(checker, argument->AsArrayExpression(), paramType);
    }

    if (argument->IsNewArrayInstanceExpression()) {
        SetArrayArgumentType(checker, argument->AsNewArrayInstanceExpression(), paramType);
    }

    if (argument->IsNewMultiDimArrayInstanceExpression()) {
        SetArrayArgumentType(checker, argument->AsNewMultiDimArrayInstanceExpression(), paramType);
    }

    return true;
}

static bool ValidateOrderSignatureInvocationContext(Checker *checker, Signature const *substitutedSig,
                                                    ir::Expression *argument, std::size_t index,
                                                    CallMode flags);

static bool ValidateTypeInferenceRequiredArgument(Checker *checker, Signature const *substitutedSig,
                                                  const ArenaVector<ir::Expression *> &arguments,
                                                  const std::tuple<ir::Expression *, Type *, ir::AstNode *> &argInfo,
                                                  CallMode flags)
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

static bool ValidateOrderSignatureRequiredParams(Checker *checker, Signature const *substitutedSig,
                                                 const ArenaVector<ir::Expression *> &arguments, CallMode flags,
                                                 const std::vector<bool> &argTypeInferenceRequired)
{
    auto commonArity = std::min(arguments.size(), substitutedSig->ArgCount());
    if (flags == CallMode::TRAILING_LAMBDA) {
        if (commonArity == 0) {
            ES2PANDA_ASSERT(substitutedSig->GetSignatureInfo()->params.empty());
            return false;
        }
        commonArity = commonArity - 1;
    }
    for (size_t index = 0; index < commonArity; ++index) {
        auto &argument = arguments[index];
        auto const paramType = checker->GetNonNullishType(substitutedSig->Params()[index]->TsType());
        if (!SetPreferredTypeBeforeValidate(checker, argument, paramType)) {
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

static bool ValidateOrderSignatureInvocationContext(Checker *checker, Signature const *substitutedSig,
                                                    ir::Expression *argument, std::size_t index, CallMode flags)
{
    Type *targetType = substitutedSig->Params()[index]->TsType();

    Type *argumentType = checker->Analyzer().CheckNode(argument);

    if (flags != CallMode::OVERLOAD) {
        InferMatchContext sctx {checker, util::DiagnosticType::SEMANTIC, argument->Range(), false};
        if (!CheckOptionalLambdaFunction(checker, argument, substitutedSig, index)) {
            return false;
        }
    }

    auto const invocationCtx =
        checker::InvocationContext(checker->Relation(), argument, argumentType, targetType, argument->Start(),
                                   {{diagnostic::TYPE_MISMATCH_AT_IDX, {argumentType, targetType, index + 1}}});

    return invocationCtx.IsInvocable();
}

static std::optional<SignatureMatch> ResolvePotentialTrailingLambda(Checker *checker, ir::CallExpression *callExpr,
                                                                    Span<Signature const *const> signatures,
                                                                    ArenaVector<ir::Expression *> &arguments);

static std::optional<SignatureMatch> ResolveTrailingLambda(Checker *checker, Span<Signature const *const> signatures,
                                                           const ArenaVector<ir::Expression *> &suppliedArguments,
                                                           ir::CallExpression *callExpr)
{
    auto arguments = ExtendArgumentsWithFakeLamda(checker, callExpr, suppliedArguments);

    auto sig = ResolvePotentialTrailingLambda(checker, callExpr, signatures, arguments);
    if (sig.has_value()) {
        // Selection uses the explicit argument view, which may include an extension
        // receiver. Keep that view while the existing trailing-lambda transform
        // appends the real lambda and any omitted optional arguments.
        auto const suppliedCount = arguments.size() - 1U;
        auto const originalCount = callExpr->Arguments().size();
        arguments.pop_back();
        TransformTraillingLambda(checker, callExpr, sig->applied, suppliedCount);
        arguments.insert(arguments.end(), callExpr->Arguments().begin() + originalCount, callExpr->Arguments().end());
        TrailingLambdaTypeInference(checker, sig->applied, arguments);
        callExpr->SetIsTrailingCall(true);
        return sig;
    }

    auto fallback = checker->MatchOrderSignatures(signatures, suppliedArguments, callExpr, CallMode::NORMAL);
    if (fallback.has_value()) {
        EnsureValidCurlyBrace(checker, callExpr);
    }

    return fallback;
}

static std::optional<SignatureMatch> ResolvePotentialTrailingLambda(Checker *checker, ir::CallExpression *callExpr,
                                                                    Span<Signature const *const> signatures,
                                                                    ArenaVector<ir::Expression *> &arguments)
{
    auto *trailingLambda = arguments.back()->AsArrowFunctionExpression();
    ArenaVector<Signature const *> normalSig(checker->Allocator()->Adapter());
    ArenaVector<Signature const *> sigContainLambdaWithReceiverAsParam(checker->Allocator()->Adapter());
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

            checker->MatchOrderSignatures(Span<Signature const *const>(sigContainLambdaWithReceiverAsParam), arguments, callExpr,
                                          CallMode::TRAILING_LAMBDA);
        if (signature.has_value() && sctx.ValidMatchStatus()) {
            return signature;
        }
        sigContainLambdaWithReceiverAsParam.clear();
        checker->Analyzer().DiscardUnreachableChecks(trailingLambda);
        trailingLambda->Function()->ClearParams();
    }

    InferMatchContext sctx {checker, util::DiagnosticType::SEMANTIC, callExpr->Range(), false};

    auto signature =
        checker->MatchOrderSignatures(Span<Signature const *const>(normalSig), arguments, callExpr, CallMode::TRAILING_LAMBDA);
    if (!sctx.ValidMatchStatus()) {
        return std::nullopt;
    }
    return signature;
}

std::optional<Substitution> Checker::CheckTypeParamsAndBuildSubstitutionIfValid(
    Signature const *signature, const ArenaVector<ir::TypeNode *> &params, const lexer::SourcePosition &pos)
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
            msg += checker::TypePrinter::ToString(argumentType);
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
