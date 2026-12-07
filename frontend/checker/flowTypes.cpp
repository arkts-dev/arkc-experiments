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
#include "checker/flowAnalysis.h"
#include "checker/flowState.h"
#include "checker/flowTypes.h"
#include "checker/semanticAnalyzer.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeNarrowing.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <iterator>
#include <map>
#include <utility>

namespace ark::es2panda::checker {

static std::vector<size_t> CommonObservations(std::vector<size_t> const &left, std::vector<size_t> const &right)
{
    std::vector<size_t> result;
    std::set_intersection(left.begin(), left.end(), right.begin(), right.end(), std::back_inserter(result));
    return result;
}

using AliasInitializers = std::unordered_map<varbinder::Variable const *, ir::Expression const *>;

static AssignedVariables ReadBindings(ir::AstNode const *root, AliasInitializers const &aliases)
{
    AssignedVariables result;
    std::vector<ir::AstNode const *> work {root};
    while (!work.empty()) {
        auto *node = work.back();
        work.pop_back();
        if (node->IsArrowFunctionExpression() || node->IsScriptFunction() || node->IsClassDefinition()) {
            continue;
        }
        if (node->IsIdentifier() && node->AsIdentifier()->IsReference() &&
            HasLocalStorage(node->AsIdentifier()->Variable())) {
            auto *variable = node->AsIdentifier()->Variable();
            if (result.insert(variable).second) {
                if (auto found = aliases.find(variable); found != aliases.end()) {
                    work.push_back(found->second);
                }
            }
        }
        node->Iterate([&](auto *child) { work.push_back(child); });
    }
    return result;
}

FlowConditions::FlowConditions(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts,
                               FlowTypes const *values)
{
    // A stable Boolean alias reads the inputs of its initialized predicate.
    // Include those dependencies when selecting relevant guards; the ordinary
    // predicate computer still owns their actual refinement semantics.
    AliasInitializers aliases;
    for (auto *alias = facts.aliases; alias != nullptr; alias = alias->previous) {
        aliases.emplace(alias->variable, alias->initializer);
    }
    auto const &nodes = graph.Nodes();
    std::map<std::pair<ir::AstNode const *, bool>, size_t> ids;
    std::vector<std::optional<size_t>> generated(nodes.size());
    auto addObservation = [&](FlowPoint point) {
        auto kind = nodes[point].operation;
        if (kind != FlowOperation::CONDITION_TRUE && kind != FlowOperation::CONDITION_FALSE) {
            return;
        }
        auto *expression = nodes[point].source->AsExpression();
        bool value = kind == FlowOperation::CONDITION_TRUE;
        auto [found, inserted] = ids.emplace(std::make_pair(expression, value), observations_.size());
        if (inserted) {
            observations_.push_back({expression, value, ReadBindings(expression, aliases)});
        }
        generated[point] = found->second;
    };
    // Both analyses must visit the same points once the value transfer has
    // selected a region or excluded known branch outcomes.
    if (values != nullptr) {
        for (auto point : values->points_) {
            addObservation(point);
        }
    } else {
        for (FlowPoint point = 0; point < nodes.size(); ++point) {
            addObservation(point);
        }
    }
    if (observations_.empty()) {
        return;
    }
    auto transfer = [&](FlowPoint point, std::vector<size_t> &output) {
        auto *written = nodes[point].WrittenVariable();
        bool const suspended = nodes[point].operation == FlowOperation::SUSPEND;
        if (written != nullptr || suspended) {
            auto changed = [&](varbinder::Variable const *variable) {
                return variable == written ||
                       (suspended && (variable->TsType() == nullptr ||
                                      !checker->Relation()->IsSubtypeOf(
                                          CheckedOperations::ExternalReplacementType(checker, variable, graph.Function()),
                                          checker->GlobalNeverType())));
            };
            output.erase(std::remove_if(output.begin(), output.end(),
                                        [&](auto observation) {
                                            auto const &inputs = observations_[observation].inputs;
                                            return std::any_of(inputs.begin(), inputs.end(), changed);
                                        }),
                         output.end());
        }
        if (generated[point].has_value()) {
            auto value = *generated[point];
            auto position = std::lower_bound(output.begin(), output.end(), value);
            if (position == output.end() || *position != value) {
                output.insert(position, value);
            }
        }
    };
    std::vector<bool> blocked;
    if (values != nullptr) {
        blocked = values->reachable_;
        blocked.flip();
    }
    conditions_ = SolveForward(graph, entry, std::vector<size_t> {}, transfer, CommonObservations, blocked);
}

std::vector<FlowConditions::Guard const *> FlowConditions::CommonAt(std::vector<FlowPoint> const &points) const
{
    if (points.empty() || conditions_.empty() || !conditions_[points.front()].has_value()) {
        return {};
    }
    auto common = *conditions_[points.front()];
    for (size_t i = 1; i < points.size() && !common.empty(); ++i) {
        if (!conditions_[points[i]].has_value()) {
            return {};
        }
        common = CommonObservations(common, *conditions_[points[i]]);
    }
    std::vector<Guard const *> result;
    result.reserve(common.size());
    for (auto id : common) {
        result.push_back(&observations_[id]);
    }
    return result;
}

bool FlowConditions::ContradictsLocalTest(Checker *checker, FlowPoint point, ir::Expression const *expression,
                                         bool value) const
{
    if (!expression->IsIdentifier() || conditions_.empty() || !conditions_[point].has_value()) {
        return false;
    }
    auto *binding = expression->AsIdentifier()->Variable();
    if (!CanRefineVariable(binding) || binding->TsType() == nullptr ||
        !checker->MaybeUnboxType(binding->TsType())->IsBooleanType()) {
        return false;
    }
    auto const &input = *conditions_[point];
    return std::any_of(input.begin(), input.end(), [&](size_t observation) {
        auto const &guard = observations_[observation];
        return guard.value != value && guard.expression->IsIdentifier() &&
               guard.expression->AsIdentifier()->Variable() == binding;
    });
}

bool HasLocalStorage(varbinder::Variable const *variable)
{
    auto *declaration = variable == nullptr ? nullptr : variable->Declaration();
    if (declaration == nullptr ||
        (!declaration->IsParameterDecl() && !declaration->IsVarDecl() && !declaration->IsLetOrConstDecl() &&
         !declaration->IsReadonlyDecl()) ||
        variable->IsGlobalVariable() || variable->HasFlag(varbinder::VariableFlags::PROPERTY)) {
        return false;
    }
    // Test the binding's storage, not an arbitrary number of parent scopes.
    // Nested namespace fields remain shared at any depth. Conversely, lexical
    // block locals in field initializers belong to the current evaluation even
    // when no function encloses their scope (optional chaining uses such locals).
    auto *scope = variable->GetScope();
    return scope != nullptr && !scope->IsClassScope() && !scope->IsGlobalScope() && !scope->IsModuleScope();
}

bool CanRefineVariable(varbinder::Variable const *variable)
{
    return HasLocalStorage(variable) && !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED);
}

