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
#include "checker/types/ets/unionType.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/awaitExpression.h"
#include "ir/expressions/binaryExpression.h"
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

static AssignedVariables ReadBindings(ir::AstNode const *root)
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
            result.insert(node->AsIdentifier()->Variable());
        }
        node->Iterate([&](auto *child) { work.push_back(child); });
    }
    return result;
}

static AssignedVariables InitializerInputs(AliasInitializers const &initializers, AssignedVariables const &inputs)
{
    if (initializers.empty()) {
        return {};
    }
    AssignedVariables dependencies;
    std::vector<varbinder::Variable const *> work(inputs.begin(), inputs.end());
    for (size_t i = 0; i < work.size(); ++i) {
        auto found = initializers.find(work[i]);
        if (found == initializers.end()) {
            continue;
        }
        for (auto *variable : ReadBindings(found->second)) {
            if (inputs.count(variable) == 0 && dependencies.insert(variable).second) {
                work.push_back(variable);
            }
        }
    }
    return dependencies;
}

bool FlowConditions::Guard::DependsOn(AssignedVariables const &variables) const
{
    auto used = [&](auto *variable) { return variables.count(variable) != 0; };
    return std::any_of(inputs.begin(), inputs.end(), used) || std::any_of(dependencies.begin(), dependencies.end(), used);
}

