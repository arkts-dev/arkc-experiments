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
#include "checker/conditionFacts.h"
#include "checker/literalValue.h"
#include "checker/queryCacheScope.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/unaryExpression.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdlib>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

// Only local reads without captured replacement writes can describe a binding
// after a predicate. The structured caller supplies all writes across that
// evaluation; it does not yet have value versions for a more precise policy.
static varbinder::Variable const *GetRefinableVariable(ir::Expression const *value, AssignedVariables const &changed)
{
    if (!value->IsIdentifier() || value->TsType() == nullptr || ContainsTypeError(value->TsType())) {
        return nullptr;
    }
    auto *variable = value->AsIdentifier()->Variable();
    if (variable == nullptr || changed.count(variable) != 0 || variable->TsType() == nullptr ||
        variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) || variable->TsType()->IsMethodType()) {
        return nullptr;
    }
    auto *scope = variable->GetScope();
    if (scope != nullptr &&
        (scope->IsGlobalScope() || (scope->Parent() != nullptr && scope->Parent()->IsGlobalScope()))) {
        return nullptr;
    }
    return value->TsType()->IsPrimitiveType() ? nullptr : variable;
}

static std::optional<EqualityRefinement> RefineEqualitySource(Checker *checker, varbinder::Variable const *variable,
                                                               Type *source, Type *tested, bool strict)
{
    if (variable == nullptr || tested == nullptr || ContainsTypeError(tested)) {
        return std::nullopt;
    }
    std::vector<Type const *> aliases;
    while (tested->IsTypeAliasType()) {
        if (std::find(aliases.begin(), aliases.end(), tested) != aliases.end()) {
            return std::nullopt;
        }
        aliases.push_back(tested);
        tested = tested->AsTypeAliasType()->GetTargetType();
        if (tested == nullptr) {
            return std::nullopt;
        }
    }
    auto *relation = checker->Relation();
    if (relation->IsNullishOnly(tested)) {
        // A strict comparison observes one value of the RHS, not every member
        // of its type. A null|undefined marker cannot exclude both on failure.
        if (strict && !relation->IsSubtypeOf(tested, checker->GlobalNullType()) &&
            !relation->IsSubtypeOf(tested, checker->GlobalUndefinedType())) {
            return std::nullopt;
        }
        if (!strict) {
            tested = checker->GlobalUnionUndefinedNull();
        }
    } else if (tested->IsStringLiteralType()) {
        auto *stringOrNil = CreateUnionType(
            checker, {checker->GlobalBuiltinStringType(), checker->GlobalNullType(), checker->GlobalUndefinedType()});
        if (!relation->IsSubtypeOf(source, stringOrNil)) {
            return std::nullopt;
        }
        // The emitted value equality compares String contents. Outside this
        // proven source domain it is not String membership: runtime value
        // equality also compares enum payloads with strings. Do not infer a
        // literal type for an arbitrary Object/Any that happens to compare equal.
    } else {
        return std::nullopt;
    }
    auto *yes = CreateIntersectionType(checker, {source, tested});
    auto *no = CreateDifferenceType(checker, source, tested);
    return EqualityRefinement {variable, yes, no};
}

std::optional<EqualityRefinement> GetEqualityRefinement(Checker *checker, ir::Expression *value, Type *tested, bool strict,
                                                       AssignedVariables const &changed)
{
    auto *variable = GetRefinableVariable(value, changed);
    if (variable == nullptr) {
        return std::nullopt;
    }
    auto refinement = RefineEqualitySource(checker, variable, value->TsType(), tested, strict);
    if (!refinement.has_value()) {
        return std::nullopt;
    }
    if (auto *current = checker->Analyzer().State().GetSmartCast(variable); current != nullptr) {
        if (current->IsPrimitiveType()) {
            return std::nullopt;  // Internal scalar facts do not carry reference membership.
        }
        // Switch compares a saved discriminant. With no intervening replacement,
        // both its checked type and earlier case misses still describe this value.
        refinement->matched = CreateIntersectionType(checker, {refinement->matched, current});
        refinement->unmatched = CreateIntersectionType(checker, {refinement->unmatched, current});
    }
    return refinement;
}

// LEGACY readonly qualification policy. This recursive access-view query still
// belongs to the structured checker; it does not define value-set intersection.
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
        VisitAwaitedConstituents(type->Domain(), type,
                                 [&](auto *member) { readonly = readonly || HasReadonlyAccess(member, visited); });
        return readonly;
    }
    if (!type->IsUnionType() && !type->IsIntersectionType()) {
        return false;
    }
    auto const &members =
        type->IsUnionType() ? type->AsUnionType()->ConstituentTypes() : type->AsIntersectionType()->ConstituentTypes();
    return std::any_of(members.begin(), members.end(),
                       [&](auto *member) { return HasReadonlyAccess(member, visited); });
}