static varbinder::Variable const *StoreTypeInput(Checker *checker, ControlFlowGraph::Node const &node)
{
    if (node.operation != FlowOperation::WRITE || !node.source->IsIdentifier()) {
        return nullptr;
    }
    auto *target = node.source->AsIdentifier()->Variable();
    auto *parent = node.source->Parent();
    if (parent == nullptr) {
        return nullptr;
    }
    // Every successfully compiled ++/-- preserves its operand's value type,
    // including numeric width overflow and boxed operands. Invalid operands are
    // diagnosed by ordinary checking; this transfer needs no numeric whitelist.
    if (parent->IsUpdateExpression()) {
        return target;
    }
    if (!parent->IsAssignmentExpression()) {
        return nullptr;
    }
    auto *assignment = parent->AsAssignmentExpression();
    if (assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION || assignment->Left() != node.source ||
        !assignment->Right()->IsIdentifier()) {
        return nullptr;
    }
    auto *source = assignment->Right()->AsIdentifier()->Variable();
    // Identical storage types rule out assignment conversions and changes of
    // readonly access. This copies a type cover, not a runtime value identity.
    // Subtype-preserving copies between different storage types require the
    // assignment qualification transfer before this domain can retain them.
    return CanRefineVariable(target) && CanRefineVariable(source) && target->TsType() != nullptr &&
                   source->TsType() != nullptr && checker->Relation()->IsIdenticalTo(target->TsType(), source->TsType())
               ? source
               : nullptr;
}

