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
#include "checker/constantValue.h"
#include "checker/queryCacheScope.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/typeofExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/variableDeclarator.h"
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

static bool IsBindingRead(ir::Expression const *expression)
{
    return expression->IsIdentifier() || (expression->IsThisExpression() && expression->Variable() != nullptr);
}

varbinder::Variable const *GetRefinableVariable(Checker *checker, ir::Expression const *value)
{
    if (!IsBindingRead(value) || value->TsType() == nullptr || ContainsTypeError(value->TsType())) {
        return nullptr;
    }
    auto *variable = value->Variable();
    if (CheckedOperations::MayBeReplaced(checker, variable, util::Helpers::GetContainingFunction(value)) ||
        variable->TsType() == nullptr || variable->TsType()->IsMethodType()) {
        return nullptr;
    }
    return value->TsType()->IsPrimitiveType() ? nullptr : variable;
}

static bool IsStrictEquality(lexer::TokenType op)
{
    return op == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL || op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
}

static bool IsNegatedEquality(lexer::TokenType op)
{
    return op == lexer::TokenType::PUNCTUATOR_NOT_EQUAL || op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
}

std::optional<TypeofComparison> GetTypeofComparison(ir::BinaryExpression const *binary)
{
    auto op = binary->OperatorType();
    if (op != lexer::TokenType::PUNCTUATOR_EQUAL && op != lexer::TokenType::PUNCTUATOR_STRICT_EQUAL) {
        return std::nullopt;
    }
    auto *value = binary->Left();
    auto *tag = binary->Right();
    if (tag->IsTypeofExpression()) {
        std::swap(value, tag);
    }
    // Only a written string literal can introduce a typeof guard.
    if (!value->IsTypeofExpression() || !tag->IsStringLiteral() || tag->OriginalNode() != nullptr) {
        return std::nullopt;
    }
    return TypeofComparison {value->AsTypeofExpression()->Argument(), tag->AsStringLiteral()->Str()};
}

static bool IsComparisonType(Type const *type)
{
    return type != nullptr && !ContainsTypeError(type) && !type->IsMethodType() && !type->IsExtensionFuncHelperType();
}

std::optional<bool> GetKnownComparisonResult(Checker *checker, ir::BinaryExpression *binary)
{
    auto *left = binary->Left();
    auto *right = binary->Right();
    auto usable = [](Type const *type) { return IsComparisonType(type) && !type->IsNeverType(); };
    if (!usable(left->TsType()) || !usable(right->TsType())) {
        return std::nullopt;
    }
    if (auto known = TryResolveConditionalTestValue(checker, binary); known.has_value()) {
        return known;
    }
    auto empty = [checker](Type *type) {
        return type != nullptr && checker->Relation()->IsSubtypeOf(type, checker->GlobalNeverType());
    };
    if (binary->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF) {
        // The runtime carrier of an intersection can lose a conjunct.
        // For I & C, the negative edge of "instanceof I" is still empty.
        if (empty(ExcludeInstanceof(checker, left->TsType(), right->TsType()))) {
            return true;
        }
        return std::nullopt;
    }

    // Use the types at the two reads. Replaying a guard in the current flow
    // would lose intervening writes. Equality can relate distinct types (for
    // example Int and Double), so an empty type intersection is insufficient.
    if (auto comparison = GetTypeofComparison(binary)) {
        auto *source = const_cast<Type *>(comparison->operand->TsType());
        if (usable(source)) {
            if (empty(NarrowByTypeof(checker, source, comparison->tag, true))) {
                return false;
            }
            if (empty(NarrowByTypeof(checker, source, comparison->tag, false))) {
                return true;
            }
        }
        return std::nullopt;
    }
    auto *lhs = checker->MaybeBoxType(left->TsType());
    auto *rhs = checker->MaybeBoxType(right->TsType());
    bool const strict = IsStrictEquality(binary->OperatorType());
    bool const negate = IsNegatedEquality(binary->OperatorType());
    if (left->IsIdentifier() && right->IsIdentifier() && left->Variable() == right->Variable() &&
        GetRefinableVariable(checker, left) != nullptr && empty(NarrowBySelfInequality(checker, lhs))) {
        return !negate;
    }
    if (empty(NarrowByEquality(checker, lhs, rhs, strict)) || empty(NarrowByEquality(checker, rhs, lhs, strict))) {
        return negate;
    }
    if (empty(NarrowByInequality(checker, lhs, rhs, strict)) || empty(NarrowByInequality(checker, rhs, lhs, strict))) {
        return !negate;
    }
    return std::nullopt;
}

// A written arm with no value in the declared input domain still receives
// ordinary name and member checking. Never cannot supply a receiver for it.
static Type *DiagnosticBindingType(Checker *checker, varbinder::Variable const *variable, Type *selected)
{
    return selected != nullptr && checker->Relation()->IsSubtypeOf(selected, checker->GlobalNeverType())
               ? variable->TsType()
               : selected;
}

void ApplyCaseMiss(Checker *checker, ir::Expression const *value, ir::Expression const *label)
{
    auto *variable = GetRefinableVariable(checker, value);
    if (variable == nullptr || !IsComparisonType(label->TsType())) {
        return;
    }
    auto &state = checker->Analyzer().State();
    auto *current = state.GetSmartCast(variable);
    if (current != nullptr && current->IsPrimitiveType()) {
        return;
    }
    auto *source = current != nullptr ? current : const_cast<Type *>(value->TsType());
    auto *missed = NarrowByInequality(checker, source, const_cast<Type *>(label->TsType()), false);
    state.RefineByPredicate(variable, value, DiagnosticBindingType(checker, variable, missed));
}