static std::pair<Type *, Type *> NarrowByInstanceof(Checker *checker, Type *source, Type *target, bool diagnostic)
{
    std::set<Type const *> visited;
    bool const canExclude = checker->Relation()->IsCoveredByInstanceof(target, GetInstanceofCheck(checker, target));
    auto *accepted = EffectiveTypeQuery(checker).GetInstanceofUpperBound(target);
    if (ContainsTypeError(accepted)) {
        return {nullptr, nullptr};
    }
    source = checker->GetNormalizedType(source);
    std::vector<Type *> alternatives {source};
    if (source->IsUnionType()) {
        auto const &parts = source->AsUnionType()->ConstituentTypes();
        alternatives.assign(parts.begin(), parts.end());
    }
    auto *relation = checker->Relation();
    auto *never = checker->GlobalNeverType();
    std::vector<Type *> matched;
    for (auto *alternative : alternatives) {
        if (!relation->IsIntersectionSubtypeOf(alternative, accepted, never)) {
            visited.clear();
            auto *tested = HasReadonlyAccess(alternative, visited) ? checker->GetReadonlyType(accepted) : accepted;
            matched.push_back(checker->GetNormalizedType(CreateIntersectionType(checker, {alternative, tested})));
        }
    }
    // Counterfactual member checking on an absent edge uses the tested access
    // view. Executable flow retains the actual empty intersection instead.
    if (diagnostic && matched.empty()) {
        visited.clear();
        matched.push_back(HasReadonlyAccess(source, visited) ? checker->GetReadonlyType(target) : target);
    }
    auto *yes = checker->GetNormalizedType(CreateUnionType(checker, std::move(matched)));
    // Failure excludes every source value known to pass the emitted predicate.
    // Keep the exact residual, including exclusions within one nominal type.
    auto *no = canExclude ? CreateDifferenceType(checker, source, target) : nullptr;
    return {yes, no};
}

// LEGACY precision policy: facts are independent per binding. This loses
// cross-binding disjunctions and does not establish alias/value identities.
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
                                            AssignedVariables const &changed, bool declaredInputs)
{
    if (expression->IsUnaryExpression()) {
        auto *unary = expression->AsUnaryExpression();
        if (unary->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            auto facts = ComputeConditionFacts(checker, unary->Argument(), changed, declaredInputs);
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
            auto left = ComputeConditionFacts(checker, binary->Left(), changed, declaredInputs);
            auto right = ComputeConditionFacts(checker, binary->Right(), changed, declaredInputs);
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
            bool strict = operation == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                          operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
            ConditionFacts facts;
            auto collect = [&](std::optional<EqualityRefinement> const &result) {
                if (result.has_value()) {
                    auto [variable, yes, no] = *result;
                    if (operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                        operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
                        std::swap(yes, no);
                    }
                    facts.emplace(variable, std::make_pair(yes, no));
                }
            };
            auto refine = [&](ir::Expression *operand, Type *target) {
                if (!declaredInputs) {
                    return GetEqualityRefinement(checker, operand, target, strict, changed);
                }
                auto *variable = GetRefinableVariable(operand, changed);
                return variable == nullptr ? std::nullopt
                                           : RefineEqualitySource(checker, variable, variable->TsType(), target, strict);
            };
            collect(refine(value, literal->TsType()));
            collect(refine(literal, value->TsType()));
            return facts;
        }
    }
    if (identifier == nullptr || identifier->TsType() == nullptr || identifier->TsType()->IsTypeError() ||
        (expression->IsBinaryExpression() && (tested == nullptr || tested->IsTypeError()))) {
        return {};
    }
    auto *variable = GetRefinableVariable(identifier, changed);
    if (variable == nullptr) {
        return {};
    }
    auto *source = declaredInputs ? variable->TsType() : identifier->TsType();
    std::pair<Type *, Type *> paths;
    if (tested == nullptr) {
        auto *falsy = checker->Relation()->HasOnlyTruthyNonNullishValues(source)
                          ? CreateIntersectionType(checker, {source, checker->GlobalUnionUndefinedNull()})
                          : nullptr;
        paths = {checker->GetNonNullishType(source), falsy};
    } else {
        paths = NarrowByInstanceof(checker, source, tested, declaredInputs);
    }
    return {{variable, paths}};
}

static std::vector<EqualityRefinement> GetIndependentConditionRefinements(Checker *checker, ir::Expression *expression,
                                                                        bool declaredInputs)
{
    // A fact observed before a write is not a fact about the binding after it.
    // Conservatively discard facts for bindings written anywhere in this condition
    // until flow tracks value versions. Captured mutable bindings are excluded too.
    auto const changed = checker->Analyzer().State().GetReassignedVariablesInNode(expression);
    auto facts = ComputeConditionFacts(checker, expression, changed, declaredInputs);
    std::vector<EqualityRefinement> result;
    for (auto const &[variable, paths] : facts) {
        if (paths.first != nullptr || paths.second != nullptr) {
            result.push_back({variable, paths.first, paths.second});
        }
    }
    return result;
}

