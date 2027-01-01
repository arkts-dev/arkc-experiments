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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/typeNarrowing.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/expressions/assignmentExpression.h"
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
        if (auto *binding = ReadBinding(node); HasLocalStorage(binding)) {
            result.insert(binding);
        }
        node->Iterate([&](auto *child) { work.push_back(child); });
    }
    return result;
}

static bool WritesInput(ControlFlowGraph::Node const &node, AssignedVariables const &inputs)
{
    return std::any_of(inputs.begin(), inputs.end(), [&](auto *input) { return node.MayWrite(input); });
}

static AssignedVariables InitializerInputs(Checker *checker, AssignedVariables const &inputs)
{
    AssignedVariables dependencies;
    std::vector<varbinder::Variable const *> work(inputs.begin(), inputs.end());
    for (size_t i = 0; i < work.size(); ++i) {
        auto *initializer = StableInitializer(checker, work[i]);
        if (initializer == nullptr) {
            continue;
        }
        for (auto *variable : ReadBindings(initializer)) {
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
                               std::vector<FlowPoint> const *points)
{
    auto const *region = values != nullptr ? &values->points_ : points;
    ES2PANDA_ASSERT(region == nullptr || !region->empty());
    first_ = region != nullptr ? region->front() : 0;
    auto const &nodes = graph.Nodes();
    std::map<std::pair<ir::AstNode const *, bool>, size_t> ids;
    auto const last = region != nullptr ? region->back() : nodes.size() - 1U;
    std::vector<std::optional<size_t>> generated(last - first_ + 1U);
    auto addObservation = [&](FlowPoint point) {
        auto kind = nodes[point].operation;
        if (kind != FlowOperation::CONDITION_TRUE && kind != FlowOperation::CONDITION_FALSE) {
            return;
        }
        auto *expression = nodes[point].source->AsExpression();
        bool value = kind == FlowOperation::CONDITION_TRUE;
        auto [found, inserted] = ids.emplace(std::make_pair(expression, value), observations_.size());
        if (inserted) {
            auto inputs = ReadBindings(expression);
            auto dependencies = values != nullptr && values->stores_ != nullptr
                                    ? InitializerInputs(checker, inputs) : AssignedVariables {};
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
        auto const &node = nodes[point];
        if (node.WrittenVariable() != nullptr || node.operation == FlowOperation::UNKNOWN_WRITE) {
            output.erase(std::remove_if(output.begin(), output.end(),
                                        [&](auto observation) {
                                            return WritesInput(node, observations_[observation].inputs);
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
    if (CheckedOperations::MayBeReplaced(checker, binding, util::Helpers::GetContainingFunction(expression)) ||
        binding->TsType() == nullptr || !checker->MaybeUnboxType(binding->TsType())->IsBooleanType()) {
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
    if (declaration == nullptr || !declaration->IsValueBinding() || variable->IsGlobalVariable() ||
        variable->HasFlag(varbinder::VariableFlags::PROPERTY)) {
        return false;
    }
    // Test the binding's storage, not an arbitrary number of parent scopes.
    // Nested namespace fields remain shared at any depth. Conversely, lexical
    // block locals in field initializers belong to the current evaluation even
    // when no function encloses their scope (optional chaining uses such locals).
    auto *scope = variable->GetScope();
    return scope != nullptr && !scope->IsClassScope() && !scope->IsGlobalScope();
}

bool CanRefineVariable(varbinder::Variable const *variable)
{
    // A closure or class initializer can replace a shared slot. A local
    // copy has its own slot and can be narrowed independently.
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
    return CanRefineVariable(target) &&
                   !CheckedOperations::MayBeReplaced(checker, source,
                                                     util::Helpers::GetContainingFunction(assignment)) &&
                   target->TsType() != nullptr && source->TsType() != nullptr &&
                   checker->Relation()->IsIdenticalTo(target->TsType(), source->TsType())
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
    if (kind != FlowOperation::NON_NULLISH && kind != FlowOperation::NULLISH && kind != FlowOperation::TYPE_CAST) {
        return {};
    }
    auto *cast = kind == FlowOperation::TYPE_CAST ? node.source->AsTSAsExpression() : nullptr;
    auto *operand = cast == nullptr ? node.source->AsExpression() : cast->Expr();
    if (operand->TsType() == nullptr || ContainsTypeError(operand->TsType())) {
        return {};
    }
    auto *variable = ReadBinding(operand);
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
    if (target != nullptr && !ContainsTypeError(target)) {
        if (auto *refined = NarrowByCast(checker, source, target); refined != nullptr) {
            return {{variable, refined}};
        }
    }
    return {};
}

FlowTypes::FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                     StoreTypes *stores, ir::AstNode const &scope, std::vector<FlowPoint> const &exits,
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

void FlowTypes::KeepPathsTo(std::vector<FlowPoint> const &exits, std::vector<FlowPoint> *candidates)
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
    if (candidates == nullptr) {
        return;
    }
    // Every common guard occurs on this path. Use the first reachable
    // instance of each guard so copies of a finalizer have the same identity
    // and refinement order as in the forward analysis.
    auto const &nodes = graph_.Nodes();
    ES2PANDA_ASSERT(next[entry_ - first] != noPoint);
    for (auto point = entry_; next[point - first] != point; point = next[point - first]) {
        auto kind = nodes[point].operation;
        if (kind == FlowOperation::CONDITION_TRUE || kind == FlowOperation::CONDITION_FALSE) {
            for (auto instance : graph_.PointsFor(nodes[point].source)) {
                if (nodes[instance].operation == kind && reachable_[instance]) {
                    candidates->push_back(instance);
                    break;
                }
            }
        }
    }
    std::sort(candidates->begin(), candidates->end());
    candidates->erase(std::unique(candidates->begin(), candidates->end()), candidates->end());
}

void FlowTypes::RefineCommonGuards(FlowFacts &facts, std::vector<FlowPoint> const &exits,
                                   std::vector<FlowPoint> const &candidates) const
{
    auto allowed = [this](FlowPoint from, FlowPoint to) {
        return IsReachable(from) && (!allowed_ || allowed_(from, to));
    };
    std::vector<ConditionObservation> guards;
    for (auto point : candidates) {
        auto const &test = graph_.Nodes()[point];
        auto inputs = ReadBindings(test.source);
        // The last relevant event on each path must be the test itself.
        auto visit = [&](FlowPoint, ControlFlowGraph::Node const &node) -> std::optional<bool> {
            if (node.source == test.source && node.operation == test.operation) {
                return true;
            }
            if ((node.WrittenVariable() != nullptr || node.operation == FlowOperation::UNKNOWN_WRITE) &&
                WritesInput(node, inputs)) {
                return false;
            }
            return std::nullopt;
        };
        if (AllPathsTo(graph_, entry_, exits, allowed, visit)) {
            guards.push_back({test.source->AsExpression(), test.operation == FlowOperation::CONDITION_TRUE});
        }
    }
    RefineConditions(checker_, graph_.Function(), facts, Span<ConditionObservation const>(guards));
}

static std::unordered_map<ir::SwitchCaseStatement const *, AssignedVariables> CollectCaseWrites(
    ControlFlowGraph const &graph, std::vector<FlowPoint> const &points)
{
    std::unordered_map<ir::SwitchCaseStatement const *, AssignedVariables> cases;
    for (auto point : points) {
        auto const &node = graph.Nodes()[point];
        auto *binding = node.WrittenVariable();
        if (binding == nullptr && node.operation != FlowOperation::UNKNOWN_WRITE) {
            continue;
        }
        for (auto *child = node.source; child->Parent() != nullptr; child = child->Parent()) {
            auto *parent = child->Parent();
            if (parent->IsSwitchCaseStatement() && parent->AsSwitchCaseStatement()->Test() == child) {
                cases[parent->AsSwitchCaseStatement()].insert(binding);
            }
        }
    }
    return cases;
}

void FlowTypes::RecordBound(FlowPoint point, varbinder::Variable const *variable, Type *type)
{
    if (type == nullptr) {
        return;
    }
    variable = GetRefinementOrigin(checker_, variable);
    if (CheckedOperations::MayBeReplaced(checker_, variable, graph_.Function())) {
        return;
    }
    typeBounds_[point].emplace_back(variable, type);
    needsQuery_.insert(variable);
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

void FlowTypes::RecordStore(FlowPoint point)
{
    auto *stored = graph_.StoredTypeAt(checker_, point);
    if (stored == nullptr) {
        return;
    }
    if (stores_ != nullptr) {
        // Loop preparation publishes checked stores incrementally.
        (*stores_)[point] = stored;
    }
    auto *written = graph_.Nodes()[point].WrittenVariable();
    if (stored != written->TsType()) {
        needsQuery_.insert(written);
    }
}

void FlowTypes::CollectOperations(FlowFacts const &facts)
{
    entryTypes_.insert(facts.types.begin(), facts.types.end());
    auto const &nodes = graph_.Nodes();
    std::unordered_set<ir::AstNode const *> switches;
    std::optional<std::unordered_map<ir::SwitchCaseStatement const *, AssignedVariables>> caseWrites;
    for (auto point : points_) {
        auto *input = StoreTypeInput(checker_, nodes[point]);
        if (input != nullptr) {
            typeInputs_.emplace(point, GetRefinementOrigin(checker_, input));
        }
        // Preparation supplies a store table for a bound graph. Only checked
        // operations supply type bounds on their normal edges.
        if (stores_ == nullptr) {
            auto kind = nodes[point].operation;
            if (kind == FlowOperation::CASE_MATCH || kind == FlowOperation::CASE_MISS) {
                auto *clause = nodes[point].source->AsSwitchCaseStatement();
                auto *statement = clause->Parent()->AsSwitchStatement();
                auto *value = statement->Discriminant();
                auto *binding = GetRefinableVariable(checker_, value);
                if (CanRefineVariable(binding)) {
                    auto const &prior = graph_.Predecessors()[point];
                    bool const literal = prior.size() == 1 &&
                                         nodes[prior.front()].operation == FlowOperation::SWITCH_DISPATCH;
                    if (literal) {
                        auto *label = clause->Test();
                        RecordBound(point, binding, kind == FlowOperation::CASE_MATCH
                                                        ? GetCaseTypeBound(checker_, value, label, true)
                                                        : GetLiteralSwitchMissBound(checker_, statement));
                    } else if (switches.insert(statement).second) {
                        if (!caseWrites.has_value()) {
                            caseWrites = CollectCaseWrites(graph_, points_);
                        }
                        for (auto *test : statement->Cases()) {
                            auto found = caseWrites->find(test);
                            if (found != caseWrites->end() &&
                                (found->second.count(binding) != 0 || found->second.count(nullptr) != 0)) {
                                // The dispatch still tests the saved value after a
                                // replacement. Its outcomes no longer refine this local.
                                break;
                            }
                            for (auto edge : graph_.PointsFor(test)) {
                                auto edgeKind = nodes[edge].operation;
                                if (IsReachable(edge) &&
                                    (edgeKind == FlowOperation::CASE_MATCH || edgeKind == FlowOperation::CASE_MISS)) {
                                    auto *label = test->Test();
                                    RecordBound(edge, binding, GetCaseTypeBound(checker_, value, label,
                                                                               edgeKind == FlowOperation::CASE_MATCH));
                                }
                            }
                        }
                    }
                }
            } else {
                RecordOperationBounds(point);
            }
        }
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr && input != written) {
            // With the declared type on entry, plain stores of that same type cannot change
            // the cover. Copies, narrower stores and predicate bounds still require a query.
            if (input != nullptr || written->TsType() == nullptr || EntryType(written) != written->TsType()) {
                needsQuery_.insert(written);
            } else if (stores_ == nullptr) {
                RecordStore(point);
            }
        }
        bool const unknownWrite =
            nodes[point].operation == FlowOperation::UNKNOWN_WRITE && nodes[point].WrittenVariable() == nullptr;
        if (unknownWrite) {
            for (auto const &[variable, type] : entryTypes_) {
                (void)type;
                if (HasLocalStorage(variable) && variable->TsType() != nullptr) {
                    needsQuery_.insert(variable);
                }
            }
        }
    }
}

Type *FlowTypes::EntryType(varbinder::Variable const *variable) const
{
    auto *origin = GetRefinementOrigin(checker_, variable);
    auto found = entryTypes_.find(origin);
    if (found == entryTypes_.end() && origin != variable) {
        found = entryTypes_.find(variable);
    }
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
    auto const &nodes = graph_.Nodes();
    auto const &predecessors = graph_.Predecessors();
    auto splits = [&](FlowPoint point) {
        auto const &successors = nodes[point].successors;
        auto live = [&](FlowPoint next) {
            return IsReachable(next) && (!allowed_ || allowed_(point, next));
        };
        return successors.size() > 1 && std::count_if(successors.begin(), successors.end(), live) > 1;
    };
    auto demand = [&](FlowPoint at, varbinder::Variable const *binding) {
        // A reachable point with one predecessor must have arrived through
        // that edge. Share the demand only where paths split in this region.
        // An impossible exception edge need not break a straight line.
        while (at != entry_ && predecessors[at].size() == 1 && !splits(at)) {
            auto prior = predecessors[at].front();
            if (nodes[prior].MayWrite(binding) || TypeBoundAt(prior, binding) != nullptr) {
                break;
            }
            at = prior;
        }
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
    std::vector<size_t> outputs;
    outputs.reserve(points.Size());
    for (auto point : points) {
        ES2PANDA_ASSERT(IsReachable(point));
        outputs.push_back(demand(point, variable));
    }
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
            if (!node.MayWrite(binding)) {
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
        types[i] = demands[outputs[i]].type;
    }
}

FlowTypes FlowTypes::CheckedRegion(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                    ir::AstNode const &scope, std::vector<FlowPoint> const &exits)
{
    std::vector<FlowPoint> points;
    auto edges = graph.CheckedEdges(checker, &scope, entry, exits, points);
    return FlowTypes(checker, graph, entry, nullptr, scope, exits, std::move(edges), std::move(points));
}

FlowFacts FlowTypes::Transfer(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                              ir::AstNode const &scope, std::vector<FlowPoint> exits, FlowFacts facts)
{
    auto result = FlowFacts::Unreachable();
    Project(checker, graph, entry, scope, exits, std::move(facts), Span<FlowFacts>(&result, 1));
    return result;
}

std::vector<FlowFacts> FlowTypes::TransferEach(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry,
                                               ir::AstNode const &scope, std::vector<FlowPoint> const &exits,
                                               FlowFacts const &facts)
{
    std::vector<FlowFacts> results(exits.size(), FlowFacts::Unreachable());
    Project(checker, graph, entry, scope, exits, facts, Span<FlowFacts>(results));
    return results;
}

void FlowTypes::Project(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, ir::AstNode const &scope,
                        std::vector<FlowPoint> const &exits, FlowFacts facts, Span<FlowFacts> results)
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
                results[i] = facts;
            }
        }
    }
    if (reached.empty()) {
        return;
    }
    std::vector<FlowPoint> candidates;
    values.KeepPathsTo(reached, separate ? nullptr : &candidates);
    values.CollectOperations(facts);
    if (!separate) {
        results[0] = std::move(facts);
    }
    std::vector<Type *> covers(reached.size());
    for (auto *variable : values.needsQuery_) {
        if (!HasLocalStorage(variable) || variable->TsType() == nullptr) {
            continue;
        }
        values.ReachingTypes(Span<FlowPoint const>(reached), variable, Span<Type *>(covers));
        if (separate) {
            for (size_t i = 0; i < indices.size(); ++i) {
                values.PublishCover(results[indices[i]], variable, covers[i]);
            }
        } else {
            values.PublishCover(results[0], variable, CreateUnionType(checker, Span<Type *const>(covers)));
        }
    }
    if (!separate) {
        values.RefineCommonGuards(results[0], reached, candidates);
        return;
    }
    FlowConditions conditions(checker, graph, entry, &values);
    for (size_t i = 0; i < indices.size(); ++i) {
        std::vector<ConditionObservation> guards;
        for (auto *guard : conditions.CommonAt({reached[i]})) {
            guards.push_back({guard->expression, guard->value});
        }
        RefineConditions(checker, graph.Function(), results[indices[i]], Span<ConditionObservation const>(guards));
    }
}

void FlowTypes::PublishCover(FlowFacts &facts, varbinder::Variable const *variable, Type *cover) const
{
    // A reachable edge with an empty source cover uses the declared type.
    // An unchecked cast can still reach an explicit switch default after
    // all literals of the declared union have been excluded.
    if (CheckedOperations::MayBeReplaced(checker_, variable, graph_.Function()) || cover->IsNeverType() ||
        ContainsTypeError(cover) || cover == variable->TsType()) {
        facts.types.erase(variable);
    } else {
        facts.types.insert_or_assign(variable, cover);
    }
}

bool FlowTypes::MayReplaceLocal(Checker *checker, ir::Expression const *expression,
                                varbinder::Variable const *binding, ControlFlowGraph const *graph)
{
    auto *function = util::Helpers::GetContainingFunction(expression);
    if (graph == nullptr) {
        graph = CheckedOperations::BoundBody(checker, function);
    }
    if (CheckedOperations::MayBeReplaced(checker, binding, function)) {
        return true;
    }
    if (graph != nullptr && !graph->Assigns(binding)) {
        return false;
    }
    auto evaluation = graph != nullptr ? graph->EvaluationOf(expression) : std::nullopt;
    std::optional<ControlFlowGraph> detached;
    if (!evaluation.has_value()) {
        // A generated expression can be checked before its placement in a body.
        // Its own evaluation supplies the paths to normal completion.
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
    values.KeepPathsTo(exits);
    auto const &nodes = graph->Nodes();
    return std::any_of(values.points_.begin(), values.points_.end(),
                       [&](auto point) { return nodes[point].MayWrite(binding); });
}

}  // namespace ark::es2panda::checker