static Type *LocalTypeBound(Checker *checker, varbinder::Variable const *variable, Type *type)
{
    auto *relation = checker->Relation();
    return type != nullptr && !ContainsTypeError(type) && !relation->IsSubtypeOf(variable->TsType(), type) &&
                   !relation->IsSubtypeOf(type, checker->GlobalNeverType()) &&
                   relation->IsSubtypeOf(type, variable->TsType())
               ? type
               : nullptr;
}

std::vector<std::pair<varbinder::Variable const *, Type *>> GetConditionTypeBounds(Checker *checker,
                                                                                   ir::Expression const *expression,
                                                                                   bool value)
{
    std::vector<std::pair<varbinder::Variable const *, Type *>> bounds;
    auto add = [&](varbinder::Variable const *variable, Type *type) {
        if (auto *bound = LocalTypeBound(checker, variable, type); bound != nullptr) {
            bounds.emplace_back(variable, bound);
        }
    };
    auto *binary = expression->IsBinaryExpression() ? expression->AsBinaryExpression() : nullptr;
    if (binary != nullptr && binary->IsEquality()) {
        if (auto comparison = GetTypeofComparison(binary)) {
            if (auto *variable = GetRefinableVariable(checker, comparison->operand)) {
                auto *source = const_cast<Type *>(comparison->operand->TsType());
                add(variable, NarrowByTypeof(checker, source, comparison->tag, value));
            }
            return bounds;
        }
        auto op = binary->OperatorType();
        auto compare = value != IsNegatedEquality(op) ? NarrowByEquality : NarrowByInequality;
        auto narrow = [&](ir::Expression const *read, ir::Expression const *other) {
            auto *variable = GetRefinableVariable(checker, read);
            if (variable != nullptr && IsComparisonType(other->TsType())) {
                auto *source = const_cast<Type *>(read->TsType());
                auto *tested = const_cast<Type *>(other->TsType());
                add(variable, compare(checker, source, tested, IsStrictEquality(op)));
            }
        };
        narrow(binary->Left(), binary->Right());
        if (!IsBindingRead(binary->Left()) || binary->Left()->Variable() != binary->Right()->Variable()) {
            narrow(binary->Right(), binary->Left());
        }
        return bounds;
    }
    if (binary != nullptr && binary->OperatorType() != lexer::TokenType::KEYW_INSTANCEOF) {
        return {};
    }
    auto *operand = binary == nullptr ? expression : binary->Left();
    auto *variable = GetRefinableVariable(checker, operand);
    if (variable == nullptr) {
        return {};
    }
    auto *source = const_cast<Type *>(operand->TsType());
    if (binary == nullptr) {
        add(variable, NarrowByTruthiness(checker, source, value));
        return bounds;
    }
    auto *target = const_cast<Type *>(binary->Right()->TsType());
    if (target == nullptr || target->IsTypeError()) {
        return {};
    }
    auto *selected = value ? NarrowByInstanceof(checker, source, target, false)
                           : ExcludeInstanceof(checker, source, target);
    add(variable, selected);
    return bounds;
}

bool HasOnlyLiteralCases(ir::SwitchStatement const *statement)
{
    auto const &cases = statement->Cases();
    return std::all_of(cases.begin(), cases.end(), [](auto *clause) {
        return clause->Test() == nullptr || clause->Test()->IsLiteral();
    });
}

Type *GetCaseTypeBound(Checker *checker, ir::Expression const *discriminant, ir::Expression const *label, bool matched)
{
    auto *variable = GetRefinableVariable(checker, discriminant);
    if (variable == nullptr || !IsComparisonType(label->TsType())) {
        return nullptr;
    }
    auto compare = matched ? NarrowByEquality : NarrowByInequality;
    auto *source = const_cast<Type *>(discriminant->TsType());
    auto *tested = const_cast<Type *>(label->TsType());
    return LocalTypeBound(checker, variable, compare(checker, source, tested, false));
}

Type *GetLiteralSwitchMissBound(Checker *checker, ir::SwitchStatement const *statement)
{
    auto *value = statement->Discriminant();
    auto *binding = GetRefinableVariable(checker, value);
    if (binding == nullptr) {
        return nullptr;
    }
    auto *remaining = const_cast<Type *>(value->TsType());
    for (auto *clause : statement->Cases()) {
        auto *test = clause->Test();
        if (test != nullptr && IsComparisonType(test->TsType())) {
            remaining = NarrowByInequality(checker, remaining, const_cast<Type *>(test->TsType()), false);
        }
    }
    return LocalTypeBound(checker, binding, remaining);
}

struct ConditionInputs final {
    AssignedVariables predicateInputs;
    // Checked immutable copies, independent of the current path's predicates.
    std::unordered_map<varbinder::Variable const *, varbinder::Variable const *> origins;
};

struct StringExclusions final {
    ir::ScriptFunction const *observer;
    std::vector<util::StringView> literals;
};

FlowState FlowState::ForkForTrial() const
{
    auto trial = *this;
    if (conditionInputs_ != nullptr) {
        trial.conditionInputs_ = std::make_shared<ConditionInputs>(*conditionInputs_);
    }
    return trial;
}