// LEGACY checker-side binding rewrites are not transactional. A nested source
// body, an object literal or unresolved trailing block can have its bindings
// completed/replaced during contextual trials. Such functions keep per-query
// write scans. Ordinary bodies retain their bound source tree throughout their
// check, so its immutable write summary can be reused independently of type
// metadata, branch facts or the selected generic substitution. A future source
// scheduling phase should retire this distinction with the remaining rewrites.
static bool HasContextualBindingSyntax(ir::AstNode const *node, ir::ScriptFunction const *root)
{
    if ((node != root && node->IsScriptFunction()) || node->IsArrowFunctionExpression() ||
        node->IsClassDefinition() || node->IsObjectExpression() ||
        (node->IsCallExpression() && node->AsCallExpression()->TrailingBlock() != nullptr)) {
        return true;
    }
    bool found = false;
    node->Iterate([&](auto *child) { found = found || HasContextualBindingSyntax(child, root); });
    return found;
}

ConditionAlias::ConditionAlias(varbinder::Variable const *target, ir::Expression const *value,
                               varbinder::Variable const *valueOrigin, ConditionAlias const *parent,
                               ConditionAlias const *olderBinding)
    : variable(target), initializer(value), origin(valueOrigin), previous(parent), previousBinding(olderBinding),
      depth(parent == nullptr ? 1 : parent->depth + 1)
{
}

// Checking-context owned source inputs, not a cache of flow answers. Contextual
// bodies own fresh contexts; diagnostic snapshots can share an immutable source
// summary. No type or AST node retains this table after that check ends.
struct ConditionInputs final {
    struct Writes final {
        ir::AstNode const *body;
        AssignedVariables variables;
    };
    std::unordered_map<ir::ScriptFunction const *, Writes> writes;
    ConditionAlias const *head {nullptr};
    std::unordered_map<varbinder::Variable const *, ConditionAlias const *> aliases;

    void Synchronize(ConditionAlias const *next)
    {
        // A snapshot change rolls this lookup index to the common prefix and
        // then applies the incoming suffix. No answer or initializer type is
        // cached here; the immutable initialization equations own the facts.
        std::vector<ConditionAlias const *> incoming;
        while (head != next) {
            if (next != nullptr && (head == nullptr || next->depth > head->depth)) {
                incoming.push_back(next);
                next = next->previous;
            } else {
                if (head->previousBinding == nullptr) {
                    aliases.erase(head->variable);
                } else {
                    aliases.insert_or_assign(head->variable, head->previousBinding);
                }
                head = head->previous;
            }
        }
        for (auto position = incoming.rbegin(); position != incoming.rend(); ++position) {
            head = *position;
            aliases.insert_or_assign(head->variable, head);
        }
    }
};

varbinder::Variable const *GetRefinementOrigin(CheckerContext const &state, varbinder::Variable const *variable)
{
    if (variable == nullptr || state.aliases_ == nullptr) {
        return variable;
    }
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    auto &inputs = *state.conditionInputs_;
    inputs.Synchronize(state.aliases_);
    auto found = inputs.aliases.find(variable);
    return found == inputs.aliases.end() ? variable : found->second->origin;
}

// This finite implication domain covers pure predicates of stable local values.
// It does not approximate arbitrary heap equality or decide cast feasibility.
// A variable is stable only when its defining function has no replacement write
// to it, including in nested bodies/defaults, and its binding is not recreated by
// a loop. This deliberately omits mutable-value versions. Formula definitions
// use declared domains only: a prefix refinement must never become a global
// equation for a Boolean initializer. Joins retain common observations, rather
// than pretending that independently joined type covers preserve correlations.
class StableConditions final {
    using Literal = std::ptrdiff_t;
    enum class Predicate : size_t {
        NULL_VALUE,
        UNDEFINED_VALUE,
        TRUTH
    };
    struct ValueTest final {
        Type *target;
        bool instanceOf;
        Literal literal;
    };
    struct BindingPredicates final {
        std::array<Literal, 3> nullish {};
        std::vector<ValueTest> tests;
    };

public:
    StableConditions(Checker *checker, ConditionInputs &inputs) : checker_(checker), inputs_(inputs)
    {
        Clause({TRUE_LITERAL});
    }

    bool Observe(ir::Expression const *expression, bool value)
    {
        auto literal = Build(expression);
        if (!literal.has_value() || *literal == TRUE_LITERAL || *literal == -TRUE_LITERAL) {
            return false;
        }
        Clause({value ? *literal : -*literal});
        return true;
    }

    std::optional<bool> Evaluate(ir::Expression const *expression)
    {
        auto literal = Build(expression);
        if (!literal.has_value() || !Propagate()) {
            return std::nullopt;
        }
        auto value = values_[static_cast<size_t>(std::abs(*literal))];
        return value == 0 ? std::nullopt : std::make_optional((*literal > 0) == (value > 0));
    }