static std::vector<std::pair<varbinder::Variable const *, Type *>> OperationTypeBounds(
    Checker *checker, ControlFlowGraph::Node const &node)
{
    auto kind = node.operation;
    if (kind == FlowOperation::CONDITION_TRUE || kind == FlowOperation::CONDITION_FALSE) {
        return GetConditionTypeBounds(checker, node.source->AsExpression(), kind == FlowOperation::CONDITION_TRUE);
    }
    if (kind != FlowOperation::NON_NULLISH && kind != FlowOperation::TYPE_CAST) {
        return {};
    }
    auto *cast = kind == FlowOperation::TYPE_CAST ? node.source->AsTSAsExpression() : nullptr;
    auto *operand = cast == nullptr ? node.source->AsExpression() : cast->Expr();
    if (!operand->IsIdentifier() || operand->TsType() == nullptr || ContainsTypeError(operand->TsType())) {
        return {};
    }
    auto *variable = operand->AsIdentifier()->Variable();
    if (!CanRefineVariable(variable) || variable->TsType() == nullptr) {
        return {};
    }
    auto *source = const_cast<Type *>(operand->TsType());
    if (cast == nullptr) {
        return {{variable, checker->GetNonNullishType(source)}};
    }
    auto *target = const_cast<Type *>(cast->TsType());
    auto *relation = checker->Relation();
    if (target == nullptr || ContainsTypeError(target) || relation->IsSubtypeOf(source, target) ||
        relation->GetCastResult(source, target) == TypeRelation::CastResult::REJECTED) {
        return {};
    }
    auto *accepted = EffectiveTypeQuery(checker).GetCastUpperBound(source, target);
    if (!ContainsTypeError(accepted)) {
        if (auto *refined = NarrowByCast(checker, source, target, accepted); refined != nullptr) {
            return {{variable, refined}};
        }
    }
    return {};
}

FlowTypes::FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts,
                     std::vector<Type const *> const *stores, ControlFlowGraph::BranchFilter const &possible,
                     ControlFlowGraph::PointFilter const &within)
    : checker_(checker),
      graph_(graph),
      entry_(entry),
      stores_(stores),
      entryTypes_(facts.types.begin(), facts.types.end()),
      reachable_(graph.Nodes().size()),
      typeInputs_(graph.Nodes().size())
{
    // Preserve the existing stable initialization aliases at this entry. These
    // origins were established by ordinary initialization checking, not by
    // equal reaching-definition sets or by a repeated loop definition site.
    std::unordered_map<varbinder::Variable const *, varbinder::Variable const *> aliases;
    for (auto *alias = facts.aliases; alias != nullptr; alias = alias->previous) {
        if (aliases.emplace(alias->variable, alias->origin).second) {
            if (auto found = entryTypes_.find(alias->origin); found != entryTypes_.end()) {
                entryTypes_.emplace(alias->variable, found->second);
            }
        }
    }
    auto const &nodes = graph_.Nodes();
    auto recordBound = [&](FlowPoint point, varbinder::Variable const *variable, Type *type) {
        if (type == nullptr) {
            return;
        }
        if (auto alias = aliases.find(variable); alias != aliases.end()) {
            variable = alias->second;
        }
        typeBounds_[point].emplace_back(variable, type);
        needsQuery_.insert(variable);
    };
    std::unordered_set<ir::AstNode const *> switches;
    points_.push_back(entry_);
    reachable_[entry_] = true;
    for (size_t i = 0; i < points_.size(); ++i) {
        auto point = points_[i];
        typeInputs_[point] = StoreTypeInput(checker, nodes[point]);
        // Preparation supplies a store table for a bound graph. Only checked
        // operations supply type bounds on their normal edges.
        if (stores == nullptr) {
            auto kind = nodes[point].operation;
            if (kind == FlowOperation::CASE_MATCH || kind == FlowOperation::CASE_MISS) {
                auto *owner = nodes[point].source->Parent();
                if (owner != nullptr && owner->IsSwitchStatement() && switches.insert(owner).second) {
                    for (auto const &[clause, bound] : GetSwitchTypeBounds(checker, owner->AsSwitchStatement())) {
                        for (auto edge : graph.PointsFor(clause)) {
                            if (nodes[edge].operation == FlowOperation::CASE_MATCH) {
                                recordBound(edge, bound.variable, bound.matched);
                            } else if (nodes[edge].operation == FlowOperation::CASE_MISS) {
                                recordBound(edge, bound.variable, bound.unmatched);
                            }
                        }
                    }
                }
            } else {
                for (auto const &[variable, type] : OperationTypeBounds(checker, nodes[point])) {
                    recordBound(point, variable, type);
                }
            }
        }
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr && typeInputs_[point] != written) {
            needsQuery_.insert(written);
        }
        if (nodes[point].operation == FlowOperation::SUSPEND) {
            auto *function = graph_.Function();
            for (auto const &[variable, type] : entryTypes_) {
                (void)type;
                if (HasLocalStorage(variable) && variable->TsType() != nullptr &&
                    !checker_->Relation()->IsSubtypeOf(
                        CheckedOperations::ExternalReplacementType(checker_, variable, function),
                        checker_->GlobalNeverType())) {
                    needsQuery_.insert(variable);
                }
            }
        }
        for (auto next : nodes[point].successors) {
            if (reachable_[next] || (within && !within(nodes[next]))) {
                continue;
            }
            auto const &successor = nodes[next];
            bool const condition = successor.operation == FlowOperation::CONDITION_TRUE ||
                                   successor.operation == FlowOperation::CONDITION_FALSE;
            if (condition && possible &&
                !possible(successor.source->AsExpression(), successor.operation == FlowOperation::CONDITION_TRUE)) {
                continue;
            }
            reachable_[next] = true;
            points_.push_back(next);
        }
    }
    std::sort(points_.begin(), points_.end());
}