template <class Predicate>
static bool ValueComesFromRead(Checker *checker, ir::Expression const *expression, Predicate const &matches)
{
    if (IsBindingRead(expression)) {
        return matches(expression);
    }
    if (!expression->IsConditionalExpression()) {
        return false;
    }
    auto operands =
        GetConditionalValueOperands(checker, const_cast<ir::ConditionalExpression *>(expression->AsConditionalExpression()));
    return std::any_of(operands.begin(), operands.end(), [](auto *operand) { return operand != nullptr; }) &&
           std::all_of(operands.begin(), operands.end(), [&](auto *operand) {
               return operand == nullptr || ValueComesFromRead(checker, operand, matches);
           });
}

static AssignedVariables DiagnosticConditionWrites(Checker *checker, ir::Expression const *expression)
{
    AssignedVariables writes;
    auto *graph = CheckedOperations::BoundBody(checker, util::Helpers::GetContainingFunction(expression));
    auto range = graph != nullptr ? graph->EvaluationOf(expression) : std::nullopt;
    std::optional<ControlFlowGraph> detached;
    if (!range.has_value()) {
        graph = &detached.emplace(expression);
    }
    auto entry = range.has_value() ? range->entry : graph->Entry();
    // Start at the predicate independently of the facts that made this arm
    // unreachable. The graph still follows literal short-circuit evaluation.
    for (auto point : graph->ReachableWithin(expression, entry)) {
        auto const &operation = graph->Nodes()[point];
        if (auto *binding = operation.WrittenVariable(); binding != nullptr ||
            operation.operation == FlowOperation::UNKNOWN_WRITE ||
            (operation.operation == FlowOperation::WRITE && operation.source->IsIdentifier())) {
            writes.insert(binding);
        }
    }
    return writes;
}

static bool AssignsBinding(Checker *checker, ir::ScriptFunction const *function,
                           varbinder::Variable const *variable)
{
    auto *graph = CheckedOperations::BoundBody(checker, function);
    // There is no lifetime proof for a detached generated fragment.
    return graph == nullptr || graph->Assigns(variable);
}

static ir::AstNode const *EnclosingLoop(ir::AstNode const *node)
{
    for (; node != nullptr && !node->IsScriptFunction(); node = node->Parent()) {
        if (node->IsWhileStatement() || node->IsDoWhileStatement() || node->IsForUpdateStatement() ||
            node->IsForOfStatement()) {
            return node;
        }
    }
    return nullptr;
}

static bool IsStableBinding(Checker *checker, varbinder::Variable const *variable,
                            ir::ScriptFunction const *observer = nullptr)
{
    if (!CanRefineVariable(variable)) {
        return false;
    }
    auto *declaration = variable->Declaration();
    auto *node = declaration->Node();
    auto *function = node == nullptr ? nullptr
                     : node->IsScriptFunction() ? node->AsScriptFunction() : util::Helpers::GetContainingFunction(node);
    auto *scopeOwner = variable->GetScope()->Node();
    auto *scopeFunction = scopeOwner == nullptr ? nullptr
                          : scopeOwner->IsScriptFunction() ? scopeOwner->AsScriptFunction()
                                                           : util::Helpers::GetContainingFunction(scopeOwner);
    // Cloned/generated declarations must be attached to their actual body.
    // An old declaration node is not evidence about a new binding's writes.
    bool const stable = function != nullptr && scopeFunction == function && variable->TsType() != nullptr &&
                        !ContainsTypeError(variable->TsType()) && !variable->TsType()->IsMethodType() &&
                        !variable->TsType()->IsExtensionFuncHelperType() &&
                        (declaration->IsLetOrConstDecl() || declaration->IsParameterDecl()) &&
                        (variable->HasFlag(varbinder::VariableFlags::LOCAL) || declaration->IsParameterDecl());
    if (!stable || AssignsBinding(checker, function, variable)) {
        return false;
    }
    // Each iteration supplies a fresh binding. A closure created in that
    // iteration always sees its own captured slot. In the loop body itself
    // a saved predicate could come from a previous iteration, so only the
    // graph's reaching stores can establish which value was tested.
    auto *loop = EnclosingLoop(node);
    return loop == nullptr || (observer != nullptr && ir::IsInSubtree(observer, loop));
}

static ir::Expression const *ValuePreservingInitializer(Checker *checker, varbinder::Variable const *variable)
{
    if (!variable->Declaration()->IsLetOrConstDecl()) {
        return nullptr;
    }
    auto *name = variable->Declaration()->Node();
    auto *declarator = name != nullptr ? name->Parent() : nullptr;
    if (declarator == nullptr || !declarator->IsVariableDeclarator() ||
        declarator->AsVariableDeclarator()->Id() != name || name->Variable() != variable) {
        return nullptr;
    }
    auto *init = declarator->AsVariableDeclarator()->Init();
    return init != nullptr && init->TsType() != nullptr && !ContainsTypeError(init->TsType()) &&
                   checker->Relation()->IsSubtypeOf(checker->MaybeBoxType(init->TsType()),
                                                     checker->MaybeBoxType(variable->TsType()))
               ? init
               : nullptr;
}

ir::Expression const *StableInitializer(Checker *checker, varbinder::Variable const *variable)
{
    return IsStableBinding(checker, variable) ? ValuePreservingInitializer(checker, variable) : nullptr;
}