FlowConditions::FlowConditions(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                               FlowTypes const *values, ControlFlowGraph::EdgeFilter const &allowed,
                               std::vector<FlowPoint> const *points, ConditionAlias const *initializers)
{
    auto const *region = values != nullptr ? &values->points_ : points;
    ES2PANDA_ASSERT(region == nullptr || !region->empty());
    first_ = region != nullptr ? region->front() : 0;
    // Preparation needs to schedule the operations that produced a saved
    // predicate. Replacing an initializer input later changes neither the
    // saved value nor a copy that still holds the value it tested.
    AliasInitializers aliases;
    for (auto *alias = initializers; alias != nullptr; alias = alias->previous) {
        aliases.emplace(alias->variable, alias->initializer);
    }
    auto const &nodes = graph.Nodes();
    std::map<std::pair<ir::AstNode const *, bool>, size_t> ids;
    auto const last = region != nullptr ? region->back() : nodes.size() - 1U;
    std::vector<std::optional<size_t>> generated(last - first_ + 1U);
    auto addObservation = [&](FlowPoint point) {
        if (values != nullptr && !values->candidateObservations_.empty() && !values->candidateObservations_[point]) {
            return;
        }
        auto kind = nodes[point].operation;
        if (kind != FlowOperation::CONDITION_TRUE && kind != FlowOperation::CONDITION_FALSE) {
            return;
        }
        auto *expression = nodes[point].source->AsExpression();
        bool value = kind == FlowOperation::CONDITION_TRUE;
        auto [found, inserted] = ids.emplace(std::make_pair(expression, value), observations_.size());
        if (inserted) {
            auto inputs = ReadBindings(expression);
            auto dependencies = InitializerInputs(aliases, inputs);
            observations_.push_back({expression, value, std::move(inputs), std::move(dependencies)});
        }
        generated[point - first_] = found->second;
    };
    if (region != nullptr) {
        for (auto point : *region) {
            addObservation(point);
        }
    } else {
        for (FlowPoint point = 0; point <= last; ++point) {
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
        auto index = point - first_;
        if (generated[index].has_value()) {
            auto value = *generated[index];
            auto position = std::lower_bound(output.begin(), output.end(), value);
            if (position == output.end() || *position != value) {
                output.insert(position, value);
            }
        }
    };
    auto const &edges = values != nullptr && values->allowed_ ? values->allowed_ : allowed;
    auto traversed = [&](FlowPoint from, FlowPoint to) {
        return (values == nullptr || values->IsReachable(to)) && (!edges || edges(from, to));
    };
    conditions_ = SolveForward(graph, entry, std::vector<size_t> {}, transfer, CommonObservations, traversed,
                               first_, last);
}

std::vector<size_t> const *FlowConditions::InputAt(FlowPoint point) const
{
    if (point < first_) {
        return nullptr;
    }
    auto index = point - first_;
    return index < conditions_.size() && conditions_[index].has_value() ? &*conditions_[index] : nullptr;
}

std::vector<FlowConditions::Guard const *> FlowConditions::CommonAt(std::vector<FlowPoint> const &points) const
{
    auto const *first = points.empty() ? nullptr : InputAt(points.front());
    if (first == nullptr) {
        return {};
    }
    auto common = *first;
    for (size_t i = 1; i < points.size() && !common.empty(); ++i) {
        auto const *other = InputAt(points[i]);
        if (other == nullptr) {
            return {};
        }
        common = CommonObservations(common, *other);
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
    auto const *input = expression->IsIdentifier() ? InputAt(point) : nullptr;
    if (input == nullptr) {
        return false;
    }
    auto *binding = expression->AsIdentifier()->Variable();
    if (!CanRefineVariable(binding) || binding->TsType() == nullptr ||
        !checker->MaybeUnboxType(binding->TsType())->IsBooleanType()) {
        return false;
    }
    return std::any_of(input->begin(), input->end(), [&](size_t observation) {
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
        auto *expression = node.source->AsExpression();
        // A combined Boolean outcome records an observation. Its constituent
        // tests already contribute their type effects on the evaluated paths.
        if (expression->IsIdentifier() ||
            (expression->IsBinaryExpression() &&
             (expression->AsBinaryExpression()->IsEquality() ||
              expression->AsBinaryExpression()->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF))) {
            return GetConditionTypeBounds(checker, expression, kind == FlowOperation::CONDITION_TRUE);
        }
        return {};
    }
    if (kind != FlowOperation::NON_NULLISH && kind != FlowOperation::NULLISH && kind != FlowOperation::TYPE_CAST) {
        return {};
    }
    auto *cast = kind == FlowOperation::TYPE_CAST ? node.source->AsTSAsExpression() : nullptr;
    auto *operand = cast == nullptr ? node.source->AsExpression() : cast->Expr();
    if (!operand->IsIdentifier() || operand->TsType() == nullptr || ContainsTypeError(operand->TsType())) {
        return {};
    }
    auto *variable = operand->AsIdentifier()->Variable();
    if (!HasLocalStorage(variable) || variable->TsType() == nullptr || variable->TsType()->IsMethodType() ||
        variable->TsType()->IsExtensionFuncHelperType()) {
        return {};
    }
    auto *source = const_cast<Type *>(operand->TsType());
    if (cast == nullptr) {
        auto *type = kind == FlowOperation::NULLISH
                         ? CreateIntersectionType(checker, {source, checker->GlobalUnionUndefinedNull()})
                         : checker->GetNonNullishType(source);
        return {{variable, type}};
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

FlowTypes::FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                     StoreTypes const *stores, ir::AstNode const &scope, std::vector<FlowPoint> const &exits,
                     ControlFlowGraph::EdgeFilter allowed, std::vector<FlowPoint> points)
    : checker_(checker),
      graph_(graph),
      entry_(entry),
      stores_(stores),
      allowed_(std::move(allowed)),
      points_(std::move(points)),
      reachable_(graph.Nodes().size())
{
    if (!points_.empty()) {
        for (auto point : points_) {
            reachable_[point] = true;
        }
        std::sort(points_.begin(), points_.end());
        return;
    }
    auto const &nodes = graph_.Nodes();
    points_.push_back(entry_);
    reachable_[entry_] = true;
    for (size_t i = 0; i < points_.size(); ++i) {
        auto point = points_[i];
        for (auto next : nodes[point].successors) {
            if (reachable_[next] || (allowed_ && !allowed_(point, next))) {
                continue;
            }
            if (!ir::IsInSubtree(nodes[next].source, &scope) &&
                std::find(exits.begin(), exits.end(), next) == exits.end()) {
                continue;
            }
            reachable_[next] = true;
            points_.push_back(next);
        }
    }
    std::sort(points_.begin(), points_.end());
}

void FlowTypes::KeepPathsTo(std::vector<FlowPoint> const &exits, bool commonGuards)
{
    // A type can reach an exit only through a point on one of its incoming
    // paths. In particular a terminal case body contributes nothing to a
    // switch's normal continuation.
    auto const first = points_.front();
    auto const noPoint = graph_.Nodes().size();
    std::vector<FlowPoint> next(points_.back() - first + 1U, noPoint);
    auto pending = exits;
    for (auto exit : exits) {
        next[exit - first] = exit;
    }
    auto const &predecessors = graph_.Predecessors();
    for (size_t i = 0; i < pending.size(); ++i) {
        auto point = pending[i];
        for (auto prior : predecessors[point]) {
            if (reachable_[prior] && next[prior - first] == noPoint &&
                (!allowed_ || allowed_(prior, point))) {
                next[prior - first] = point;
                pending.push_back(prior);
            }
        }
    }
    points_.erase(std::remove_if(points_.begin(), points_.end(), [&](FlowPoint point) {
                      reachable_[point] = next[point - first] != noPoint;
                      return !reachable_[point];
                  }), points_.end());
    if (!commonGuards) {
        return;
    }
    // Every observation common to the exits occurs on this path. Include
    // the same observation on other graph instances of a finalizer.
    candidateObservations_.resize(reachable_.size());
    auto const &nodes = graph_.Nodes();
    ES2PANDA_ASSERT(next[entry_ - first] != noPoint);
    for (auto point = entry_; next[point - first] != point; point = next[point - first]) {
        auto kind = nodes[point].operation;
        if (kind == FlowOperation::CONDITION_TRUE || kind == FlowOperation::CONDITION_FALSE) {
            for (auto instance : graph_.PointsFor(nodes[point].source)) {
                if (nodes[instance].operation == kind && reachable_[instance]) {
                    candidateObservations_[instance] = true;
                }
            }
        }
    }
}

struct CaseEffects {
    AssignedVariables writes;
    bool suspends {false};
};

static std::unordered_map<ir::SwitchCaseStatement const *, CaseEffects> CollectCaseEffects(
    ControlFlowGraph const &graph, std::vector<FlowPoint> const &points)
{
    std::unordered_map<ir::SwitchCaseStatement const *, CaseEffects> cases;
    for (auto point : points) {
        auto const &node = graph.Nodes()[point];
        auto *binding = node.WrittenVariable();
        bool const suspends = node.operation == FlowOperation::SUSPEND;
        if (binding == nullptr && !suspends) {
            continue;
        }
        for (auto *child = node.source; child->Parent() != nullptr; child = child->Parent()) {
            auto *parent = child->Parent();
            if (!parent->IsSwitchCaseStatement() || parent->AsSwitchCaseStatement()->Test() != child) {
                continue;
            }
            auto &effects = cases[parent->AsSwitchCaseStatement()];
            if (binding != nullptr) {
                effects.writes.insert(binding);
            }
            effects.suspends |= suspends;
        }
    }
    return cases;
}

void FlowTypes::RecordBound(FlowPoint point, varbinder::Variable const *variable, Type *type)
{
    if (type == nullptr) {
        return;
    }
    if (auto alias = aliases_.find(variable); alias != aliases_.end()) {
        variable = alias->second;
    }
    typeBounds_[point].emplace_back(variable, type);
    needsQuery_.insert(variable);
    if (variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        testedCaptures_.insert(variable);
    }
}

void FlowTypes::RecordOperationBounds(FlowPoint point)
{
    auto const &node = graph_.Nodes()[point];
    bool const predicate = node.operation == FlowOperation::CONDITION_TRUE ||
                           node.operation == FlowOperation::CONDITION_FALSE;
    for (auto const &[variable, type] : OperationTypeBounds(checker_, node)) {
        // A comparison can test a value that the other operand replaces.
        // Keep the bound only when the local still holds the tested value.
        if (!predicate || node.source->IsIdentifier() ||
            !MayReplaceLocal(checker_, node.source->AsExpression(), variable, &graph_)) {
            RecordBound(point, variable, type);
        }
    }
}

void FlowTypes::CollectOperations(FlowFacts const &facts)
{
    entryTypes_.insert(facts.types.begin(), facts.types.end());
    // Preserve the existing stable initialization aliases at this entry. These
    // origins were established by ordinary initialization checking, not by
    // equal reaching-definition sets or by a repeated loop definition site.
    for (auto *alias = facts.aliases; alias != nullptr; alias = alias->previous) {
        if (aliases_.emplace(alias->variable, alias->origin).second) {
            if (auto found = entryTypes_.find(alias->origin); found != entryTypes_.end()) {
                entryTypes_.emplace(alias->variable, found->second);
            }
        }
    }
    auto const &nodes = graph_.Nodes();
    std::unordered_set<ir::AstNode const *> switches;
    std::optional<std::unordered_map<ir::SwitchCaseStatement const *, CaseEffects>> caseEffects;
    for (auto point : points_) {
        auto *input = StoreTypeInput(checker_, nodes[point]);
        if (input != nullptr) {
            typeInputs_.emplace(point, input);
        }
        // Preparation supplies a store table for a bound graph. Only checked
        // operations supply type bounds on their normal edges.
        if (stores_ == nullptr) {
            auto kind = nodes[point].operation;
            if (kind == FlowOperation::CASE_MATCH || kind == FlowOperation::CASE_MISS) {
                auto *owner = nodes[point].source->Parent();
                auto const &prior = graph_.Predecessors()[point];
                bool const literal = prior.size() == 1 &&
                                     nodes[prior.front()].operation == FlowOperation::SWITCH_DISPATCH;
                ES2PANDA_ASSERT(owner != nullptr && owner->IsSwitchStatement());
                if (literal && kind == FlowOperation::CASE_MATCH) {
                    auto *label = nodes[point].source->AsSwitchCaseStatement()->Test()->TsType();
                    auto [binding, bound] = GetLiteralCaseMatch(checker_, owner->AsSwitchStatement()->Discriminant(),
                                                                const_cast<Type *>(label));
                    RecordBound(point, binding, bound);
                } else if (switches.insert(owner).second) {
                    auto *statement = owner->AsSwitchStatement();
                    auto const &clauses = statement->Cases();
                    auto last = std::find_if(clauses.rbegin(), clauses.rend(),
                                             [](auto *clause) { return clause->Test() != nullptr; });
                    ES2PANDA_ASSERT(last != clauses.rend());
                    auto const &edges = graph_.PointsFor(*last);
                    bool const includesUnmatched = std::any_of(edges.begin(), edges.end(), [&](FlowPoint edge) {
                        return IsReachable(edge) && nodes[edge].operation == FlowOperation::CASE_MISS;
                    });
                    auto bounds = GetSwitchTypeBounds(checker_, statement, includesUnmatched);
                    if (!bounds.cases.empty() && !bounds.distinctStrings && !caseEffects.has_value()) {
                        caseEffects = CollectCaseEffects(graph_, points_);
                    }
                    size_t i = 0;
                    for (auto *clause : statement->Cases()) {
                        if (i == bounds.cases.size()) {
                            break;
                        }
                        if (!bounds.distinctStrings) {
                            auto found = caseEffects->find(clause);
                            if (found != caseEffects->end()) {
                                auto const &effects = found->second;
                                auto *never = checker_->GlobalNeverType();
                                auto *replacement = effects.suspends
                                                        ? CheckedOperations::ExternalReplacementType(
                                                              checker_, bounds.binding, graph_.Function())
                                                        : never;
                                if (effects.writes.count(bounds.binding) != 0 ||
                                    !checker_->Relation()->IsSubtypeOf(replacement, never)) {
                                    // The case still compares the old discriminant.
                                    // Its result can no longer refine this local.
                                    break;
                                }
                            }
                        }
                        auto const &test = bounds.cases[i];
                        if (test.clause != clause) {
                            continue;
                        }
                        for (auto edge : graph_.PointsFor(test.clause)) {
                            if (!IsReachable(edge)) {
                                continue;
                            }
                            if (!literal && nodes[edge].operation == FlowOperation::CASE_MATCH) {
                                RecordBound(edge, bounds.binding, test.matched);
                            } else if (nodes[edge].operation == FlowOperation::CASE_MISS) {
                                RecordBound(edge, bounds.binding, test.missed);
                            }
                        }
                        ++i;
                    }
                }
            } else {
                RecordOperationBounds(point);
            }
        }
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr && input != written) {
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
    }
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
    Type *type = nullptr;
    ReachingTypes(Span<FlowPoint const>(&point, 1), variable, Span<Type *>(&type, 1));
    return type;
}

void FlowTypes::ReachingTypes(Span<FlowPoint const> points, varbinder::Variable const *variable, Span<Type *> types) const
{
    ES2PANDA_ASSERT(points.Size() == types.Size() && variable->TsType() != nullptr);
    // A primitive slot always receives its declared representation. Updates
    // and self-copies of other slots retain the input cover.
    if (variable->TsType()->IsPrimitiveType() || needsQuery_.find(variable) == needsQuery_.end()) {
        std::fill(types.begin(), types.end(), EntryType(variable));
        return;
    }
    struct Demand {
        FlowPoint point;
        varbinder::Variable const *binding;
        Type *type;
        std::vector<std::pair<size_t, Type *>> uses;
    };
    auto *never = checker_->GlobalNeverType();
    auto *relation = checker_->Relation();
    std::vector<Demand> demands;
    std::map<std::pair<FlowPoint, varbinder::Variable const *>, size_t> indices;
    auto demand = [&](FlowPoint at, varbinder::Variable const *binding) {
        auto [found, inserted] = indices.try_emplace({at, binding}, demands.size());
        if (inserted) {
            demands.push_back({at, binding, never, {}});
        }
        return found->second;
    };
    auto join = [&](Demand &dest, Type *source, Type *bound) {
        source = bound != nullptr ? NarrowToTypeBound(checker_, source, bound) : source;
        if (source == dest.type || (dest.type != never && relation->IsSubtypeOf(source, dest.type))) {
            return false;
        }
        auto *merged = dest.type == never || relation->IsSubtypeOf(dest.type, source)
                           ? source
                           : checker_->GetNormalizedType(CreateUnionType(checker_, {dest.type, source}));
        return std::exchange(dest.type, merged) != merged;
    };

    // Trace dependencies for all outputs together. Two outputs that depend
    // on the same input at a graph point share its converged type.
    for (auto point : points) {
        ES2PANDA_ASSERT(IsReachable(point));
        demand(point, variable);
    }
    auto const &nodes = graph_.Nodes();
    auto const &predecessors = graph_.Predecessors();
    for (size_t i = 0; i < demands.size(); ++i) {
        auto const current = demands[i].point;
        auto const *binding = demands[i].binding;
        if (current == entry_) {
            join(demands[i], EntryType(binding), nullptr);
        }
        for (auto predecessor : predecessors[current]) {
            if (!reachable_[predecessor] || (allowed_ && !allowed_(predecessor, current))) {
                continue;
            }
            auto *bound = TypeBoundAt(predecessor, binding);
            auto const &node = nodes[predecessor];
            if (node.operation == FlowOperation::SUSPEND) {
                join(demands[i], CheckedOperations::ExternalReplacementType(checker_, binding, graph_.Function()),
                     bound);
            }
            if (node.WrittenVariable() != binding) {
                demands[demand(predecessor, binding)].uses.emplace_back(i, bound);
                continue;
            }
            Type const *stored = nullptr;
            if (stores_ != nullptr) {
                auto found = stores_->find(predecessor);
                stored = found != stores_->end() ? found->second : nullptr;
            } else {
                stored = graph_.StoredTypeAt(checker_, predecessor);
            }
            auto *source = TypeInputAt(predecessor);
            if (source != nullptr &&
                (stored == nullptr || checker_->Relation()->IsIdenticalTo(stored, binding->TsType()))) {
                demands[demand(predecessor, source)].uses.emplace_back(i, bound);
            } else {
                join(demands[i], stored != nullptr ? const_cast<Type *>(stored) : binding->TsType(), bound);
            }
        }
    }

    // Propagate completed stores and predicate effects towards the read. A
    // successful test restricts the joined incoming value, so earlier tests
    // survive even when a catch or finalizer had several possible inputs.
    std::vector<size_t> work;
    std::vector<bool> queued(demands.size());
    for (size_t i = 0; i < demands.size(); ++i) {
        if (demands[i].type != never) {
            work.push_back(i);
            queued[i] = true;
        }
    }
    while (!work.empty()) {
        auto i = work.back();
        work.pop_back();
        queued[i] = false;
        for (auto [use, bound] : demands[i].uses) {
            if (join(demands[use], demands[i].type, bound) && !queued[use]) {
                work.push_back(use);
                queued[use] = true;
            }
        }
    }
    for (size_t i = 0; i < points.Size(); ++i) {
        types[i] = demands[indices.at({points[i], variable})].type;
    }
}

// Publish value covers without introducing stored-signature narrowing for a
// captured binding. Its existing fact was established by a predicate with an
// all-writes proof: retain that contract if still valid, otherwise discard it.
static Type *TransferredFact(Checker *checker, varbinder::Variable const *variable, Type *previous, Type *cover)
{
    if (ContainsTypeError(cover) || cover == variable->TsType()) {
        return nullptr;
    }
    if (variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        return previous != nullptr && checker->Relation()->IsSubtypeOf(cover, previous) ? previous : nullptr;
    }
    return cover;
}

FlowTypes FlowTypes::CheckedRegion(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                    ir::AstNode const &scope, std::vector<FlowPoint> const &exits)
{
    std::vector<FlowPoint> points;
    auto edges = graph.CheckedEdges(checker, &scope, entry, exits, points);
    return FlowTypes(checker, graph, entry, nullptr, scope, exits, std::move(edges), std::move(points));
}

FlowTransfer FlowTypes::Transfer(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                 ir::AstNode const &scope, std::vector<FlowPoint> exits, FlowFacts facts)
{
    FlowTransfer result {FlowFacts::Unreachable(), {}};
    Project(checker, graph, entry, scope, exits, std::move(facts), Span<FlowTransfer>(&result, 1));
    return result;
}

std::vector<FlowTransfer> FlowTypes::TransferEach(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                                   ir::AstNode const &scope, std::vector<FlowPoint> const &exits,
                                                   FlowFacts const &facts)
{
    std::vector<FlowTransfer> results(exits.size(), {FlowFacts::Unreachable(), {}});
    Project(checker, graph, entry, scope, exits, facts, Span<FlowTransfer>(results));
    return results;
}

void FlowTypes::Project(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, ir::AstNode const &scope,
                        std::vector<FlowPoint> const &exits, FlowFacts facts, Span<FlowTransfer> results)
{
    if (!facts.reachable || exits.empty()) {
        return;
    }
    auto values = CheckedRegion(checker, graph, entry, scope, exits);
    bool const separate = results.Size() > 1;
    std::vector<FlowPoint> reached;
    std::vector<size_t> indices;
    for (size_t i = 0; i < exits.size(); ++i) {
        if (values.IsReachable(exits[i])) {
            reached.push_back(exits[i]);
            if (separate) {
                indices.push_back(i);
                results[i].facts = facts;
            }
        }
    }
    if (reached.empty()) {
        return;
    }
    values.KeepPathsTo(reached, !separate);
    values.CollectOperations(facts);
    if (!separate) {
        results[0].facts = std::move(facts);
    }
    std::vector<Type *> covers(reached.size());
    for (auto *variable : values.needsQuery_) {
        if (!HasLocalStorage(variable) || variable->TsType() == nullptr) {
            continue;
        }
        values.ReachingTypes(Span<FlowPoint const>(reached), variable, Span<Type *>(covers));
        if (separate) {
            for (size_t i = 0; i < indices.size(); ++i) {
                values.PublishCover(results[indices[i]].facts, variable, covers[i]);
            }
        } else {
            values.PublishCover(results[0].facts, variable, CreateUnionType(checker, Span<Type *const>(covers)));
        }
    }
    FlowConditions conditions(checker, graph, entry, &values);
    auto addGuards = [&](FlowTransfer &result, std::vector<FlowPoint> const &points) {
        for (auto *guard : conditions.CommonAt(points)) {
            result.guards.push_back({guard->expression, guard->value});
        }
    };
    if (separate) {
        for (size_t i = 0; i < indices.size(); ++i) {
            addGuards(results[indices[i]], {reached[i]});
        }
    } else {
        addGuards(results[0], reached);
    }
}

void FlowTypes::PublishCover(FlowFacts &facts, varbinder::Variable const *variable, Type *cover) const
{
    auto found = facts.types.find(variable);
    auto *previous = found != facts.types.end() ? found->second : nullptr;
    auto *type = TransferredFact(checker_, variable, previous, cover);
    // A newly observed cover for a captured slot must hold across every
    // possible replacement. Ordinary writes alone do not refine it.
    if (type != cover && testedCaptures_.count(variable) != 0 && !ContainsTypeError(cover) &&
        !checker_->Relation()->IsIdenticalTo(cover, variable->TsType()) &&
        CheckedOperations::AllWritesPreserveType(checker_, variable, cover)) {
        type = cover;
    }
    if (type == nullptr) {
        if (found != facts.types.end()) {
            facts.types.erase(found);
        }
    } else {
        facts.types.insert_or_assign(variable, type);
    }
}

bool FlowTypes::MayReplaceLocal(Checker *checker, ir::Expression const *expression,
                                varbinder::Variable const *binding, ControlFlowGraph const *graph)
{
    auto *function = util::Helpers::GetContainingFunction(expression);
    if (graph == nullptr) {
        graph = CheckedOperations::CurrentBodyGraph(checker, function);
    }
    auto externallyReplaceable = [&]() {
        return !checker->Relation()->IsSubtypeOf(CheckedOperations::ExternalReplacementType(checker, binding, function),
                                                  checker->GlobalNeverType());
    };
    if (graph != nullptr && !binding->Declaration()->IsVarDecl() && !graph->Assigns(binding) &&
        !externallyReplaceable()) {
        return false;
    }
    auto evaluation = graph != nullptr ? graph->EvaluationOf(expression) : std::nullopt;
    std::optional<ControlFlowGraph> detached;
    if (!evaluation.has_value()) {
        // LEGACY some nested operands have no recorded evaluation range.
        // The expression's own graph covers its normal completion.
        graph = &detached.emplace(expression);
        evaluation = ControlFlowGraph::Evaluation {graph->Entry(), graph->NormalExit(), std::nullopt};
    }
    std::vector<FlowPoint> exits {evaluation->exit};
    if (evaluation->otherExit.has_value()) {
        exits.push_back(*evaluation->otherExit);
    }
    // Replacement matters only along paths that complete the evaluation.
    auto values = CheckedRegion(checker, *graph, evaluation->entry, *expression, exits);
    exits.erase(std::remove_if(exits.begin(), exits.end(), [&](FlowPoint point) { return !values.IsReachable(point); }),
                exits.end());
    if (exits.empty()) {
        return false;
    }
    values.KeepPathsTo(exits, false);
    bool suspends = false;
    auto const &nodes = graph->Nodes();
    for (auto point : values.points_) {
        auto const &node = nodes[point];
        if (node.WrittenVariable() == binding ||
            (node.operation == FlowOperation::UNKNOWN_WRITE && node.WrittenVariable() == nullptr)) {
            return true;
        }
        suspends |= node.operation == FlowOperation::SUSPEND;
    }
    return suspends && externallyReplaceable();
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
    state.RestoreFlowFacts(std::move(facts));
}

}  // namespace ark::es2panda::checker