Type *FlowTypes::EntryType(varbinder::Variable const *variable) const
{
    auto found = entryTypes_.find(variable);
    return found != entryTypes_.end() ? found->second : variable->TsType();
}

Type *FlowTypes::TypeBoundAt(FlowPoint point, varbinder::Variable const *variable) const
{
    auto conditions = typeBounds_.find(point);
    if (conditions == typeBounds_.end()) {
        return nullptr;
    }
    auto const &bounds = conditions->second;
    auto bound = std::find_if(bounds.begin(), bounds.end(), [variable](auto const &entry) {
        return entry.first == variable;
    });
    return bound == bounds.end() ? nullptr : bound->second;
}

Type *FlowTypes::At(FlowPoint point, varbinder::Variable const *variable) const
{
    ES2PANDA_ASSERT(IsReachable(point) && variable->TsType() != nullptr);
    // Updates and self-copies retain the input cover. A loop with only those
    // stores needs no separate graph walk for each numeric binding.
    if (needsQuery_.find(variable) == needsQuery_.end()) {
        return EntryType(variable);
    }
    auto const &nodes = graph_.Nodes();
    std::unordered_map<varbinder::Variable const *, std::vector<bool>> visited;
    std::vector<std::pair<FlowPoint, varbinder::Variable const *>> work {{point, variable}};
    std::vector<Type *> origins;
    while (!work.empty()) {
        auto [current, binding] = work.back();
        work.pop_back();
        auto [found, inserted] = visited.try_emplace(binding, nodes.size(), false);
        (void)inserted;
        if (found->second[current]) {
            continue;
        }
        found->second[current] = true;
        if (current == entry_) {
            origins.push_back(EntryType(binding));
        }
        for (auto predecessor : graph_.Predecessors()[current]) {
            if (!reachable_[predecessor]) {
                continue;
            }
            auto const &node = nodes[predecessor];
            auto *stored = stores_ != nullptr ? (*stores_)[predecessor] : node.storedType;
            if (node.operation == FlowOperation::SUSPEND) {
                // Other activations may leave the value unchanged or publish a
                // replacement. Keep both paths; an unknown writer contributes
                // the declared domain, never an inferred RHS or generic bound.
                origins.push_back(CheckedOperations::ExternalReplacementType(checker_, binding, graph_.Function()));
                work.emplace_back(predecessor, binding);
            } else if (auto *type = TypeBoundAt(predecessor, binding); type != nullptr) {
                // The predicate covers the value on this predecessor even
                // when another predecessor established its cover differently.
                origins.push_back(type);
            } else if (node.WrittenVariable() != binding) {
                work.emplace_back(predecessor, binding);
            } else if (stored != nullptr && !checker_->Relation()->IsIdenticalTo(stored, binding->TsType())) {
                // A checked predicate may have narrowed this source copy at
                // its actual store. Retain that completed cover instead of
                // following the source back to its wider declared domain.
                origins.push_back(const_cast<Type *>(stored));
            } else if (auto *source = typeInputs_[predecessor]; source != nullptr) {
                work.emplace_back(predecessor, source);
            } else if (stored != nullptr) {
                origins.push_back(const_cast<Type *>(stored));
            } else {
                // LEGACY precision boundary: unknown effects and unchecked
                // stores contribute their declared storage cover. A future
                // checked-result query must own the actual operation's scope,
                // closed inputs and cached normal-flow effects. No unchecked
                // RHS estimate or optimistic AST metadata belongs here.
                return variable->TsType();
            }
        }
    }
    ES2PANDA_ASSERT(!origins.empty());
    return CreateUnionType(checker_, std::move(origins));
}