    std::optional<varbinder::Variable const *> InitializedOrigin(varbinder::Variable const *variable,
                                                               ir::Expression const *initializer)
    {
        if (!IsStable(variable)) {
            return std::nullopt;
        }
        if (initializer->IsIdentifier()) {
            auto *source = initializer->AsIdentifier()->Variable();
            if (IsStable(source) && checker_->Relation()->IsIdenticalTo(variable->TsType(), source->TsType())) {
                return Canonical(source);
            }
        }
        if (checker_->MaybeUnboxType(variable->TsType())->IsBooleanType()) {
            return variable;
        }
        return std::nullopt;
    }

    void Refine(bool declaredInputs)
    {
        if (predicates_.empty() || !Propagate()) {
            // An inconsistent path has no runtime execution. Keep the existing
            // diagnostic-recovery types rather than introducing new errors or
            // manufacturing arbitrary memberships from an unreachable state.
            return;
        }
        auto &state = checker_->Analyzer().State();
        // Copies query the origin's refinement lazily. Materializing a separate
        // fact for every visible copy would duplicate state and repeatedly scan
        // unrelated lexical bindings at each predicate.
        for (auto const &[variable, predicates] : predicates_) {
            if (variable->TsType()->IsPrimitiveType()) {
                continue;
            }
            auto *type = declaredInputs ? nullptr : state.GetSmartCast(variable);
            if (type == nullptr) {
                type = variable->TsType();
            }
            if (type->IsPrimitiveType()) {
                continue;
            }
            auto narrow = [&, bindingPredicates = &predicates, binding = variable](Type *source) {
                std::vector<Type *> excluded;
                for (auto predicate : {Predicate::NULL_VALUE, Predicate::UNDEFINED_VALUE}) {
                    auto value = values_[bindingPredicates->nullish[static_cast<size_t>(predicate)]];
                    auto *target = predicate == Predicate::NULL_VALUE ? checker_->GlobalNullType()
                                                                      : checker_->GlobalUndefinedType();
                    if (value > 0) {
                        source = CreateIntersectionType(checker_, {source, target});
                    } else if (value < 0) {
                        excluded.push_back(target);
                    }
                }
                if (!excluded.empty()) {
                    source = CreateDifferenceType(checker_, source, CreateUnionType(checker_, std::move(excluded)));
                }
                for (auto const &test : bindingPredicates->tests) {
                    auto value = values_[static_cast<size_t>(test.literal)];
                    if (value == 0) {
                        continue;
                    }
                    if (test.instanceOf) {
                        auto [yes, no] = NarrowByInstanceof(checker_, source, test.target, declaredInputs);
                        auto *selected = value > 0 ? yes : no;
                        source = selected == nullptr ? source : selected;
                    } else if (auto fact = RefineEqualitySource(checker_, binding, source, test.target, true)) {
                        source = value > 0 ? fact->matched : fact->unmatched;
                    }
                }
                return checker_->GetNormalizedType(source);
            };
            type = narrow(type);
            if (declaredInputs && checker_->Relation()->IsSubtypeOf(type, checker_->GlobalNeverType())) {
                // An absent edge still receives ordinary source diagnostics.
                // Its counterfactual input is the declared type, never bottom.
                type = variable->TsType();
            } else if (!declaredInputs && checker_->Relation()->IsSubtypeOf(type, checker_->GlobalNeverType())) {
                // LEGACY recovery for contradictions not decided by the
                // completed predicate result. This local empty cover supplies
                // no shared execution decision. Keep diagnostic checking in
                // the declared domain; return inference may still retain exits
                // from these unproved arms. Extending predicate evidence must
                // retire this recovery, rather than silently widening flow.
                type = narrow(variable->TsType());
            }
            checker_->ApplySmartCast(variable, type);
        }
    }

private:
    enum class FormulaKind {
        ATOM,
        NEGATION,
        CONJUNCTION,
        DISJUNCTION,
        ALIAS
    };
    struct FormulaStep final {
        ir::Expression const *source;
        FormulaKind kind {FormulaKind::ATOM};
        ir::Expression const *first {nullptr};
        ir::Expression const *second {nullptr};
        std::optional<Literal> value {std::nullopt};
    };

