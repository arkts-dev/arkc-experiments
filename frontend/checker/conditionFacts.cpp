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
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/unaryExpression.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <map>
#include <optional>
#include <set>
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

std::optional<SmartCastTuple> GetEqualityRefinement(Checker *checker, ir::Expression *value, Type *tested, bool strict,
                                                    AssignedVariables const &changed)
{
    auto *variable = GetRefinableVariable(value, changed);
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
    auto *source = value->TsType();
    if (auto *current = checker->Analyzer().State().GetSmartCast(variable); current != nullptr) {
        if (current->IsPrimitiveType()) {
            return std::nullopt;  // Internal scalar facts do not carry reference membership.
        }
        // Switch compares a saved discriminant. With no intervening replacement,
        // both its checked type and earlier case misses still describe this value.
        source = CreateIntersectionType(checker, {source, current});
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
    auto *yes = checker->GetNormalizedType(CreateIntersectionType(checker, {source, tested}));
    auto *no = checker->GetNormalizedType(CreateDifferenceType(checker, source, tested));
    return SmartCastTuple {variable, yes, no};
}

// LEGACY instanceof refinement policy: recursive readonly qualification,
// whole-alternative subtraction and empty-success diagnostic recovery remain
// from the structured checker. This is a conservative binding computer, not a
// complete set-difference engine or a shared execution graph. In particular,
// the negative branch retains whole source alternatives; it does not compute
// their residual membership. Keep these limitations visible until value-flow
// analysis replaces this policy rather than hiding it in the type relation.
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

// Every value of these types passes its own runtime test. The predicate can
// also accept additional values after erasure. Subtract the written type on
// failure only when this inclusion is known. In particular an upper bound on
// the values accepted by the predicate cannot justify a negative refinement.
static bool CanExcludeFailedInstanceofTarget(Type const *type, std::set<Type const *> &active)
{
    if (type == nullptr || !active.insert(type).second) {
        return false;
    }
    bool result;
    if (type->IsTypeAliasType()) {
        result = CanExcludeFailedInstanceofTarget(type->AsTypeAliasType()->GetTargetType(), active);
    } else if (type->IsUnionType()) {
        auto const &members = type->AsUnionType()->ConstituentTypes();
        result = std::all_of(members.begin(), members.end(),
                             [&](auto *member) { return CanExcludeFailedInstanceofTarget(member, active); });
    } else {
        result = type->IsObjectType() || type->IsArrayType() || type->IsTupleType() || type->IsNullType() ||
                 type->IsUndefinedType() || type->IsVoidType() || type->IsNeverType() || type->IsAnyType();
    }
    active.erase(type);
    return result;
}

static std::pair<Type *, Type *> NarrowByInstanceof(Checker *checker, Type *source, Type *target)
{
    std::set<Type const *> visited;
    bool const canExclude = CanExcludeFailedInstanceofTarget(target, visited);
    source = checker->GetNormalizedType(source);
    std::vector<Type *> alternatives {source};
    if (source->IsUnionType()) {
        auto const &parts = source->AsUnionType()->ConstituentTypes();
        alternatives.assign(parts.begin(), parts.end());
    }
    auto *relation = checker->Relation();
    auto *never = checker->GlobalNeverType();
    std::vector<Type *> matched;
    std::vector<Type *> unmatched;
    for (auto *alternative : alternatives) {
        if (!relation->IsIntersectionSubtypeOf(alternative, target, never)) {
            visited.clear();
            auto *tested = HasReadonlyAccess(alternative, visited) ? checker->GetReadonlyType(target) : target;
            matched.push_back(checker->GetNormalizedType(CreateIntersectionType(checker, {alternative, tested})));
        }
        if (canExclude && !relation->IsSubtypeOf(alternative, target)) {
            unmatched.push_back(alternative);
        }
    }
    // Keep the full successful membership. On failure, subtract only whole
    // alternatives that the test always accepts. A remaining alternative is
    // an upper bound on that edge and retains its declaration's generic shape.
    // Body checking still checks unreachable branches for diagnostics. Use
    // the target in an empty success branch, preserving access restrictions.
    if (matched.empty()) {
        visited.clear();
        matched.push_back(HasReadonlyAccess(source, visited) ? checker->GetReadonlyType(target) : target);
    }
    auto *yes = checker->GetNormalizedType(CreateUnionType(checker, std::move(matched)));
    auto *no = unmatched.empty() ? nullptr : checker->GetNormalizedType(CreateUnionType(checker, std::move(unmatched)));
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
                                            AssignedVariables const &changed)
{
    if (expression->IsUnaryExpression()) {
        auto *unary = expression->AsUnaryExpression();
        if (unary->OperatorType() == lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK) {
            auto facts = ComputeConditionFacts(checker, unary->Argument(), changed);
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
            auto left = ComputeConditionFacts(checker, binary->Left(), changed);
            auto right = ComputeConditionFacts(checker, binary->Right(), changed);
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
            auto collect = [&](std::optional<SmartCastTuple> const &result) {
                if (result.has_value()) {
                    auto [variable, yes, no] = *result;
                    if (operation == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                        operation == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
                        std::swap(yes, no);
                    }
                    facts.emplace(variable, std::make_pair(yes, no));
                }
            };
            collect(GetEqualityRefinement(checker, value, literal->TsType(), strict, changed));
            collect(GetEqualityRefinement(checker, literal, value->TsType(), strict, changed));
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
    auto *source = identifier->TsType();
    std::pair<Type *, Type *> paths;
    if (tested == nullptr) {
        // False truthiness also admits zero, NaN, false and empty String.
        paths = {checker->GetNonNullishType(source), nullptr};
    } else {
        paths = NarrowByInstanceof(checker, source, tested);
    }
    return {{variable, paths}};
}

SmartCastTypes GetConditionRefinements(Checker *checker, ir::Expression *expression)
{
    // A fact observed before a write is not a fact about the binding after it.
    // Conservatively discard facts for bindings written anywhere in this condition
    // until flow tracks value versions. Captured mutable bindings are excluded too.
    auto const changed = checker->Analyzer().State().GetReassignedVariablesInNode(expression);
    auto facts = ComputeConditionFacts(checker, expression, changed);
    SmartCastTestArray result;
    for (auto const &[variable, paths] : facts) {
        if (paths.first != nullptr || paths.second != nullptr) {
            result.emplace_back(variable, paths.first, paths.second);
        }
    }
    return result.empty() ? std::nullopt : std::make_optional(std::move(result));
}

}  // namespace ark::es2panda::checker