varbinder::Variable const *GetRefinementOrigin(Checker *checker, varbinder::Variable const *variable)
{
    if (!HasLocalStorage(variable) || !variable->Declaration()->IsLetOrConstDecl()) {
        return variable;
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    auto &origins = state.conditionInputs_->origins;
    AssignedVariables active;
    bool recursive = false;
    auto findOrigin = [&](auto &self, varbinder::Variable const *binding) -> varbinder::Variable const * {
        if (auto found = origins.find(binding); found != origins.end()) {
            return found->second;
        }
        auto *init = StableInitializer(checker, binding);
        if (init == nullptr) {
            return binding;
        }
        if (!active.insert(binding).second) {
            recursive = true;
            return nullptr;
        }
        // Every syntactic value operand must forward the same immutable
        // binding. A fact established by the current branch cannot determine
        // this identity. This also keeps the answer independent of an
        // initializer's provisional condition result during argument inference.
        auto operandOrigin = [&](auto &from, ir::Expression const *expression) -> varbinder::Variable const * {
            if (expression->IsConditionalExpression()) {
                auto *choice = expression->AsConditionalExpression();
                auto *yes = from(from, choice->Consequent());
                return yes != nullptr && yes == from(from, choice->Alternate()) ? yes : nullptr;
            }
            if (!IsBindingRead(expression)) {
                return nullptr;
            }
            auto *source = expression->Variable();
            if (!IsStableBinding(checker, source) ||
                !checker->Relation()->IsIdenticalTo(binding->TsType(), source->TsType())) {
                return nullptr;
            }
            return self(self, source);
        };
        auto *origin = operandOrigin(operandOrigin, init);
        active.erase(binding);
        if (origin != nullptr && !recursive) {
            origins.emplace(binding, origin);
        }
        return origin != nullptr ? origin : binding;
    };
    auto *origin = findOrigin(findOrigin, variable);
    return recursive ? variable : origin;
}

// Observations identify values. An immutable copy preserves its source's
// identity. A replaceable local needs a proof at the read that no intervening
// write changed it. A getter with unknown behavior can give either outcome.
// Initializer formulas use declared domains so that a branch's refinement
// cannot become an unconditional property of a saved Boolean.
class StableConditions final {
    using Formula = DecisionDiagram::Formula;
    enum class Predicate { NULL_VALUE, UNDEFINED_VALUE, TRUTH, NULLISH };
    using ValueCondition = std::variant<Predicate, util::StringView>;
    using TestTarget = std::variant<Type *, util::StringView>;
    enum class TestKind { INSTANCEOF, TYPEOF, STRING_EQUAL, EQUAL, TRUTH };
    struct ValueTest final {
        TestTarget target;
        TestKind kind;
        Formula atom;
    };
    struct ComparedValues {
        varbinder::Variable const *left;
        varbinder::Variable const *right;
        bool strict;
        Formula atom;
        Type *marker {nullptr};
    };

public:
    enum class Use { REFINEMENT, EVALUATION };
    StableConditions(Checker *checker, ConditionInputs &inputs, ir::ScriptFunction const *observer,
                     Use use = Use::REFINEMENT,
                     ir::Expression const *read = nullptr, Span<CheckedOperations::StoredValue const> copiedFrom = {},
                     AssignedVariables const *diagnosticWrites = nullptr)
        : checker_(checker),
          inputs_(inputs),
          observer_(observer),
          read_(read),
          copiedFrom_(copiedFrom),
          use_(use),
          diagnosticWrites_(diagnosticWrites)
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

    // A failed string comparison leaves the type unchanged. Its false atom
    // satisfies the at-most-one constraint with every other spelling. We can
    // omit it unless another formula tests the same spelling. Keep the guards
    // themselves for reads that have to re-establish identity after a write.
    std::shared_ptr<StringExclusions const> ExcludedStrings() const
    {
        if (predicates_.size() != 1 || !domains_.empty() || !storedFacts_.empty()) {
            return {};
        }
        auto const &tests = predicates_.begin()->second;
        if (tests.size() != nextAtom_ || std::any_of(tests.begin(), tests.end(), [](auto const &test) {
                return test.kind != TestKind::STRING_EQUAL;
            })) {
            return {};
        }
        // Check each guard separately. A merge can retain only some operands
        // of a disjunction, and each must imply only negative literals.
        for (auto formula : observed_) {
            while (formula > 1) {
                auto const &node = diagram_.Nodes()[formula];
                if (node.high != 0) {
                    return {};
                }
                formula = node.low;
            }
            if (formula == 0) {
                return {};
            }
        }
        auto result = std::make_shared<StringExclusions>();
        result->observer = observer_;
        result->literals.reserve(tests.size());
        for (auto const &test : tests) {
            result->literals.push_back(std::get<util::StringView>(test.target));
        }
        return result;
    }

    void Replay(Span<FlowFacts::Condition const> conditions, ir::Expression const *test = nullptr)
    {
        bool deferred = false;
        for (auto const &[guard, exclusions] : conditions) {
            if (exclusions != nullptr && exclusions->observer == observer_) {
                deferred = true;
            } else {
                Observe(guard.expression, guard.value);
            }
        }
        if (!deferred) {
            return;
        }
        // Build the query and all general guards first. Their operands include
        // comparisons reached through saved booleans and initializers.
        if (test != nullptr) {
            Build(test);
        }
        for (auto const &[guard, exclusions] : conditions) {
            if (exclusions != nullptr && exclusions->observer == observer_ &&
                std::any_of(exclusions->literals.begin(), exclusions->literals.end(),
                            [&](auto literal) { return expressions_.count(literal) != 0; })) {
                Observe(guard.expression, guard.value);
            }
        }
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

    Type *StoredType(ir::Expression const *read, std::vector<FlowFacts::Condition> const &conditions, Type *current)
    {
        auto *variable = read->Variable();
        auto *frame = CheckedOperations::ReadFrame(checker_, read);
        if (frame == nullptr || variable->TsType()->IsPrimitiveType() || !AssignsBinding(checker_, frame->function_, variable)) {
            return current;
        }
        bool observed = false;
        for (auto const &condition : conditions) {
            observed |= Observe(condition.guard.expression, condition.guard.value);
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
        auto stores = CheckedOperations::ReachingValues(checker_, read, variable, nullptr, possible);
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

    Type *Refine(FlowFacts const &input, FlowFacts *output, bool declaredInputs, Type *readType = nullptr)
    {
        auto feasible = Observations();
        if (!declaredInputs) {
            feasible = diagram_.And(diagram_.And(feasible, Conjunction(domains_)), Conjunction(storedFacts_));
        }
        if ((predicates_.empty() && compared_.empty()) || feasible == 0) {
            // An inconsistent path has no runtime execution. Keep the existing
            // diagnostic-recovery types rather than introducing new errors or
            // manufacturing arbitrary memberships from an unreachable state.
            return nullptr;
        }
        auto values = diagram_.ForcedValues(feasible, nextAtom_);
        auto *readBinding = read_ == nullptr ? nullptr : read_->Variable();
        // An observation about a replaceable value applies to this read only.
        // Other facts derived along the way are local to the query.
        std::unordered_map<varbinder::Variable const *, Type *> local;
        auto get = [&](auto *variable) {
            if (read_ != nullptr || declaredInputs) {
                if (auto found = local.find(variable); found != local.end()) {
                    return found->second;
                }
            }
            if (declaredInputs) {
                return variable->TsType();
            }
            return variable == readBinding && readType != nullptr ? readType : input.GetType(checker_, variable);
        };
        auto publish = [&](auto *variable, Type *type) {
            if (read_ != nullptr || declaredInputs) {
                local.insert_or_assign(variable, type);
            } else {
                output->Refine(checker_, variable, type);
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
        if (declaredInputs) {
            for (auto [variable, type] : local) {
                output->types.erase(Canonical(variable));
                output->Refine(checker_, variable, type);
            }
        }
        auto result = local.find(readBinding);
        return result == local.end() ? nullptr : result->second;
    }

private:
    Type *RefinedType(Type *source, std::vector<ValueTest> const &tests, Formula feasible,
                      std::vector<int8_t> const &values, bool diagnostic)
    {
        std::map<size_t, ValueTest> alternatives;
        std::vector<Type *> excluded;
        auto apply = [&](Type *type, ValueTest const &test, bool matched) {
            auto *bound = TestBound(type, test, matched, diagnostic);
            return bound == nullptr ? type : bound;
        };
        for (auto const &test : tests) {
            auto variable = diagram_.Nodes()[test.atom].variable;
            if (values[variable] < 0 && test.kind == TestKind::EQUAL) {
                excluded.push_back(std::get<Type *>(test.target));
            } else if (values[variable] != 0) {
                source = apply(source, test, values[variable] > 0);
            } else {
                alternatives.emplace(variable, test);
            }
        }
        if (!excluded.empty()) {
            source = CreateDifferenceType(checker_, source, CreateUnionType(checker_, std::move(excluded)));
        }
        // One undecided test permits both outcomes. Join the value covers
        // of the satisfying paths when several tests constrain one binding.
        if (alternatives.size() < 2) {
            return checker_->GetNormalizedType(source);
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
                uses[pair.left].push_back(i);
                if (pair.right != nullptr && pair.left != pair.right) {
                    uses[pair.right].push_back(i);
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
                if (outcome < 0) {
                    auto *source = typeOf(pair.left);
                    refine(pair.left, source, NarrowBySelfInequality(checker_, source));
                }
                continue;
            }
            auto compare = outcome > 0 ? NarrowByEquality : NarrowByInequality;
            auto *left = typeOf(pair.left);
            auto *right = pair.marker != nullptr ? pair.marker : typeOf(pair.right);
            refine(pair.left, left, compare(checker_, left, right, pair.strict));
            if (pair.right != nullptr) {
                refine(pair.right, right, compare(checker_, right, left, pair.strict));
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
            if (step.atom) {
                // A guard establishes a fact about the binding as well as
                // its initializer, even when the initializer is fully known.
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

    bool CopiesRead(ir::Expression const *source, ir::Expression const *tested, CheckedOperations *frame)
    {
        AssignedVariables visiting;
        auto copies = [&](auto &self, ir::Expression const *read) -> bool {
            auto const *binding = read->Variable();
            if (binding == tested->Variable()) {
                return frame == CheckedOperations::ReadFrame(checker_, read) &&
                       frame->BoundGraph().ReadsSameValue(read, tested);
            }
            binding = Canonical(binding);
            auto *init = StableInitializer(checker_, binding);
            if (init == nullptr || !visiting.insert(binding).second) {
                return false;
            }
            bool const same = ValueComesFromRead(checker_, init, [&](auto *input) { return self(self, input); });
            visiting.erase(binding);
            return same;
        };
        return copies(copies, source);
    }

    varbinder::Variable const *ObservedBinding(ir::Expression const *identifier)
    {
        auto *variable = identifier->Variable();
        if (variable == nullptr) {
            return nullptr;
        }
        // A worker can observe a replacement between separate reads of a
        // captured slot. A test of one value supplies no fact for the next.
        if (CheckedOperations::MayBeReplaced(checker_, variable, util::Helpers::GetContainingFunction(identifier)) ||
            (diagnosticWrites_ != nullptr &&
             (diagnosticWrites_->count(variable) != 0 || diagnosticWrites_->count(nullptr) != 0))) {
            return nullptr;
        }
        bool const canTrack = CanRefineVariable(variable) && variable->TsType() != nullptr &&
                              !ContainsTypeError(variable->TsType()) && !variable->TsType()->IsMethodType() &&
                              !variable->TsType()->IsExtensionFuncHelperType();
        if (read_ != nullptr && variable == read_->Variable()) {
            auto *frame = CheckedOperations::ReadFrame(checker_, read_);
            return frame != nullptr && CopiesRead(identifier, read_, frame) ? Canonical(variable) : nullptr;
        }
        if (canTrack && !copiedFrom_.Empty() &&
            checker_->Relation()->IsIdenticalTo(read_->Variable()->TsType(), variable->TsType())) {
            auto *frame = CheckedOperations::ReadFrame(checker_, identifier);
            if (frame != nullptr && std::all_of(copiedFrom_.begin(), copiedFrom_.end(), [&](auto const &store) {
                    return ValueComesFromRead(checker_, store.expression,
                                              [&](auto *source) { return CopiesRead(source, identifier, frame); });
                })) {
                return read_->Variable();
            }
        }
        if (IsStable(variable) ||
            (diagnosticWrites_ != nullptr && GetRefinableVariable(checker_, identifier) != nullptr)) {
            return Canonical(variable);
        }
        if (canTrack) {
            inputs_.predicateInputs.insert(variable);
            usesMutableInput_ = true;
        }
        return nullptr;
    }

    bool IsStable(varbinder::Variable const *variable)
    {
        auto [found, inserted] = stable_.try_emplace(variable, false);
        if (inserted) {
            found->second = IsStableBinding(checker_, variable, observer_);
        }
        return found->second;
    }

    varbinder::Variable const *Canonical(varbinder::Variable const *variable)
    {
        return GetRefinementOrigin(checker_, variable);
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
            // A stable value can match at most one tag, one string spelling
            // and one of null or undefined. These groups are independent.
            for (auto kind : {TestKind::TYPEOF, TestKind::STRING_EQUAL, TestKind::EQUAL}) {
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
            if (other.kind == TestKind::TRUTH || other.kind == TestKind::EQUAL) {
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

    Type *TestBound(Type *source, ValueTest const &test, bool matched, bool diagnostic)
    {
        switch (test.kind) {
            case TestKind::INSTANCEOF: {
                auto *target = std::get<Type *>(test.target);
                return matched ? NarrowByInstanceof(checker_, source, target, diagnostic)
                               : ExcludeInstanceof(checker_, source, target);
            }
            case TestKind::TYPEOF:
                return NarrowByTypeof(checker_, source, std::get<util::StringView>(test.target), matched);
            case TestKind::STRING_EQUAL:
                return matched ? NarrowByEquality(checker_, source, checker_->GlobalBuiltinStringType(), true)
                               : source;
            case TestKind::EQUAL:
                return (matched ? NarrowByEquality : NarrowByInequality)(
                    checker_, source, std::get<Type *>(test.target), true);
            case TestKind::TRUTH:
                return NarrowByTruthiness(checker_, source, matched);
        }
        ES2PANDA_UNREACHABLE();
    }

    Formula FindTest(std::vector<ValueTest> const &tests, TestTarget const &target, TestKind kind)
    {
        for (auto const &test : tests) {
            if (test.kind != kind) {
                continue;
            }
            if (test.target == target) {
                return test.atom;
            }
            if (kind == TestKind::INSTANCEOF &&
                checker_->Relation()->IsIdenticalTo(std::get<Type *>(test.target), std::get<Type *>(target))) {
                return test.atom;
            }
        }
        return 0;
    }

    std::optional<Formula> PredicateForTest(ir::Expression const *value, TestTarget target, TestKind kind)
    {
        auto *variable = IsBindingRead(value) ? ObservedBinding(value) : nullptr;
        if (variable == nullptr) {
            return std::nullopt;
        }
        auto *declared = variable->TsType();
        auto &tests = predicates_[variable];
        auto *relation = checker_->Relation();
        if (auto existing = FindTest(tests, target, kind); existing != 0) {
            return existing;
        }
        ValueTest const newTest {target, kind, NewAtom()};
        auto *yes = TestBound(declared, newTest, true, false);
        auto *no = TestBound(declared, newTest, false, false);
        if (yes == nullptr && no == nullptr) {
            return std::nullopt;
        }
        auto literal = newTest.atom;
        if (kind == TestKind::INSTANCEOF) {
            // Source targets can overlap after erasure. Only the sets
            // accepted by the two runtime tests can prove exclusion.
            EffectiveTypeQuery query(checker_);
            auto *accepted = query.GetInstanceofUpperBound(std::get<Type *>(target));
            for (auto const &test : tests) {
                if (test.kind == kind) {
                    auto *other = query.GetInstanceofUpperBound(std::get<Type *>(test.target));
                    if (!ContainsTypeError(accepted) && !ContainsTypeError(other) &&
                        relation->IsIntersectionSubtypeOf(accepted, other, checker_->GlobalNeverType())) {
                        observed_.push_back(diagram_.Not(diagram_.And(test.atom, literal)));
                    }
                }
            }
        }
        tests.push_back(newTest);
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
        auto *literal = std::get_if<util::StringView>(&query);
        bool const testsTruth = query == ValueCondition {Predicate::TRUTH};
        FormulaStep step {input};
        auto forward = [&](ir::Expression const *source, ValueCondition test, bool invert = false) {
            step.kind = invert ? FormulaKind::NEGATION : FormulaKind::VALUE;
            step.children[0] = {source, test};
        };
        if (auto value = checker_->ConstantValue(expression)) {
            if (diagnosticWrites_ != nullptr && testsTruth) {
                return step;
            }
            if (literal != nullptr) {
                auto *text = std::get_if<util::StringView>(&*value);
                step.atom = static_cast<Formula>(text != nullptr && *text == *literal);
                return step;
            }
            auto predicate = std::get<Predicate>(query);
            bool const isNull = std::holds_alternative<constant::Null>(*value);
            bool const isUndefined = std::holds_alternative<constant::Undefined>(*value);
            bool yes = predicate == Predicate::TRUTH              ? constant::Truthy(*value)
                       : predicate == Predicate::NULL_VALUE        ? isNull
                       : predicate == Predicate::UNDEFINED_VALUE   ? isUndefined
                                                                  : isNull || isUndefined;
            step.atom = static_cast<Formula>(yes);
            return step;
        }
        if (IsBindingRead(expression)) {
            auto *binding = expression->Variable();
            auto *variable = ObservedBinding(expression);
            if (variable != nullptr) {
                step.atom = literal != nullptr
                                ? PredicateForTest(expression, *literal, TestKind::STRING_EQUAL)
                                : std::optional {ValuePredicate(predicates_[variable], variable->TsType(),
                                                                std::get<Predicate>(query))};
            }
            // A closure can observe a completed initialization in its enclosing
            // activation. Only immutable inputs can explain a later captured read.
            auto *origin = Canonical(binding);
            auto *initializer = IsStable(origin) ? ValuePreservingInitializer(checker_, origin) : nullptr;
            auto *readBinding = read_ == nullptr ? nullptr : read_->Variable();
            if (variable != nullptr && initializer != nullptr) {
                forward(initializer, query);
            } else if (diagnosticWrites_ == nullptr && binding != nullptr && binding != readBinding &&
                       (variable == nullptr || (variable == binding && binding->Declaration()->IsLetOrConstDecl()) ||
                        initializer != nullptr)) {
                // Following a mutable store in the enclosing body could cross
                // the backedge that created a different captured binding.
                if (util::Helpers::GetContainingFunction(expression) != observer_ &&
                    EnclosingLoop(expression) != nullptr) {
                    return step;
                }
                step.stores = CheckedOperations::ReachingValues(checker_, expression, binding, readBinding);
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
        if (!binary->IsEquality()) {
            return step;
        }
        if (auto comparison = GetTypeofComparison(binary)) {
            step.atom = PredicateForTest(comparison->operand, comparison->tag, TestKind::TYPEOF);
            return step;
        }
        bool const strict = IsStrictEquality(operation);
        bool const negate = IsNegatedEquality(operation);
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
        auto known = checker_->ConstantValue(marker);
        if (!known && (known = checker_->ConstantValue(value))) {
            std::swap(value, marker);
        }
        if (known) {
            if (auto *boolean = std::get_if<bool>(&*known); boolean && value->TsType() != nullptr &&
                checker_->MaybeUnboxType(value->TsType())->IsBooleanType()) {
                forward(value, Predicate::TRUTH, *boolean == negate);
                return step;
            }
            if (auto *text = std::get_if<util::StringView>(&*known)) {
                forward(value, *text, negate);
                return step;
            }
        }
        if (!IsBindingRead(value)) {
            std::swap(value, marker);
        }
        if (!IsBindingRead(value) || marker->TsType() == nullptr || ContainsTypeError(marker->TsType())) {
            return step;
        }
        auto *variable = ObservedBinding(value);
        if (variable == nullptr) {
            return step;
        }
        auto *other = IsBindingRead(marker) ? ObservedBinding(marker) : nullptr;
        if (other != nullptr && !variable->TsType()->IsPrimitiveType() && !marker->TsType()->IsPrimitiveType()) {
            auto found = std::find_if(compared_.begin(), compared_.end(), [&](auto const &pair) {
                return pair.left == variable && pair.right == other && pair.strict == strict;
            });
            if (found == compared_.end()) {
                compared_.push_back({variable, other, strict, NewAtom()});
                step.atom = compared_.back().atom;
            } else {
                step.atom = found->atom;
            }
        }
        if (!step.atom && use_ == Use::REFINEMENT && IsComparisonType(marker->TsType())) {
            // A match constrains the local even if the other operand is
            // computed. Different evaluations of that operand may produce
            // different values, so never reuse this atom for another test.
            step.atom = NewAtom();
            compared_.push_back({variable, nullptr, strict, *step.atom, const_cast<Type *>(marker->TsType())});
        }
        if (negate && step.atom.has_value()) {
            step.atom = diagram_.Not(*step.atom);
        }
        return step;
    }

    Checker *const checker_;
    ConditionInputs &inputs_;
    ir::ScriptFunction const *const observer_;
    ir::Expression const *const read_;
    Span<CheckedOperations::StoredValue const> const copiedFrom_;
    Use const use_;
    AssignedVariables const *const diagnosticWrites_;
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
        StableConditions inference(checker, *state.conditionInputs_, util::Helpers::GetContainingFunction(expression),
                                   StableConditions::Use::EVALUATION);
        inference.Replay(Span<FlowFacts::Condition const>(state.facts_.conditions), expression);
        value = inference.Evaluate(expression);
    }
    if (publication.IsComplete()) {
        expression->SetConditionValue(value);
    }
}

void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value)
{
    // An unselected arm has no executable input. Check its predicate against the
    // declared domain, preserving unrelated lexical facts, instead of imposing
    // an impossible prefix intersection (for example null & String). These
    // counterfactual covers belong only to the disposable diagnostic context.
    auto &state = checker->Analyzer().State();
    state.facts_.conditions.clear();
    auto writes = DiagnosticConditionWrites(checker, expression);
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    StableConditions inference(checker, *state.conditionInputs_, util::Helpers::GetContainingFunction(expression),
                               StableConditions::Use::REFINEMENT, nullptr, {}, &writes);
    if (inference.Observe(expression, value)) {
        // Alias implications are valid in this counterfactual declared domain,
        // but prefix observations and prefix-specific type covers are not inputs.
        state.facts_.conditions.push_back({{expression, value}});
        inference.Refine(state.facts_, &state.facts_, true);
    }
}

void RefineConditions(Checker *checker, ir::ScriptFunction const *function, FlowFacts &facts,
                      Span<ConditionObservation const> observations)
{
    if (observations.Empty()) {
        return;
    }
    auto &state = checker->Analyzer().State();
    if (state.conditionInputs_ == nullptr) {
        state.conditionInputs_ = std::make_shared<ConditionInputs>();
    }
    QueryCacheScope publication;
    StableConditions inference(checker, *state.conditionInputs_, function);
    auto &conditions = facts.conditions;
    auto const previousCount = conditions.size();
    bool hasObservation = false;
    bool stable = true;
    for (auto const &observation : observations) {
        bool const observed = inference.Observe(observation.expression, observation.value);
        hasObservation |= observed;
        stable &= !inference.UsesMutableInput();
        if ((observed || inference.UsesMutableInput()) &&
            std::none_of(conditions.begin(), conditions.end(),
                         [&](auto const &prior) { return prior.guard == observation; })) {
            conditions.push_back({observation});
        }
    }
    if (!hasObservation) {
        return;
    }
    if (stable && publication.IsComplete() && conditions.size() > previousCount) {
        auto exclusions = inference.ExcludedStrings();
        for (auto i = previousCount; i < conditions.size(); ++i) {
            conditions[i].exclusions = exclusions;
        }
    }
    inference.Replay(Span<FlowFacts::Condition const>(conditions.data(), previousCount));
    inference.Refine(facts, &facts, false);
}

Type *FlowState::GetSmartCast(ir::Expression const *read) const
{
    auto *variable = read->Variable();
    if (!CanRefineVariable(variable)) {
        return nullptr;
    }
    auto *type = GetSmartCast(variable);
    if (facts_.conditions.empty() || conditionInputs_ == nullptr || diagnosticOnly_ || variable->TsType() == nullptr) {
        return type;
    }
    auto &inputs = *conditionInputs_;
    auto *function = util::Helpers::GetContainingFunction(read);
    type = StableConditions(parent_, inputs, function, StableConditions::Use::EVALUATION)
               .StoredType(read, facts_.conditions, type);
    auto *origin = GetRefinementOrigin(parent_, variable);
    std::vector<CheckedOperations::StoredValue> copies;
    auto canBeSource = [&](auto *input) {
        return input != origin && parent_->Relation()->IsIdenticalTo(origin->TsType(), input->TsType());
    };
    // Immutable inputs already have a fact at the guard. Only replaceable
    // inputs need to be recorded for a later check of their own reads.
    if (!origin->TsType()->IsPrimitiveType() &&
        (std::any_of(inputs.predicateInputs.begin(), inputs.predicateInputs.end(), canBeSource) ||
         std::any_of(facts_.types.begin(), facts_.types.end(), [&](auto const &fact) { return canBeSource(fact.first); }))) {
        // Every path to this read must supply the tested value. Immutable
        // aliases share their origin's stores, including across a merge.
        copies = CheckedOperations::ReachingValues(parent_, read, origin, origin);
    }
    if (copies.empty() && inputs.predicateInputs.count(variable) == 0) {
        return type;
    }
    StableConditions inference(parent_, inputs, function, StableConditions::Use::REFINEMENT, read,
                               Span<CheckedOperations::StoredValue const>(copies));
    bool observed = false;
    for (auto const &condition : facts_.conditions) {
        if (CheckedOperations::IsReadGuardedBy(parent_, read, condition.guard)) {
            observed |= inference.Observe(condition.guard.expression, condition.guard.value);
        }
    }
    auto *selected = observed ? inference.Refine(facts_, nullptr, false, type) : nullptr;
    return selected == nullptr ? type : selected;
}

}  // namespace ark::es2panda::checker