    std::optional<Literal> Build(ir::Expression const *expression)
    {
        if (auto found = expressions_.find(expression); found != expressions_.end()) {
            return found->second;
        }
        // Boolean initializer dependencies form a graph across declarations.
        // An explicit worklist avoids a C++ stack proportional to an alias chain,
        // and memoizes unknown syntax as well as completed pure formulas.
        active_.insert(expression);
        std::vector<FormulaStep> work {Describe(expression)};
        while (!work.empty()) {
            auto const &step = work.back();
            auto *missing = step.first != nullptr && expressions_.count(step.first) == 0 ? step.first
                            : step.second != nullptr && expressions_.count(step.second) == 0 ? step.second
                                                                                             : nullptr;
            if (missing != nullptr) {
                if (active_.insert(missing).second) {
                    work.push_back(Describe(missing));
                } else {
                    expressions_.emplace(missing, std::nullopt);
                }
                continue;
            }
            auto result = step.value;
            if (step.kind == FormulaKind::ALIAS) {
                if (auto value = expressions_.at(step.first); value.has_value()) {
                    result = value;
                }
            } else if (step.kind == FormulaKind::NEGATION) {
                auto value = expressions_.at(step.first);
                result = value.has_value() ? std::make_optional(-*value) : std::nullopt;
            } else if (step.kind == FormulaKind::CONJUNCTION || step.kind == FormulaKind::DISJUNCTION) {
                auto left = expressions_.at(step.first);
                auto right = expressions_.at(step.second);
                result = left.has_value() && right.has_value()
                             ? std::make_optional(Connect(*left, *right, step.kind == FormulaKind::CONJUNCTION))
                             : std::nullopt;
            }
            expressions_.insert_or_assign(step.source, result);
            active_.erase(step.source);
            work.pop_back();
        }
        return expressions_.at(expression);
    }

