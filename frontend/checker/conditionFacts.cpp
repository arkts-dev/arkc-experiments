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

#include "checker/checkedOperations.h"
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/decisionDiagram.h"
#include "checker/flowTypes.h"
#include "checker/literalValue.h"
#include "checker/queryCacheScope.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/typeRelation.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <map>
#include <memory>
#include <optional>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <variant>
#include <vector>

namespace ark::es2panda::checker {

// Predicate extraction describes membership of a local value. Publishing the
// result separately requires a proof that replacement writes preserve it.
static varbinder::Variable const *GetRefinableVariable(ir::Expression const *value, AssignedVariables const &changed)
{
    if (!value->IsIdentifier() || value->TsType() == nullptr || ContainsTypeError(value->TsType())) {
        return nullptr;
    }
    auto *variable = value->AsIdentifier()->Variable();
    if (!HasLocalStorage(variable) || changed.count(variable) != 0 || variable->TsType() == nullptr ||
        variable->TsType()->IsMethodType()) {
        return nullptr;
    }
    return value->TsType()->IsPrimitiveType() ? nullptr : variable;
}

static Type *NarrowComparedValue(Checker *checker, Type *source, Type *tested, bool typeOf, bool strict, bool matched)
{
    if (!typeOf) {
        auto compare = matched ? NarrowByEquality : NarrowByInequality;
        return compare(checker, source, tested, strict);
    }
    // A comparison with an enum payload does not give a typeof tag the
    // enum's type. Only a string operand supplies a bound on the tag.
    return checker->Relation()->IsSubtypeOf(tested, checker->GlobalBuiltinStringType())
               ? NarrowByTypeof(checker, source, tested, matched)
               : source;
}

struct ComparedOperand {
    varbinder::Variable const *variable;
    Type *source;
    Type *current;
    bool typeOf;