// Publish value covers without introducing stored-signature narrowing for a
// captured binding. Its existing fact was established by a predicate with an
// all-writes proof: retain that contract if still valid, otherwise discard it.
static Type *TransferredFact(Checker *checker, varbinder::Variable const *variable, Type *previous, Type *cover)
{
    if (ContainsTypeError(cover) || checker->Relation()->IsIdenticalTo(cover, variable->TsType())) {
        return nullptr;
    }
    if (variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        return previous != nullptr && checker->Relation()->IsSubtypeOf(cover, previous) ? previous : nullptr;
    }
    return cover;
}

FlowTransfer FlowTypes::Transfer(Checker *checker, ControlFlowGraph const &graph, FlowPoint exit, FlowFacts facts,
                                 ControlFlowGraph::BranchFilter const &possible)
{
    FlowTypes values(checker, graph, graph.Entry(), facts, nullptr, possible);
    if (!values.IsReachable(exit)) {
        return {FlowFacts::Unreachable(), {}};
    }
    for (auto *variable : values.needsQuery_) {
        if (!HasLocalStorage(variable) || variable->TsType() == nullptr) {
            continue;  // Accessor/method groups are not stored source values.
        }
        auto found = std::find_if(facts.types.begin(), facts.types.end(),
                                  [variable](auto const &fact) { return fact.first == variable; });
        auto *previous = found != facts.types.end() ? found->second : nullptr;
        auto *type = TransferredFact(checker, variable, previous, values.At(exit, variable));
        if (found != facts.types.end()) {
            if (type == nullptr) {
                facts.types.erase(found);
            } else {
                found->second = type;
            }
        } else if (type != nullptr) {
            facts.types.emplace_back(variable, type);
        }
    }
    FlowConditions conditions(checker, graph, graph.Entry(), facts, &values);
    std::vector<ConditionObservation> guards;
    for (auto *guard : conditions.CommonAt({exit})) {
        guards.push_back({guard->expression, guard->value});
    }
    return {std::move(facts), std::move(guards)};
}

void FlowTypes::ApplySuspension(Checker *checker, ir::AwaitExpression const *source)
{
    auto &state = checker->Analyzer().State();
    if (!state.HasNormalContinuation() || checker->Analyzer().IsCheckingUnreachable()) {
        return;
    }
    auto facts = state.SaveFlowFacts();
    auto *function = util::Helpers::GetContainingFunction(source);
    for (auto fact = facts.types.begin(); fact != facts.types.end();) {
        if (!HasLocalStorage(fact->first) || fact->first->TsType() == nullptr) {
            fact = facts.types.erase(fact);
            continue;
        }
        auto *replacement = CheckedOperations::ExternalReplacementType(checker, fact->first, function);
        if (checker->Relation()->IsSubtypeOf(replacement, checker->GlobalNeverType())) {
            ++fact;
            continue;
        }
        auto *cover = CreateUnionType(checker, {fact->second, replacement});
        auto *type = TransferredFact(checker, fact->first, fact->second, cover);
        if (type == nullptr) {
            fact = facts.types.erase(fact);
        } else {
            fact->second = type;
            ++fact;
        }
    }
    // Initialization equations and Boolean observations describe immutable,
    // unreplaced values. Their stronger identity invariant survives suspension.
    state.RestoreFlowFacts(facts);
}

}  // namespace ark::es2panda::checker