    bool IsStable(varbinder::Variable const *variable)
    {
        if (variable == nullptr) {
            return false;
        }
        if (auto found = stable_.find(variable); found != stable_.end()) {
            return found->second;
        }
        auto *declaration = variable->Declaration();
        auto *node = declaration->Node();
        auto *function = node != nullptr ? util::Helpers::GetContainingFunction(node) : nullptr;
        auto *scope = variable->GetScope();
        auto *scopeOwner = scope != nullptr ? scope->Node() : nullptr;
        auto *scopeFunction = scopeOwner == nullptr ? nullptr
                              : scopeOwner->IsScriptFunction() ? scopeOwner->AsScriptFunction()
                                                               : util::Helpers::GetContainingFunction(scopeOwner);
        // Cloned/generated declarations must be attached to their actual body.
        // An old declaration node is not evidence about a new binding's writes.
        bool local = scope != nullptr && !scope->IsGlobalScope() && !scope->IsModuleScope() &&
                     (variable->HasFlag(varbinder::VariableFlags::LOCAL) || declaration->IsParameterDecl());
        bool stable = local && function != nullptr && scopeFunction == function && variable->TsType() != nullptr &&
                      !ContainsTypeError(variable->TsType()) && !variable->TsType()->IsMethodType() &&
                      !variable->TsType()->IsExtensionFuncHelperType() &&
                      (declaration->IsLetOrConstDecl() || declaration->IsParameterDecl()) &&
                      !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED);
        // One source declaration inside a loop denotes multiple dynamic values.
        // Source location alone is not a value identity for such bindings.
        for (auto *owner = node; stable && owner != nullptr && owner != function; owner = owner->Parent()) {
            if (owner->IsWhileStatement() || owner->IsDoWhileStatement() || owner->IsForUpdateStatement() ||
                owner->IsForOfStatement()) {
                stable = false;
            }
        }
        if (stable) {
            stable = WritesIn(function).count(variable) == 0;
        }
        stable_.emplace(variable, stable);
        return stable;
    }

    AssignedVariables const &WritesIn(ir::ScriptFunction const *function)
    {
        auto shared = inputs_.writes.find(function);
        if (shared != inputs_.writes.end() && shared->second.body == function->Body()) {
            return shared->second.variables;
        }
        auto local = writes_.find(function);
        if (local != writes_.end()) {
            return local->second;
        }
        auto variables = checker_->Analyzer().State().GetReassignedVariablesInNode(function);
        if (HasContextualBindingSyntax(function, function)) {
            return writes_.emplace(function, std::move(variables)).first->second;
        }
        return inputs_.writes.insert_or_assign(function, ConditionInputs::Writes {function->Body(), std::move(variables)})
            .first->second.variables;
    }

    varbinder::Variable const *Canonical(varbinder::Variable const *variable)
    {
        auto found = inputs_.aliases.find(variable);
        return found == inputs_.aliases.end() ? variable : found->second->origin;
    }

    Literal NewAtom()
    {
        return nextAtom_++;
    }

    void Clause(std::vector<Literal> literals)
    {
        std::sort(literals.begin(), literals.end());
        literals.erase(std::unique(literals.begin(), literals.end()), literals.end());
        if (std::any_of(literals.begin(), literals.end(), [&](auto literal) {
                return std::binary_search(literals.begin(), literals.end(), -literal);
            })) {
            return;
        }
        clauses_.push_back(std::move(literals));
    }

    Literal PredicateFor(varbinder::Variable const *variable, Predicate predicate)
    {
        variable = Canonical(variable);
        auto &binding = predicates_[variable];
        if (binding.nullish[0] == 0) {
            std::array<Literal, 3> literals {NewAtom(), NewAtom(), NewAtom()};
            binding.nullish = literals;
            auto [nullValue, undefinedValue, truth] = literals;
            Clause({-nullValue, -undefinedValue});
            Clause({-truth, -nullValue});
            Clause({-truth, -undefinedValue});
            // False truthiness can be a nonnull zero/false/empty-string value.
            // No converse implication to nullness is valid in this language.
            auto *declared = variable->TsType();
            auto *relation = checker_->Relation();
            for (auto [literal, type] : {std::pair {nullValue, checker_->GlobalNullType()},
                                         std::pair {undefinedValue, checker_->GlobalUndefinedType()}}) {
                if (relation->IsSubtypeOf(declared, type)) {
                    Clause({literal});
                } else if (relation->IsIntersectionSubtypeOf(declared, type, checker_->GlobalNeverType())) {
                    Clause({-literal});
                }
            }
            if (relation->IsNullishOnly(declared)) {
                Clause({nullValue, undefinedValue});
            }
        }
        return binding.nullish[static_cast<size_t>(predicate)];
    }

    std::optional<Literal> PredicateForTest(varbinder::Variable const *variable, Type *target, bool instanceOf)
    {
        if (target->IsMethodType() || target->IsExtensionFuncHelperType()) {
            return std::nullopt;
        }
        variable = Canonical(variable);
        auto &tests = predicates_[variable].tests;
        auto *relation = checker_->Relation();
        for (auto const &test : tests) {
            if (test.instanceOf == instanceOf && relation->IsIdenticalTo(test.target, target)) {
                return test.literal;
            }
        }
        Type *yes = nullptr;
        Type *no = nullptr;
        if (instanceOf) {
            // Use the actual predicate's accepted upper bound for the global
            // equation. A prefix-specific generic restriction is not a fact
            // established by the erased test on every declared source value.
            std::tie(yes, no) = NarrowByInstanceof(checker_, variable->TsType(), target, false);
        } else {
            target = checker_->GetNormalizedType(target);
            if (!target->IsStringLiteralType()) {
                return std::nullopt;
            }
            auto fact = RefineEqualitySource(checker_, variable, variable->TsType(), target, true);
            if (!fact.has_value()) {
                return std::nullopt;
            }
            yes = fact->matched;
            no = fact->unmatched;
        }
        if (yes == nullptr && no == nullptr) {
            return std::nullopt;
        }
        auto literal = NewAtom();
        tests.push_back({target, instanceOf, literal});
        if (yes != nullptr && relation->IsSubtypeOf(yes, checker_->GlobalNeverType())) {
            Clause({-literal});
        }
        if (no != nullptr && relation->IsSubtypeOf(no, checker_->GlobalNeverType())) {
            Clause({literal});
        }
        return literal;
    }

    Literal Connect(Literal left, Literal right, bool conjunction)
    {
        if (left == right) {
            return left;
        }
        if (left == -right) {
            return conjunction ? -TRUE_LITERAL : TRUE_LITERAL;
        }
        if (left == TRUE_LITERAL || left == -TRUE_LITERAL) {
            return conjunction == (left == TRUE_LITERAL) ? right : left;
        }
        if (right == TRUE_LITERAL || right == -TRUE_LITERAL) {
            return conjunction == (right == TRUE_LITERAL) ? left : right;
        }
        if (right < left) {
            std::swap(left, right);
        }
        auto key = std::make_tuple(conjunction, left, right);
        if (auto found = connectives_.find(key); found != connectives_.end()) {
            return found->second;
        }
        auto result = NewAtom();
        connectives_.emplace(key, result);
        if (conjunction) {
            Clause({-result, left});
            Clause({-result, right});
            Clause({result, -left, -right});
        } else {
            Clause({result, -left});
            Clause({result, -right});
            Clause({-result, left, right});
        }
        return result;
    }

    FormulaStep Describe(ir::Expression const *expression)
    {
        FormulaStep step {expression};
        if (auto known = GetLiteralTruthiness(expression); known.has_value()) {
            step.value = *known ? TRUE_LITERAL : -TRUE_LITERAL;
            return step;
        }
        if (expression->IsIdentifier()) {
            varbinder::Variable const *variable = expression->AsIdentifier()->Variable();
            if (!IsStable(variable)) {
                return step;
            }
            variable = Canonical(variable);
            auto alias = inputs_.aliases.find(variable);
            if (alias != inputs_.aliases.end() && checker_->MaybeUnboxType(variable->TsType())->IsBooleanType()) {
                step.kind = FormulaKind::ALIAS;
                step.first = alias->second->initializer;
            }
            step.value = PredicateFor(variable, Predicate::TRUTH);
            return step;
        }
        if (expression->IsUnaryExpression() && expression->AsUnaryExpression()->OperatorType() ==
                                                  lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            step.kind = FormulaKind::NEGATION;
            step.first = expression->AsUnaryExpression()->Argument();
            return step;
        }
        if (!expression->IsBinaryExpression()) {
            return step;
        }
        auto *binary = expression->AsBinaryExpression();
        auto operation = binary->OperatorType();
        if (operation == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ||
            operation == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
            step.kind = operation == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ? FormulaKind::CONJUNCTION
                                                                            : FormulaKind::DISJUNCTION;
            step.first = binary->Left();
            step.second = binary->Right();
            return step;
        }
        if (operation == lexer::TokenType::KEYW_INSTANCEOF) {
            auto *value = binary->Left();
            if (value->IsIdentifier() && IsStable(value->AsIdentifier()->Variable()) &&
                binary->Right()->TsType() != nullptr && !ContainsTypeError(binary->Right()->TsType())) {
                step.value = PredicateForTest(value->AsIdentifier()->Variable(),
                                             const_cast<Type *>(binary->Right()->TsType()), true);
            }
            return step;
        }
        bool strict = operation == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                      operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
        bool negate = operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                      operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
        if (!strict && operation != lexer::TokenType::PUNCTUATOR_EQUAL && !negate) {
            return step;
        }
        auto *value = binary->Left();
        auto *marker = binary->Right();
        if (!value->IsIdentifier()) {
            std::swap(value, marker);
        }
        if (!value->IsIdentifier()) {
            return step;
        }
        auto *variable = value->AsIdentifier()->Variable();
        if (!IsStable(variable)) {
            return step;
        }
        if (!marker->IsNullLiteral() && !marker->IsUndefinedLiteral()) {
            if (marker->TsType() != nullptr && !ContainsTypeError(marker->TsType())) {
                step.value = PredicateForTest(variable, const_cast<Type *>(marker->TsType()), false);
                if (negate && step.value.has_value()) {
                    step.value = -*step.value;
                }
            }
            return step;
        }
        auto result = strict ? PredicateFor(variable, marker->IsNullLiteral() ? Predicate::NULL_VALUE
                                                                             : Predicate::UNDEFINED_VALUE)
                             : Connect(PredicateFor(variable, Predicate::NULL_VALUE),
                                       PredicateFor(variable, Predicate::UNDEFINED_VALUE), false);
        step.value = negate ? -result : result;
        return step;
    }

    bool Propagate()
    {
        values_.resize(static_cast<size_t>(nextAtom_));
        std::vector<std::vector<size_t>> incident(static_cast<size_t>(nextAtom_));
        std::vector<Literal> work;
        for (size_t index = 0; index < clauses_.size(); ++index) {
            for (auto literal : clauses_[index]) {
                incident[static_cast<size_t>(std::abs(literal))].push_back(index);
            }
            if (clauses_[index].size() == 1) {
                work.push_back(clauses_[index].front());
            }
        }
        while (!work.empty()) {
            auto literal = work.back();
            work.pop_back();
            auto atom = static_cast<size_t>(std::abs(literal));
            auto value = literal > 0 ? 1 : -1;
            if (values_[atom] != 0) {
                if (values_[atom] != value) {
                    return false;
                }
                continue;
            }
            values_[atom] = value;
            for (auto index : incident[atom]) {
                bool satisfied = false;
                size_t unknown = 0;
                Literal unit = 0;
                for (auto member : clauses_[index]) {
                    auto assigned = values_[static_cast<size_t>(std::abs(member))];
                    satisfied = satisfied || (member > 0 ? assigned > 0 : assigned < 0);
                    if (assigned == 0) {
                        ++unknown;
                        unit = member;
                    }
                }
                if (!satisfied && unknown == 0) {
                    return false;
                }
                if (!satisfied && unknown == 1) {
                    work.push_back(unit);
                }
            }
        }
        return true;
    }

    Checker *const checker_;
    ConditionInputs &inputs_;
    static constexpr Literal TRUE_LITERAL = 1;
    Literal nextAtom_ {2};
    std::unordered_map<varbinder::Variable const *, BindingPredicates> predicates_;
    std::unordered_map<varbinder::Variable const *, bool> stable_;
    std::unordered_map<ir::ScriptFunction const *, AssignedVariables> writes_;
    std::map<std::tuple<bool, Literal, Literal>, Literal> connectives_;
    std::unordered_map<ir::Expression const *, std::optional<Literal>> expressions_;
    std::unordered_set<ir::Expression const *> active_;
    std::vector<std::vector<Literal>> clauses_;
    std::vector<int> values_;
};