    Type *Narrow(Checker *checker, Type *tested, bool strict, bool matched) const
    {
        auto *result = NarrowComparedValue(checker, source, tested, typeOf, strict, matched);
        // A switch keeps its original discriminant. Earlier case misses also
        // hold for the binding when no intervening case test has replaced it.
        return current == nullptr ? result : CreateIntersectionType(checker, {result, current});
    }
};

enum class PredicateInput { CURRENT, CHECKED, DECLARED };

static std::optional<ComparedOperand> GetComparedOperand(Checker *checker, ir::Expression const *value, Type *tested,
                                                        AssignedVariables const &changed, PredicateInput input)
{
    if (tested == nullptr || ContainsTypeError(tested) || tested->IsMethodType() || tested->IsExtensionFuncHelperType()) {
        return std::nullopt;
    }
    bool typeOf = value->IsTypeofExpression();
    auto *operand = typeOf ? value->AsTypeofExpression()->Argument() : value;
    auto *variable = GetRefinableVariable(operand, changed);
    if (variable == nullptr || (typeOf && !tested->IsStringLiteralType())) {
        return std::nullopt;
    }
    auto *current = input == PredicateInput::CURRENT ? checker->Analyzer().State().GetSmartCast(variable) : nullptr;
    if (current != nullptr && current->IsPrimitiveType()) {
        return std::nullopt;
    }
    auto *source = input == PredicateInput::DECLARED ? variable->TsType() : const_cast<Type *>(operand->TsType());
    return ComparedOperand {variable, source, current, typeOf};
}

std::optional<EqualityRefinement> GetEqualityRefinement(Checker *checker, ir::Expression *value, Type *tested, bool strict,
                                                       AssignedVariables const &changed)
{
    auto operand = GetComparedOperand(checker, value, tested, changed, PredicateInput::CURRENT);
    if (!operand) {
        return std::nullopt;
    }
    return EqualityRefinement {operand->variable, operand->Narrow(checker, tested, strict, true),
                               operand->Narrow(checker, tested, strict, false)};
}

// LEGACY branch snapshots still need eager facts for replaceable locals.
// For example, `if (x == "a") { break; }` can preserve "a" at the loop
// exit even though x is assigned on each iteration. A later read query
// cannot establish that fact once the loop has joined the break snapshots.
using ConditionFacts = std::map<varbinder::Variable const *, Type *>;

// A written arm with no value in the declared input domain still receives
// ordinary name and member checking. Never cannot supply a receiver for it.
static Type *DiagnosticBindingType(Checker *checker, varbinder::Variable const *variable, Type *selected)
{
    return selected != nullptr && checker->Relation()->IsSubtypeOf(selected, checker->GlobalNeverType())
               ? variable->TsType()
               : selected;
}

static ConditionFacts CombineFacts(Checker *checker, ConditionFacts left, ConditionFacts const &right, bool both)
{
    if (both) {
        for (auto [variable, type] : right) {
            auto [entry, inserted] = left.emplace(variable, type);
            if (!inserted && entry->second != type) {
                entry->second = CreateIntersectionType(checker, {entry->second, type});
            }
        }
        return left;
    }
    // Either operand may establish the result. A missing entry admits the
    // entire domain, so only bindings constrained by both operands survive.
    for (auto it = left.begin(); it != left.end();) {
        auto other = right.find(it->first);
        if (other == right.end()) {
            it = left.erase(it);
        } else {
            if (it->second != other->second) {
                it->second = CreateUnionType(checker, {it->second, other->second});
            }
            ++it;
        }
    }
    return left;
}

static ConditionFacts ComputeConditionFacts(Checker *checker, ir::Expression *expression, bool value,
                                           AssignedVariables const &changed, PredicateInput input)
{
    if (expression->IsUnaryExpression()) {
        auto *unary = expression->AsUnaryExpression();
        if (unary->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            return ComputeConditionFacts(checker, unary->Argument(), !value, changed, input);
        }
        return {};
    }
    auto *operand = expression;
    Type *target = nullptr;
    if (expression->IsBinaryExpression()) {
        auto *binary = expression->AsBinaryExpression();
        auto op = binary->OperatorType();
        if (op == lexer::TokenType::PUNCTUATOR_LOGICAL_AND || op == lexer::TokenType::PUNCTUATOR_LOGICAL_OR) {
            auto left = ComputeConditionFacts(checker, binary->Left(), value, changed, input);
            bool both = value == (op == lexer::TokenType::PUNCTUATOR_LOGICAL_AND);
            if (!both && left.empty()) {
                return {};
            }
            auto right = ComputeConditionFacts(checker, binary->Right(), value, changed, input);
            return CombineFacts(checker, std::move(left), right, both);
        }
        if (op == lexer::TokenType::KEYW_INSTANCEOF) {
            operand = binary->Left();
            target = binary->Right()->TsType();
            if (target == nullptr || target->IsTypeError()) {
                return {};
            }
        } else {
            bool strict = op == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                          op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
            bool negate = op == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                          op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
            if (!binary->IsEquality()) {
                return {};
            }
            ConditionFacts facts;
            auto add = [&](ir::Expression *arg, Type *tested) {
                if (auto compared = GetComparedOperand(checker, arg, tested, changed, input)) {
                    facts.emplace(compared->variable, compared->Narrow(checker, tested, strict, value != negate));
                }
            };
            add(binary->Left(), binary->Right()->TsType());
            add(binary->Right(), binary->Left()->TsType());
            return facts;
        }
    }
    auto *variable = GetRefinableVariable(operand, changed);
    if (variable == nullptr) {
        return {};
    }
    auto *source = input == PredicateInput::DECLARED ? variable->TsType() : operand->TsType();
    auto *selected = target == nullptr ? NarrowByTruthiness(checker, source, value)
                     : value ? NarrowByInstanceof(checker, source, target, input == PredicateInput::DECLARED)
                             : ExcludeInstanceof(checker, source, target);
    return selected == nullptr ? ConditionFacts {} : ConditionFacts {{variable, selected}};
}

static ConditionFacts GetIndependentConditionRefinements(Checker *checker, ir::Expression *expression, bool value,
                                                        PredicateInput input)
{
    // A replacement in the predicate can separate an observed value from the
    // binding at the branch. Drop that binding's independent refinement.
    auto changed = checker->Analyzer().State().GetReassignedVariablesInNode(expression);
    return ComputeConditionFacts(checker, expression, value, changed, input);
}

static Type *LocalTypeBound(Checker *checker, varbinder::Variable const *variable, Type *type)
{
    auto *relation = checker->Relation();
    return type != nullptr && !ContainsTypeError(type) &&
                   !relation->IsSubtypeOf(variable->TsType(), type) &&
                   !relation->IsSubtypeOf(type, checker->GlobalNeverType()) &&
                   relation->IsSubtypeOf(type, variable->TsType())
               ? type
               : nullptr;
}

std::vector<std::pair<varbinder::Variable const *, Type *>> GetConditionTypeBounds(
    Checker *checker, ir::Expression const *expression, bool value)
{
    std::vector<std::pair<varbinder::Variable const *, Type *>> bounds;
    auto types = GetIndependentConditionRefinements(checker, const_cast<ir::Expression *>(expression), value,
                                                     PredicateInput::CHECKED);
    for (auto [variable, type] : types) {
        if (auto *bound = LocalTypeBound(checker, variable, type); bound != nullptr) {
            bounds.emplace_back(variable, bound);
        }
    }
    return bounds;
}

// For distinct string literals a match excludes every other label. A miss
// excludes the labels tested so far. An expression label may read or replace
// the binding during the search and must be checked in source order.
bool HasDistinctStringCases(Checker *checker, ir::SwitchStatement const *statement, Type const *type)
{
    if (statement->Discriminant()->IsTypeofExpression() || ContainsTypeError(type) ||
        !checker->Relation()->IsSubtypeOf(type, checker->GlobalBuiltinStringType())) {
        return false;
    }
    std::unordered_set<util::StringView> seen;
    for (auto *clause : statement->Cases()) {
        auto *test = clause->Test();
        if (test != nullptr && (!test->IsStringLiteral() || !seen.insert(test->AsStringLiteral()->Str()).second)) {
            return false;
        }
    }
    return true;
}

Type *SwitchRefinements::Missed(Checker *checker, size_t index) const
{
    auto &missed = cases[index].missed;
    if (!missed.has_value()) {
        // A miss excludes the prefix of labels tested so far. Build that
        // difference only when a path to the read uses this prefix.
        auto *excluded = CreateUnionType(checker, Span<Type *const>(excludedLabels.data(), index + 1U));
        missed = LocalTypeBound(checker, binding, CreateDifferenceType(checker, stringDiscriminant, excluded));
    }
    return *missed;
}

SwitchRefinements GetSwitchTypeBounds(Checker *checker, ir::SwitchStatement const *statement)
{
    SwitchRefinements bounds;
    auto *value = statement->Discriminant();
    auto *expression = value->IsTypeofExpression() ? value->AsTypeofExpression()->Argument() : value;
    auto *binding = expression->IsIdentifier() ? expression->AsIdentifier()->Variable() : nullptr;
    if (!CanRefineVariable(binding) || binding->TsType() == nullptr) {
        return bounds;
    }
    bounds.binding = binding;
    if (value->TsType() != nullptr && HasDistinctStringCases(checker, statement, value->TsType())) {
        bounds.stringDiscriminant = const_cast<Type *>(value->TsType());
    }

    Type *remaining = nullptr;
    for (auto *clause : statement->Cases()) {
        auto *test = clause->Test();
        if (test == nullptr) {
            continue;
        }
        // The labels compare with the saved discriminant. A label that
        // writes the local separates that saved value from future reads.
        if (test->IsAnyChild([binding](auto const *node) {
                return node->IsIdentifier() && node->Variable() == binding &&
                       ir::IsBindingWrite(node->AsIdentifier());
            })) {
            break;
        }
        auto *tested = const_cast<Type *>(test->TsType());
        auto operand = GetComparedOperand(checker, value, tested, {}, PredicateInput::CHECKED);
        if (!operand.has_value()) {
            continue;
        }
        operand->current = remaining;
        auto *matched = LocalTypeBound(checker, binding, operand->Narrow(checker, tested, false, true));
        if (bounds.stringDiscriminant != nullptr) {
            bounds.excludedLabels.push_back(tested);
            bounds.cases.push_back({clause, matched, std::nullopt});
        } else {
            remaining = operand->Narrow(checker, tested, false, false);
            bounds.cases.push_back({clause, matched, LocalTypeBound(checker, binding, remaining)});
        }
    }
    return bounds;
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
    AssignedVariables predicateInputs;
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

FlowState FlowState::ForkForTrial() const
{
    auto trial = *this;
    if (conditionInputs_ != nullptr) {
        trial.conditionInputs_ = std::make_shared<ConditionInputs>();
        // Preserve the dependencies of incoming guards. The trial builds
        // its own index and write summaries from its current bindings.
        trial.conditionInputs_->predicateInputs = conditionInputs_->predicateInputs;
    }
    return trial;
}

varbinder::Variable const *GetRefinementOrigin(FlowState const &state, varbinder::Variable const *variable)
{
    if (variable == nullptr || state.facts_.aliases == nullptr) {
        return variable;
    }
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    auto &inputs = *state.conditionInputs_;
    inputs.Synchronize(state.facts_.aliases);
    auto found = inputs.aliases.find(variable);
    return found == inputs.aliases.end() ? variable : found->second->origin;
}

// Observations identify values. An immutable copy preserves its source's
// identity. A replaceable local needs a proof at the read that no intervening
// write changed it. A getter with unknown behavior can give either outcome.
// Initializer formulas use declared domains so that a branch's refinement
// cannot become an unconditional property of a saved Boolean.
class StableConditions final {
    using Formula = DecisionDiagram::Formula;
    enum class Predicate { NULL_VALUE, UNDEFINED_VALUE, TRUTH, NULLISH };
    using ValueCondition = std::variant<Predicate, Type *>;
    enum class TestKind { INSTANCEOF, TYPEOF, EQUAL, TRUTH };
    struct ValueTest final {
        Type *target;
        TestKind kind;
        Formula atom;
    };
    struct ComparedValue {
        varbinder::Variable const *variable;
        bool typeOf;

        bool operator==(ComparedValue const &other) const
        {
            return variable == other.variable && typeOf == other.typeOf;
        }
    };
    struct ComparedValues {
        ComparedValue left;
        ComparedValue right;
        bool strict;
        Formula atom;
        Type *marker {nullptr};
    };

public:
    enum class Use { REFINEMENT, EVALUATION };
    StableConditions(Checker *checker, ConditionInputs &inputs, Use use = Use::REFINEMENT,
                     varbinder::Variable const *read = nullptr, ir::Identifier const *copiedFrom = nullptr)
        : checker_(checker), inputs_(inputs), read_(read), copiedFrom_(copiedFrom), use_(use)
    {
    }

    bool Observe(ir::Expression const *expression, bool value)
    {
        usesMutableInput_ = false;
        auto [yes, no] = Build(expression);
        auto required = value ? yes : no;
        if (required < 2) {
            return false;
        }
        observed_.push_back(required);
        return true;
    }

    bool UsesMutableInput() const
    {
        return usesMutableInput_;
    }

    std::optional<bool> Evaluate(ir::Expression const *expression)
    {
        auto [yes, no] = Build(expression);
        if (yes == no) {
            return std::nullopt;
        }
        auto path = diagram_.And(Observations(), Conjunction(storedFacts_));
        if (path == 0) {
            return std::nullopt;
        }
        if (diagram_.And(path, yes) == 0) {
            return false;
        }
        return diagram_.And(path, no) == 0 ? std::optional<bool>(true) : std::nullopt;
    }

    Type *StoredType(ir::Identifier const *read, std::vector<ConditionObservation> const &conditions, Type *current)
    {
        auto *variable = read->Variable();
        auto *frame = CheckedOperations::ReadFrame(checker_, read);
        if (frame == nullptr || variable->TsType()->IsPrimitiveType() || WritesIn(frame->function_).count(variable) == 0) {
            return current;
        }
        bool observed = false;
        for (auto const &condition : conditions) {
            observed |= Observe(condition.expression, condition.value);
        }
        if (!observed) {
            return current;
        }
        bool excluded = false;
        auto possible = [&](ir::Expression const *condition, bool value) {
            auto known = Evaluate(condition);
            if (known && *known != value) {
                excluded = true;
                return false;
            }
            return true;
        };
        auto stores = CheckedOperations::ReachingValues(checker_, read, nullptr, possible);
        if (!excluded || stores.empty()) {
            return current;
        }
        std::vector<Type *> types;
        for (auto const &store : stores) {
            types.push_back(checker_->MaybeBoxType(const_cast<Type *>(store.expression->TsType())));
        }
        auto *cover = CreateUnionType(checker_, std::move(types));
        auto *prior = current == nullptr ? variable->TsType() : current;
        return checker_->Relation()->IsSubtypeOf(cover, prior) ? cover : current;
    }

    varbinder::Variable const *InitializedOrigin(varbinder::Variable const *variable, ir::Expression const *initializer)
    {
        if (!IsStable(variable)) {
            return nullptr;
        }
        if (initializer->IsIdentifier()) {
            auto *source = initializer->AsIdentifier()->Variable();
            if (IsStable(source) && checker_->Relation()->IsIdenticalTo(variable->TsType(), source->TsType())) {
                return Canonical(source);
            }
        }
        auto *value = const_cast<Type *>(initializer->TsType());
        return value != nullptr && !ContainsTypeError(value) &&
                       checker_->Relation()->IsSubtypeOf(checker_->MaybeBoxType(value),
                                                         checker_->MaybeBoxType(variable->TsType()))
                   ? variable
                   : nullptr;
    }

    Type *Refine(bool declaredInputs, Type *readType = nullptr)
    {
        auto feasible = diagram_.And(Observations(), Conjunction(domains_));
        if (!declaredInputs) {
            feasible = diagram_.And(feasible, Conjunction(storedFacts_));
        }
        if ((predicates_.empty() && compared_.empty()) || feasible == 0) {
            // An inconsistent path has no runtime execution. Keep the existing
            // diagnostic-recovery types rather than introducing new errors or
            // manufacturing arbitrary memberships from an unreachable state.
            return nullptr;
        }
        auto values = diagram_.ForcedValues(feasible, nextAtom_);
        auto &state = checker_->Analyzer().State();
        // An observation about a replaceable value applies to this read only.
        // Other facts derived along the way are local to the query.
        std::unordered_map<varbinder::Variable const *, Type *> local;
        auto get = [&](auto *variable) {
            if (read_ != nullptr) {
                if (auto found = local.find(variable); found != local.end()) {
                    return found->second;
                }
            }
            return variable == read_ && readType != nullptr ? readType : state.GetSmartCast(variable);
        };
        auto publish = [&](auto *variable, Type *type) {
            if (read_ != nullptr) {
                local.insert_or_assign(variable, type);
            } else {
                state.RefineByPredicate(variable, type);
            }
        };
        // Copies query the origin's refinement lazily. Materializing a separate
        // fact for every visible copy would duplicate state and repeatedly scan
        // unrelated lexical bindings at each predicate.
        for (auto const &[variable, predicates] : predicates_) {
            if (variable->TsType()->IsPrimitiveType()) {
                continue;
            }
            auto *type = declaredInputs ? nullptr : get(variable);
            if (type == nullptr) {
                type = variable->TsType();
            }
            if (type->IsPrimitiveType()) {
                continue;
            }
            type = RefinedType(type, predicates, feasible, values, declaredInputs);
            if (checker_->Relation()->IsSubtypeOf(type, checker_->GlobalNeverType())) {
                // A source annotation can rule out a branch which an unchecked
                // input would take. Only observations of the evaluated value can
                // exclude the branch from execution. Recover member diagnostics
                // against the binding's declaration on an empty source edge.
                type =
                    declaredInputs
                        ? variable->TsType()
                        : DiagnosticBindingType(checker_, variable,
                                                RefinedType(variable->TsType(), predicates, feasible, values, false));
            }
            publish(variable, type);
        }
        RefineComparisons(get, publish, values);
        auto result = local.find(read_);
        return result == local.end() ? nullptr : result->second;
    }

private:
    Type *RefinedType(Type *source, std::vector<ValueTest> const &tests, Formula feasible,
                      std::vector<int8_t> const &values, bool diagnostic)
    {
        std::map<size_t, ValueTest> alternatives;
        std::vector<Type *> excluded;
        auto apply = [&](Type *type, ValueTest const &test, bool matched) {
            auto *bound = TestBound(type, test.target, test.kind, matched, diagnostic);
            return bound == nullptr ? type : bound;
        };
        for (auto const &test : tests) {
            auto variable = diagram_.Nodes()[test.atom].variable;
            if (values[variable] < 0 && test.kind == TestKind::EQUAL) {
                excluded.push_back(test.target);
            } else if (values[variable] != 0) {
                source = apply(source, test, values[variable] > 0);
            } else {
                alternatives.emplace(variable, test);
            }
        }
        if (!excluded.empty()) {
            source = CreateDifferenceType(checker_, source, CreateUnionType(checker_, std::move(excluded)));
        }
        // One undecided test permits both outcomes. Two or more can restrict
        // a value together, as in x == "yes" || x == "no". Join the value
        // covers of the satisfying paths, without enumerating those paths.
        if (alternatives.size() < 2) {
            return checker_->GetNormalizedType(source);
        }
        auto kind = alternatives.begin()->second.kind;
        if ((kind == TestKind::EQUAL || kind == TestKind::TYPEOF) &&
            std::all_of(alternatives.begin(), alternatives.end(),
                        [kind](auto const &item) { return item.second.kind == kind; })) {
            // These tests have distinct, mutually exclusive outcomes. Each undecided
            // test can succeed. If all can fail together, the source is unchanged.
            Formula none = 1;
            for (auto it = alternatives.rbegin(); it != alternatives.rend(); ++it) {
                none = diagram_.And(diagram_.Not(it->second.atom), none);
            }
            if (diagram_.And(feasible, none) != 0) {
                return checker_->GetNormalizedType(source);
            }
            std::vector<Type *> matched;
            for (auto const &item : alternatives) {
                matched.push_back(item.second.target);
            }
            return TestBound(source, CreateUnionType(checker_, std::move(matched)), kind, true, diagnostic);
        }
        auto last = alternatives.rbegin()->first;
        auto const &nodes = diagram_.Nodes();
        // Children precede their parent in the diagram. Visit only reachable
        // decisions up to the last test of this binding.
        std::map<Formula, Type *> bounds {{0, checker_->GlobalNeverType()}, {1, source}};
        std::vector<Formula> work {feasible};
        while (!work.empty()) {
            auto id = work.back();
            work.pop_back();
            if (bounds.emplace(id, source).second && nodes[id].variable <= last) {
                work.push_back(nodes[id].low);
                work.push_back(nodes[id].high);
            }
        }
        for (auto &[id, bound] : bounds) {
            auto const &node = nodes[id];
            if (id < 2 || node.variable > last) {
                continue;
            }
            auto *low = bounds.at(node.low);
            auto *high = bounds.at(node.high);
            if (low == high) {
                bound = low;
                continue;
            }
            if (auto test = alternatives.find(node.variable); test != alternatives.end()) {
                if (!low->IsNeverType()) {
                    low = apply(low, test->second, false);
                }
                if (!high->IsNeverType()) {
                    high = apply(high, test->second, true);
                }
            }
            bound = low == source || high == source ? source : CreateUnionType(checker_, {low, high});
        }
        return checker_->GetNormalizedType(bounds.at(feasible));
    }

    template <class Get, class Publish>
    void RefineComparisons(Get get, Publish publish, std::vector<int8_t> const &values)
    {
        std::unordered_map<varbinder::Variable const *, std::vector<size_t>> uses;
        std::vector<size_t> work;
        std::vector<bool> queued(compared_.size(), false);
        for (size_t i = 0; i < compared_.size(); ++i) {
            auto const &pair = compared_[i];
            if (values[diagram_.Nodes()[pair.atom].variable] != 0) {
                work.push_back(i);
                queued[i] = true;
                uses[pair.left.variable].push_back(i);
                if (pair.right.variable != nullptr && pair.left.variable != pair.right.variable) {
                    uses[pair.right.variable].push_back(i);
                }
            }
        }
        auto typeOf = [&](auto *variable) {
            auto *flow = get(variable);
            return flow == nullptr ? variable->TsType() : flow;
        };
        while (!work.empty()) {
            auto i = work.back();
            work.pop_back();
            queued[i] = false;
            auto const &pair = compared_[i];
            auto outcome = values[diagram_.Nodes()[pair.atom].variable];
            // Propagate membership, not nominal type identity. A successful
            // comparison between two numeric widths keeps both operand types.
            auto refine = [&](auto *variable, Type *source, Type *type) {
                auto *relation = checker_->Relation();
                if (relation->IsSubtypeOf(source, type) || relation->IsSubtypeOf(type, checker_->GlobalNeverType())) {
                    return;
                }
                publish(variable, type);
                for (auto use : uses.at(variable)) {
                    if (use != i && !queued[use]) {
                        queued[use] = true;
                        work.push_back(use);
                    }
                }
            };
            if (pair.left == pair.right) {
                if (outcome < 0 && !pair.left.typeOf) {
                    auto *source = typeOf(pair.left.variable);
                    refine(pair.left.variable, source, NarrowBySelfInequality(checker_, source));
                }
                continue;
            }
            auto comparedType = [&](ComparedValue input) {
                auto *source = typeOf(input.variable);
                return input.typeOf ? GetTypeofResult(checker_, source) : source;
            };
            auto apply = [&](ComparedValue input, Type *tested) {
                auto *source = typeOf(input.variable);
                refine(input.variable, source,
                       NarrowComparedValue(checker_, source, tested, input.typeOf, pair.strict, outcome > 0));
            };
            if (pair.marker != nullptr) {
                apply(pair.left, pair.marker);
            } else {
                apply(pair.left, comparedType(pair.right));
                apply(pair.right, comparedType(pair.left));
            }
        }
    }

    // Each outcome gives a necessary condition on stable inputs. An opaque
    // getter may return either result on every evaluation. Its two outcomes
    // are both true, so separate calls never acquire a common value identity.
    struct Outcomes {
        Formula yes {1};
        Formula no {1};
    };

    struct Operand {
        ir::Expression const *expression {};
        ValueCondition predicate {Predicate::TRUTH};
    };
    enum class FormulaKind { ATOM, VALUE, NEGATION, CONDITIONAL, JOIN };
    struct FormulaStep {
        Operand source;
        FormulaKind kind {FormulaKind::ATOM};
        std::array<Operand, 3> children {};
        std::optional<Formula> atom {};
        std::vector<CheckedOperations::StoredValue> stores {};
        size_t nextGuard {};
        size_t nextChild {};

        Operand NextChild()
        {
            if (kind == FormulaKind::JOIN) {
                if (nextChild == stores.size()) {
                    return {};
                }
                auto const &store = stores[nextChild];
                if (nextGuard < store.guards.size()) {
                    return {store.guards[nextGuard++].expression};
                }
                nextGuard = 0;
                ++nextChild;
                return {store.expression, source.predicate};
            }
            return nextChild < children.size() ? children[nextChild++] : Operand {};
        }
    };

    Outcomes Compute(FormulaStep const &step)
    {
        auto child = [&](size_t i) {
            auto [expression, predicate] = step.children[i];
            return expressions_[predicate].at(expression);
        };
        if (step.kind == FormulaKind::JOIN) {
            // A read selects one completed store. Only implications common
            // to every possible value can refine another binding after a join.
            Outcomes any {0, 0};
            auto const &computed = expressions_[step.source.predicate];
            auto const &conditions = expressions_[Predicate::TRUTH];
            for (auto const &store : step.stores) {
                Formula path = 1;
                for (auto const &guard : store.guards) {
                    auto outcome = conditions.at(guard.expression);
                    path = diagram_.And(path, guard.value ? outcome.yes : outcome.no);
                }
                auto value = computed.at(store.expression);
                any.yes = diagram_.Or(any.yes, diagram_.And(path, value.yes));
                any.no = diagram_.Or(any.no, diagram_.And(path, value.no));
            }
            return any;
        }
        if (step.kind == FormulaKind::ATOM) {
            return step.atom ? Outcomes {*step.atom, diagram_.Not(*step.atom)} : Outcomes {};
        }
        auto first = child(0);
        if (step.kind == FormulaKind::VALUE) {
            if (step.atom && first.yes < 2 && first.no < 2 && first.yes != first.no) {
                // Keep the predicate on the binding as a formula. Its particular
                // initializer determines the outcome at runtime. An unreachable
                // source arm still needs the guard's implications over the
                // declared input (e.g. a saved x != null with x initially null).
                storedFacts_.push_back(first.yes == 0 ? diagram_.Not(*step.atom) : *step.atom);
                return {*step.atom, diagram_.Not(*step.atom)};
            }
            if (step.atom && first.no != diagram_.Not(first.yes)) {
                // A saved Boolean has the same value on subsequent reads,
                // even if its initializer was only partly understood.
                return {diagram_.And(*step.atom, first.yes), diagram_.And(diagram_.Not(*step.atom), first.no)};
            }
            return first;
        }
        if (step.kind == FormulaKind::NEGATION) {
            return {first.no, first.yes};
        }
        auto yes = child(1);
        auto no = child(2);
        auto select = [&](Formula passed, Formula failed) {
            if (passed == failed) {
                return passed;
            }
            return diagram_.Or(diagram_.And(first.yes, passed), diagram_.And(first.no, failed));
        };
        return {select(yes.yes, no.yes), select(yes.no, no.no)};
    }

    Outcomes Build(ir::Expression const *expression)
    {
        auto &truth = expressions_[Predicate::TRUTH];
        if (auto found = truth.find(expression); found != truth.end()) {
            return found->second;
        }
        // Boolean initializers can form long chains across declarations. The
        // placeholder also gives a conservative result for a cyclic dependency.
        truth.try_emplace(expression);
        std::vector<FormulaStep> work {Describe({expression})};
        while (!work.empty()) {
            auto &step = work.back();
            auto child = step.NextChild();
            if (child.expression != nullptr) {
                if (expressions_[child.predicate].try_emplace(child.expression).second) {
                    work.push_back(Describe(child));
                }
                continue;
            }
            expressions_[step.source.predicate].at(step.source.expression) = Compute(step);
            work.pop_back();
        }
        return truth.at(expression);
    }

    varbinder::Variable const *ObservedBinding(ir::Identifier const *identifier)
    {
        auto *variable = identifier->Variable();
        if (variable == nullptr) {
            return nullptr;
        }
        if (variable == read_ || IsStable(variable)) {
            return Canonical(variable);
        }
        if (copiedFrom_ != nullptr && variable == copiedFrom_->Variable()) {
            auto *frame = CheckedOperations::ReadFrame(checker_, copiedFrom_);
            if (frame != nullptr && frame == CheckedOperations::ReadFrame(checker_, identifier) &&
                frame->BoundGraph().ReadsSameValue(copiedFrom_, identifier)) {
                return read_;
            }
        }
        if (CanRefineVariable(variable) && variable->TsType() != nullptr && !ContainsTypeError(variable->TsType()) &&
            !variable->TsType()->IsMethodType() && !variable->TsType()->IsExtensionFuncHelperType()) {
            inputs_.predicateInputs.insert(variable);
            usesMutableInput_ = true;
        }
        return nullptr;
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
        // These callers have excluded bindings that another activation can
        // replace. Only source writes can invalidate their value identity.
        AssignedVariables variables;
        function->IterateRecursively([&](auto const *node) {
            if (node->IsIdentifier() && node->Variable() != nullptr && ir::IsBindingWrite(node->AsIdentifier())) {
                variables.insert(node->Variable());
            }
        });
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

    Formula Conjunction(std::vector<Formula> const &terms)
    {
        // Atoms are numbered on first use. Adding earlier decisions to an
        // existing suffix shares that suffix across nested guards.
        Formula result = 1;
        for (auto it = terms.rbegin(); it != terms.rend(); ++it) {
            result = diagram_.And(*it, result);
        }
        return result;
    }

    Formula Observations()
    {
        auto result = Conjunction(observed_);
        auto constrain = [&](std::vector<ValueTest> const &tests) {
            if (tests.size() < 2) {
                return;
            }
            // A value has one typeof tag and can match at most one distinct
            // string literal. Encode each family's alternatives in linear space.
            for (auto kind : {TestKind::TYPEOF, TestKind::EQUAL}) {
                std::vector<Formula> atoms;
                for (auto const &test : tests) {
                    if (test.kind == kind) {
                        atoms.push_back(test.atom);
                    }
                }
                result = diagram_.And(result, diagram_.AtMostOne(atoms));
            }
        };
        for (auto const &entry : predicates_) {
            constrain(entry.second);
        }
        return result;
    }

    Formula NewAtom()
    {
        return diagram_.Atom(nextAtom_++);
    }

    Formula ValuePredicate(std::vector<ValueTest> &tests, Type *declared, Predicate predicate)
    {
        if (predicate == Predicate::NULLISH) {
            auto null = ValuePredicate(tests, declared, Predicate::NULL_VALUE);
            auto undefined = ValuePredicate(tests, declared, Predicate::UNDEFINED_VALUE);
            return diagram_.Or(null, undefined);
        }
        auto kind = predicate == Predicate::TRUTH ? TestKind::TRUTH : TestKind::EQUAL;
        auto *target = predicate == Predicate::TRUTH        ? nullptr
                       : predicate == Predicate::NULL_VALUE ? checker_->GlobalNullType()
                                                            : checker_->GlobalUndefinedType();
        if (auto existing = FindTest(tests, target, kind); existing != 0) {
            return existing;
        }
        auto atom = NewAtom();
        for (auto const &other : tests) {
            if (other.kind == TestKind::TRUTH ||
                (other.kind == TestKind::EQUAL && (other.target->IsNullType() || other.target->IsUndefinedType()))) {
                // A truthy value is neither null nor undefined.
                observed_.push_back(diagram_.Not(diagram_.And(other.atom, atom)));
                if (kind == TestKind::EQUAL && other.kind == TestKind::EQUAL &&
                    checker_->Relation()->IsNullishOnly(declared)) {
                    domains_.push_back(diagram_.Or(other.atom, atom));
                }
            }
        }
        tests.push_back({target, kind, atom});
        if (kind == TestKind::EQUAL) {
            auto *relation = checker_->Relation();
            if (relation->IsSubtypeOf(declared, target)) {
                domains_.push_back(atom);
            } else if (relation->IsIntersectionSubtypeOf(declared, target, checker_->GlobalNeverType())) {
                domains_.push_back(diagram_.Not(atom));
            }
        }
        return atom;
    }

    Type *TestBound(Type *source, Type *target, TestKind kind, bool matched, bool diagnostic)
    {
        switch (kind) {
            case TestKind::INSTANCEOF:
                return matched ? NarrowByInstanceof(checker_, source, target, diagnostic)
                               : ExcludeInstanceof(checker_, source, target);
            case TestKind::TYPEOF:
            case TestKind::EQUAL:
                return NarrowComparedValue(checker_, source, target, kind == TestKind::TYPEOF, true, matched);
            case TestKind::TRUTH:
                return NarrowByTruthiness(checker_, source, matched);
        }
        ES2PANDA_UNREACHABLE();
    }

    Formula FindTest(std::vector<ValueTest> const &tests, Type *target, TestKind kind)
    {
        for (auto const &test : tests) {
            if (test.kind == kind &&
                (test.target == target || (target != nullptr && test.target != nullptr &&
                                           checker_->Relation()->IsIdenticalTo(test.target, target)))) {
                return test.atom;
            }
        }
        return 0;
    }

    std::optional<Formula> PredicateForTest(ir::Expression const *value, Type *target, TestKind kind)
    {
        if (target->IsMethodType() || target->IsExtensionFuncHelperType() ||
            (kind != TestKind::INSTANCEOF && !target->IsStringLiteralType())) {
            return std::nullopt;
        }
        auto *variable = value->IsIdentifier() ? ObservedBinding(value->AsIdentifier()) : nullptr;
        if (variable == nullptr) {
            return std::nullopt;
        }
        auto *declared = variable->TsType();
        auto &tests = predicates_[variable];
        auto *relation = checker_->Relation();
        if (auto existing = FindTest(tests, target, kind); existing != 0) {
            return existing;
        }
        auto *yes = TestBound(declared, target, kind, true, false);
        auto *no = TestBound(declared, target, kind, false, false);
        if (yes == nullptr && no == nullptr) {
            return std::nullopt;
        }
        auto literal = NewAtom();
        if (kind == TestKind::INSTANCEOF) {
            // Source targets can overlap after erasure. Only the sets
            // accepted by the two runtime tests can prove exclusion.
            EffectiveTypeQuery query(checker_);
            auto *accepted = query.GetInstanceofUpperBound(target);
            for (auto const &test : tests) {
                if (test.kind == kind) {
                    auto *other = query.GetInstanceofUpperBound(test.target);
                    if (!ContainsTypeError(accepted) && !ContainsTypeError(other) &&
                        relation->IsIntersectionSubtypeOf(accepted, other, checker_->GlobalNeverType())) {
                        observed_.push_back(diagram_.Not(diagram_.And(test.atom, literal)));
                    }
                }
            }
        }
        tests.push_back({target, kind, literal});
        if (yes != nullptr && relation->IsSubtypeOf(yes, checker_->GlobalNeverType())) {
            domains_.push_back(diagram_.Not(literal));
        }
        if (no != nullptr && relation->IsSubtypeOf(no, checker_->GlobalNeverType())) {
            domains_.push_back(literal);
        }
        return literal;
    }

    FormulaStep Describe(Operand input)
    {
        auto [expression, query] = input;
        auto *literal = std::get_if<Type *>(&query);
        bool const testsTruth = query == ValueCondition {Predicate::TRUTH};
        FormulaStep step {input};
        auto forward = [&](ir::Expression const *source, ValueCondition test, bool invert = false) {
            step.kind = invert ? FormulaKind::NEGATION : FormulaKind::VALUE;
            step.children[0] = {source, test};
        };
        if (auto truth = GetLiteralTruthiness(expression); truth.has_value()) {
            if (literal != nullptr) {
                step.atom = static_cast<Formula>(expression->IsStringLiteral() &&
                    expression->AsStringLiteral()->Str() == (*literal)->AsStringType()->GetValue());
                return step;
            }
            auto predicate = std::get<Predicate>(query);
            bool yes = predicate == Predicate::TRUTH        ? *truth
                       : predicate == Predicate::NULL_VALUE ? expression->IsNullLiteral()
                       : predicate == Predicate::UNDEFINED_VALUE
                           ? expression->IsUndefinedLiteral()
                           : expression->IsNullLiteral() || expression->IsUndefinedLiteral();
            step.atom = static_cast<Formula>(yes);
            return step;
        }
        if (expression->IsIdentifier()) {
            auto *binding = expression->AsIdentifier()->Variable();
            auto *variable = ObservedBinding(expression->AsIdentifier());
            if (variable != nullptr) {
                if (literal != nullptr) {
                    step.atom = PredicateForTest(expression, *literal, TestKind::EQUAL);
                } else {
                    step.atom = ValuePredicate(predicates_[variable], variable->TsType(), std::get<Predicate>(query));
                }
            }
            // A closure can observe a completed initialization in its enclosing
            // activation. Only immutable inputs can explain a later captured read.
            auto definition = inputs_.aliases.find(Canonical(binding));
            if (variable != nullptr && (read_ == nullptr || copiedFrom_ != nullptr) &&
                definition != inputs_.aliases.end()) {
                forward(definition->second->initializer, query);
            } else if (binding != nullptr && binding != read_ &&
                       (variable == nullptr || (variable == binding && binding->Declaration()->IsLetOrConstDecl()) ||
                        definition != inputs_.aliases.end())) {
                step.stores = CheckedOperations::ReachingValues(checker_, expression->AsIdentifier(), read_);
                if (step.stores.size() == 1) {
                    forward(step.stores.front().expression, query);
                } else if (!step.stores.empty()) {
                    step.kind = FormulaKind::JOIN;
                }
            }
            return step;
        }
        if (expression->IsBlockExpression()) {
            auto *last = expression->AsBlockExpression()->Statements().back();
            forward(last->AsExpressionStatement()->GetExpression(), query);
            return step;
        }
        if (expression->IsConditionalExpression()) {
            auto *conditional = expression->AsConditionalExpression();
            step.kind = FormulaKind::CONDITIONAL;
            step.children = {Operand {conditional->Test()}, Operand {conditional->Consequent(), query},
                             Operand {conditional->Alternate(), query}};
            return step;
        }
        if (literal != nullptr && expression->IsTypeofExpression()) {
            step.atom = PredicateForTest(expression->AsTypeofExpression()->Argument(), *literal, TestKind::TYPEOF);
            return step;
        }
        if (expression->IsUnaryExpression() &&
            expression->AsUnaryExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            if (testsTruth) {
                forward(expression->AsUnaryExpression()->Argument(), Predicate::TRUTH, true);
            } else {
                step.atom = 0;
            }
            return step;
        }
        if (!expression->IsBinaryExpression()) {
            return step;
        }
        auto *binary = expression->AsBinaryExpression();
        auto operation = binary->OperatorType();
        bool coalesce = operation == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING;
        bool disjunction = operation == lexer::TokenType::PUNCTUATOR_LOGICAL_OR;
        if (coalesce || disjunction || operation == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
            auto *left = binary->Left();
            auto *right = binary->Right();
            step.kind = FormulaKind::CONDITIONAL;
            step.children = {Operand {left, coalesce ? Predicate::NULLISH : Predicate::TRUTH},
                             Operand {disjunction ? left : right, query},
                             Operand {disjunction ? right : left, query}};
            return step;
        }
        if (!testsTruth) {
            return step;
        }
        if (operation == lexer::TokenType::KEYW_INSTANCEOF) {
            auto *value = binary->Left();
            if (binary->Right()->TsType() != nullptr && !ContainsTypeError(binary->Right()->TsType())) {
                step.atom =
                    PredicateForTest(value, const_cast<Type *>(binary->Right()->TsType()), TestKind::INSTANCEOF);
            }
            return step;
        }
        bool strict = operation == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                      operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
        bool negate = operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                      operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
        if (!binary->IsEquality()) {
            return step;
        }
        auto *value = binary->Left();
        auto *marker = binary->Right();
        if (value->IsNullLiteral() || value->IsUndefinedLiteral()) {
            std::swap(value, marker);
        }
        if (marker->IsNullLiteral() || marker->IsUndefinedLiteral()) {
            auto test = !strict                   ? Predicate::NULLISH
                        : marker->IsNullLiteral() ? Predicate::NULL_VALUE
                                                  : Predicate::UNDEFINED_VALUE;
            forward(value, test, negate);
            return step;
        }
        if (value->IsBooleanLiteral() || marker->IsTypeofExpression()) {
            std::swap(value, marker);
        }
        if (marker->IsBooleanLiteral() && value->TsType() != nullptr &&
            checker_->MaybeUnboxType(value->TsType())->IsBooleanType()) {
            forward(value, Predicate::TRUTH, marker->AsBooleanLiteral()->Value() == negate);
            return step;
        }
        if (value->IsStringLiteral()) {
            std::swap(value, marker);
        }
        if (marker->IsStringLiteral() && marker->TsType() != nullptr && marker->TsType()->IsStringLiteralType()) {
            forward(value, const_cast<Type *>(marker->TsType()), negate);
            return step;
        }
        bool const typeOf = value->IsTypeofExpression();
        if (typeOf) {
            value = value->AsTypeofExpression()->Argument();
        } else if (!value->IsIdentifier()) {
            std::swap(value, marker);
        }
        if (!value->IsIdentifier() || marker->TsType() == nullptr || ContainsTypeError(marker->TsType())) {
            return step;
        }
        auto *variable = ObservedBinding(value->AsIdentifier());
        if (variable == nullptr) {
            return step;
        }
        bool const markerTypeOf = marker->IsTypeofExpression();
        auto *other = markerTypeOf ? marker->AsTypeofExpression()->Argument() : marker;
        auto *otherVariable = other->IsIdentifier() ? ObservedBinding(other->AsIdentifier()) : nullptr;
        if (otherVariable != nullptr && !variable->TsType()->IsPrimitiveType() && other->TsType() != nullptr &&
            !other->TsType()->IsPrimitiveType()) {
            ComparedValue left {variable, typeOf};
            ComparedValue right {otherVariable, markerTypeOf};
            auto found = std::find_if(compared_.begin(), compared_.end(), [&](auto const &pair) {
                return pair.marker == nullptr && pair.left == left && pair.right == right && pair.strict == strict;
            });
            if (found == compared_.end()) {
                compared_.push_back({left, right, strict, NewAtom()});
                step.atom = compared_.back().atom;
            } else {
                step.atom = found->atom;
            }
        }
        if (!step.atom && use_ == Use::REFINEMENT) {
            auto *tested = const_cast<Type *>(marker->TsType());
            if (tested->IsNullType() || tested->IsUndefinedType() || tested->IsStringLiteralType()) {
                // A checked operand type can restrict a local after an actual
                // comparison. It cannot certify the outcome of that comparison
                // for reachability or lowering.
                step.atom = NewAtom();
                compared_.push_back({{variable, typeOf}, {}, strict, *step.atom, tested});
            }
        }
        if (negate && step.atom.has_value()) {
            step.atom = diagram_.Not(*step.atom);
        }
        return step;
    }

    Checker *const checker_;
    ConditionInputs &inputs_;
    varbinder::Variable const *const read_;
    ir::Identifier const *const copiedFrom_;
    Use const use_;
    bool usesMutableInput_ {false};
    DecisionDiagram diagram_;
    size_t nextAtom_ {0};
    std::vector<Formula> observed_;
    // Declared types constrain source refinements. A runtime branch may only be
    // folded from facts about the values actually tested, even after an unchecked cast.
    std::vector<Formula> domains_;
    std::vector<Formula> storedFacts_;
    std::unordered_map<varbinder::Variable const *, std::vector<ValueTest>> predicates_;
    std::unordered_map<varbinder::Variable const *, bool> stable_;
    std::unordered_map<ir::ScriptFunction const *, AssignedVariables> writes_;
    std::map<ValueCondition, std::unordered_map<ir::Expression const *, Outcomes>> expressions_;
    std::vector<ComparedValues> compared_;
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
        state.conditionInputs_->Synchronize(state.facts_.aliases);
        StableConditions inference(checker, *state.conditionInputs_, StableConditions::Use::EVALUATION);
        for (auto const &condition : state.facts_.conditions) {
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
    if (variable == nullptr || variable->TsType() == nullptr || ContainsTypeError(variable->TsType())) {
        return;
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    auto &inputs = *state.conditionInputs_;
    inputs.Synchronize(state.facts_.aliases);
    StableConditions inference(checker, inputs);
    auto *origin = inference.InitializedOrigin(variable, initializer);
    if (origin == nullptr) {
        return;
    }
    auto previous = inputs.aliases.find(variable);
    state.facts_.aliases = checker->Allocator()->New<ConditionAlias>(
        variable, initializer, origin, state.facts_.aliases, previous == inputs.aliases.end() ? nullptr : previous->second);
    // The origin already describes this successfully copied value. Keeping an
    // independent initializer refinement on the copy could mask a later guard
    // on the origin. Ordinary stores cannot replace either eligible binding.
    if (origin != variable) {
        state.facts_.types.erase(variable);
    }
    inputs.Synchronize(state.facts_.aliases);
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
    state.facts_.conditions.clear();
    auto refinements = GetIndependentConditionRefinements(checker, expression, value, PredicateInput::DECLARED);
    for (auto [variable, selected] : refinements) {
        state.RemoveSmartCast(GetRefinementOrigin(state, variable));
        state.RefineByPredicate(variable, DiagnosticBindingType(checker, variable, selected));
    }
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    state.conditionInputs_->Synchronize(state.facts_.aliases);
    StableConditions inference(checker, *state.conditionInputs_);
    if (inference.Observe(expression, value)) {
        // Alias implications are valid in this counterfactual declared domain,
        // but prefix observations and prefix-specific type covers are not inputs.
        state.facts_.conditions.push_back({expression, value});
        inference.Refine(true);
    }
}

void ApplyConditionRefinements(Checker *checker, ir::Expression *expression, bool value)
{
    std::optional<ConditionFacts> diagnosticFacts;
    auto refinements = GetIndependentConditionRefinements(checker, expression, value, PredicateInput::CURRENT);
    for (auto [variable, selected] : refinements) {
        if (selected != nullptr && checker->Relation()->IsSubtypeOf(selected, checker->GlobalNeverType())) {
            // LEGACY empty-edge recovery: the structured controller has no
            // shared edge certificate for every supported predicate. Retain
            // source diagnostics in its declared domain instead of producing
            // spurious member errors from a newly precise, impossible prefix.
            // This does not remove the arm from execution/result computers;
            // their joint graph migration must retire this conservative policy.
            if (!diagnosticFacts.has_value()) {
                diagnosticFacts = GetIndependentConditionRefinements(checker, expression, value, PredicateInput::DECLARED);
            }
            auto found = diagnosticFacts->find(variable);
            selected = found == diagnosticFacts->end() ? nullptr : DiagnosticBindingType(checker, variable, found->second);
            auto &state = checker->Analyzer().State();
            state.RemoveSmartCast(GetRefinementOrigin(state, variable));
        }
        checker->Analyzer().State().RefineByPredicate(variable, selected);
    }
    ConditionObservation observation {expression, value};
    ApplyConditionObservations(checker, {&observation, 1});
}

void ApplyConditionObservations(Checker *checker, Span<ConditionObservation const> observations)
{
    if (observations.Empty()) {
        return;
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    state.conditionInputs_->Synchronize(state.facts_.aliases);
    StableConditions inference(checker, *state.conditionInputs_);
    auto &conditions = state.facts_.conditions;
    auto const previousCount = conditions.size();
    bool hasObservation = false;
    for (auto const &observation : observations) {
        bool const observed = inference.Observe(observation.expression, observation.value);
        hasObservation |= observed;
        if ((observed || inference.UsesMutableInput()) &&
            std::find(conditions.begin(), conditions.end(), observation) == conditions.end()) {
            conditions.push_back(observation);
        }
    }
    if (hasObservation) {
        for (auto const &condition : Span<ConditionObservation const>(conditions.data(), previousCount)) {
            inference.Observe(condition.expression, condition.value);
        }
        inference.Refine(false);
    }
}

Type *FlowState::GetSmartCast(ir::Identifier const *read) const
{
    auto *variable = read->Variable();
    auto *type = GetSmartCast(variable);
    if (facts_.conditions.empty() || conditionInputs_ == nullptr || diagnosticOnly_) {
        return type;
    }
    auto &inputs = *conditionInputs_;
    inputs.Synchronize(facts_.aliases);
    type = StableConditions(parent_, inputs, StableConditions::Use::EVALUATION).StoredType(read, facts_.conditions, type);
    // The binding's immutable initializer can retain an earlier value of a
    // replaceable local. Check its source read against the predicate's read.
    ir::Identifier const *copiedFrom = nullptr;
    auto alias = inputs.aliases.find(GetRefinementOrigin(*this, variable));
    if (alias != inputs.aliases.end() && alias->second->initializer->IsIdentifier()) {
        auto *source = alias->second->initializer->AsIdentifier();
        if (inputs.predicateInputs.count(source->Variable()) != 0 &&
            parent_->Relation()->IsIdenticalTo(variable->TsType(), source->Variable()->TsType())) {
            copiedFrom = source;
        }
    }
    if (copiedFrom == nullptr && inputs.predicateInputs.count(variable) == 0) {
        return type;
    }
    StableConditions inference(parent_, inputs, StableConditions::Use::REFINEMENT, variable, copiedFrom);
    bool observed = false;
    for (auto const &condition : facts_.conditions) {
        if (CheckedOperations::IsReadGuardedBy(parent_, read, condition)) {
            observed |= inference.Observe(condition.expression, condition.value);
        }
    }
    auto *selected = observed ? inference.Refine(false, type) : nullptr;
    return selected == nullptr ? type : selected;
}

}  // namespace ark::es2panda::checker