void RecordConditionValue(Checker *checker, ir::Expression *expression)
{
    expression->SetConditionValue(std::nullopt);
    if (expression->TsType() == nullptr || ContainsTypeError(expression->TsType()) ||
        expression->TsType()->IsMethodType() || expression->TsType()->IsExtensionFuncHelperType()) {
        return;
    }
    QueryCacheScope publication;
    auto value = TryResolveConditionalTestValue(checker, expression);
    if (!value.has_value()) {
        auto &state = checker->Analyzer().State();
        if (state.conditionInputs_ == nullptr) {
            state.conditionInputs_ = std::make_shared<ConditionInputs>();
        }
        state.conditionInputs_->Synchronize(state.aliases_);
        StableConditions inference(checker, *state.conditionInputs_);
        for (auto const &condition : state.conditions_) {
            inference.Observe(condition.expression, condition.value);
        }
        value = inference.Evaluate(expression);
    }
    if (publication.IsComplete()) {
        expression->SetConditionValue(value);
    }
}

void RecordInitializedAlias(Checker *checker, varbinder::Variable const *variable, ir::Expression const *initializer)
{
    if (variable == nullptr || variable->TsType() == nullptr || ContainsTypeError(variable->TsType()) ||
        (!initializer->IsIdentifier() && !checker->MaybeUnboxType(variable->TsType())->IsBooleanType())) {
        return;
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    auto &inputs = *state.conditionInputs_;
    inputs.Synchronize(state.aliases_);
    StableConditions inference(checker, inputs);
    auto origin = inference.InitializedOrigin(variable, initializer);
    if (!origin.has_value()) {
        return;
    }
    auto previous = inputs.aliases.find(variable);
    state.aliases_ = checker->Allocator()->New<ConditionAlias>(
        variable, initializer, *origin, state.aliases_, previous == inputs.aliases.end() ? nullptr : previous->second);
    // The origin already describes this successfully copied value. Keeping an
    // independent initializer refinement on the copy could mask a later guard
    // on the origin. Ordinary stores cannot replace either eligible binding.
    if (*origin != variable) {
        state.smartCasts_.erase(variable);
    }
    inputs.Synchronize(state.aliases_);
}

void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value)
{
    // An unselected arm has no executable input. Check its predicate against the
    // declared domain, preserving unrelated lexical facts, instead of imposing
    // an impossible prefix intersection (for example null & String). These
    // counterfactual covers belong only to the disposable diagnostic context.
    // LEGACY: predicate extraction below still uses the independent binding
    // computer. This is diagnostic recovery, never a reachable flow proof.
    auto &state = checker->Analyzer().State();
    state.conditions_.clear();
    for (auto [variable, yes, no] : GetIndependentConditionRefinements(checker, expression, true)) {
        state.RemoveSmartCast(GetRefinementOrigin(state, variable));
        auto *selected = value ? yes : no;
        if (selected != nullptr && checker->Relation()->IsSubtypeOf(selected, checker->GlobalNeverType())) {
            selected = variable->TsType();
        }
        checker->ApplySmartCast(variable, selected);
    }
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    state.conditionInputs_->Synchronize(state.aliases_);
    StableConditions inference(checker, *state.conditionInputs_);
    if (inference.Observe(expression, value)) {
        // Alias implications are valid in this counterfactual declared domain,
        // but prefix observations and prefix-specific type covers are not inputs.
        state.conditions_.push_back({expression, value});
        inference.Refine(true);
    }
}

void ApplyConditionRefinements(Checker *checker, ir::Expression *expression, bool value)
{
    std::optional<std::vector<EqualityRefinement>> diagnosticFacts;
    for (auto [variable, yes, no] : GetIndependentConditionRefinements(checker, expression, false)) {
        auto *selected = value ? yes : no;
        if (selected != nullptr && checker->Relation()->IsSubtypeOf(selected, checker->GlobalNeverType())) {
            // LEGACY empty-edge recovery: the structured controller has no
            // shared edge certificate for every supported predicate. Retain
            // source diagnostics in its declared domain instead of producing
            // spurious member errors from a newly precise, impossible prefix.
            // This does not remove the arm from execution/result computers;
            // their joint graph migration must retire this conservative policy.
            if (!diagnosticFacts.has_value()) {
                diagnosticFacts = GetIndependentConditionRefinements(checker, expression, true);
            }
            auto found = std::find_if(diagnosticFacts->begin(), diagnosticFacts->end(),
                                      [binding = variable](auto const &fact) { return fact.variable == binding; });
            selected = found == diagnosticFacts->end() ? nullptr : value ? found->matched : found->unmatched;
            auto &state = checker->Analyzer().State();
            state.RemoveSmartCast(GetRefinementOrigin(state, variable));
        }
        checker->ApplySmartCast(variable, selected);
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    state.conditionInputs_->Synchronize(state.aliases_);
    StableConditions inference(checker, *state.conditionInputs_);
    if (!inference.Observe(expression, value)) {
        return;
    }
    auto &conditions = checker->Analyzer().State().conditions_;
    // A snapshot records source observations, not solver-local literal numbers.
    // Rebuilding this small implication problem cannot leak a speculative cache
    // from another body, a contextual attempt or an earlier dynamic loop value.
    conditions.erase(std::remove_if(conditions.begin(), conditions.end(), [&](auto const &condition) {
                         return !inference.Observe(condition.expression, condition.value);
                     }),
                     conditions.end());
    ConditionObservation observation {expression, value};
    if (std::find(conditions.begin(), conditions.end(), observation) == conditions.end()) {
        conditions.push_back(observation);
    }
    inference.Refine(false);
}

}  // namespace ark::es2panda::checker
