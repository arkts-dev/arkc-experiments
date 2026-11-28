/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/controlFlow.h"
#include "checker/flowTypes.h"
#include "checker/loopFlow.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/loopStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <iterator>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static constexpr size_t NO_OPERATION = std::numeric_limits<size_t>::max();

static FlowPoint FindLoopHeader(ControlFlowGraph const &graph, ir::LoopStatement const &loop)
{
    auto const &nodes = graph.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        if (nodes[point].operation == FlowOperation::LOOP_HEADER && nodes[point].source == &loop) {
            return point;
        }
    }
    ES2PANDA_UNREACHABLE();
}

static bool ContainsSource(ir::AstNode const *root, ir::AstNode const *node)
{
    for (; node != nullptr; node = node->Parent()) {
        if (node == root) {
            return true;
        }
    }
    return false;
}

static ir::ScriptFunction const *CurrentFunction(Checker *checker)
{
    auto *signature = checker->Analyzer().State().ContainingSignature();
    return signature != nullptr ? signature->Function() : nullptr;
}

static std::vector<size_t> CommonObservations(std::vector<size_t> const &left, std::vector<size_t> const &right)
{
    std::vector<size_t> result;
    std::set_intersection(left.begin(), left.end(), right.begin(), right.end(), std::back_inserter(result));
    return result;
}

static ir::ForOfStatement const *IterationFor(ir::AstNode const *node)
{
    auto *parent = node->Parent();
    return parent != nullptr && parent->IsForOfStatement() && parent->AsForOfStatement()->Left() == node
               ? parent->AsForOfStatement()
               : nullptr;
}

static bool NeedsStructuredEntry(ir::AstNode const *root, ir::AstNode const *node)
{
    for (; node != root; node = node->Parent()) {
        if (node->IsCatchClause() || node->IsSwitchCaseStatement()) {
            return true;
        }
        auto *parent = node->Parent();
        if (parent != nullptr && parent->IsTryStatement() && parent->AsTryStatement()->FinallyBlock() == node) {
            return true;
        }
    }
    return false;
}

// Preparation owns the bound dependency graph only while closing and checking
// future stores. The enclosing loop retains immutable completed operations;
// predecessors, observations and dependency state are released before its body.
struct LoopFlow::Effect final {
    Effect(Checker *checker, ir::AstNode const *source, Type *result, AssignedVariables writes,
           std::vector<std::pair<varbinder::Variable const *, Type *>> facts,
           std::vector<ConditionObservation> observations, bool continues)
        : type(result),
          graph(checker, source),
          written(std::move(writes)),
          refinements(std::move(facts)),
          conditions(std::move(observations)),
          normal(continues && graph.IsReachable(graph.NormalExit()))
    {
    }
    Type *const type;
    ControlFlowGraph const graph;
    AssignedVariables const written;
    std::vector<std::pair<varbinder::Variable const *, Type *>> const refinements;
    std::vector<ConditionObservation> const conditions;
    bool const normal;
};

class LoopFlow::Preparation final {
public:
    Preparation(Checker *checker, ir::LoopStatement const &loop, ControlFlowGraph const &graph, FlowPoint header,
                FlowFacts const &entry, FlowTypes const &values, std::vector<Type const *> &stores,
                CheckedOperations &checked, CheckedOperations const *parent);
    void CheckStores();

private:
    enum class State { NEW, ACTIVE, CHECKED, DECLARED };

    struct Operation final {
        ir::AstNode const *source;
        std::vector<FlowPoint> entries;
        std::vector<FlowPoint> reads;
        std::vector<FlowPoint> stores;
        AssignedVariables inputs;
        AssignedVariables written;
        std::set<size_t> dependencies;
        std::vector<size_t> guards;
        std::shared_ptr<Effect const> checked;
        bool supported {true};
    };
    struct Observation final {
        ir::Expression const *expression;
        bool value;
        AssignedVariables inputs;
    };

    void Index(ir::AstNode const *node, size_t owner);
    size_t Owner(ir::AstNode const *node) const;
    void FindEntries();
    bool IsEntry(FlowPoint point, size_t owner) const;
    void FindObservations();
    void FindDependencies(size_t operation);
    void DependOnStores(size_t operation, FlowPoint read, varbinder::Variable const *variable);
    bool Prepare(size_t operation, std::vector<State> &states);
    bool Check(size_t operation);
    Type *InputType(Operation const &operation, varbinder::Variable const *variable) const;
    void PublishStores(size_t operation);

    Checker *const checker_;
    ir::LoopStatement const &loop_;
    ControlFlowGraph const &graph_;
    FlowPoint const header_;
    FlowFacts const &entry_;
    FlowTypes const &values_;
    std::vector<Type const *> &stores_;
    CheckedOperations &checked_;
    std::unordered_map<ir::AstNode const *, size_t> owners_;
    std::vector<Operation> operations_;
    std::vector<std::vector<FlowPoint>> predecessors_;
    AssignedVariables replaced_;
    std::vector<Observation> observations_;
    std::vector<std::optional<std::vector<size_t>>> conditions_;
};

LoopFlow::Preparation::Preparation(Checker *checker, ir::LoopStatement const &loop, ControlFlowGraph const &graph,
                                   FlowPoint header, FlowFacts const &entry, FlowTypes const &values,
                                   std::vector<Type const *> &stores, CheckedOperations &checked,
                                   CheckedOperations const *parent)
    : checker_(checker),
      loop_(loop),
      graph_(graph),
      header_(header),
      entry_(entry),
      values_(values),
      stores_(stores),
      checked_(checked),
      predecessors_(graph.Nodes().size()),
      conditions_(graph.Nodes().size())
{
    Index(&loop, NO_OPERATION);
    if (parent != nullptr) {
        for (auto &operation : operations_) {
            if (auto found = parent->find(operation.source); found != parent->end()) {
                operation.checked = found->second;
            }
        }
    }
    auto const &nodes = graph_.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        for (auto next : nodes[point].successors) {
            predecessors_[next].push_back(point);
        }
        auto owner = Owner(nodes[point].source);
        if (owner == NO_OPERATION || !values_.IsReachable(point)) {
            continue;
        }
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr) {
            operations_[owner].written.insert(written);
            operations_[owner].stores.push_back(point);
            if (values_.TypeInputAt(point) != written) {
                replaced_.insert(written);
            }
        }
        if (nodes[point].operation == FlowOperation::READ && nodes[point].source->IsIdentifier()) {
            auto *variable = nodes[point].source->AsIdentifier()->Variable();
            if (CanRefineVariable(variable)) {
                operations_[owner].inputs.insert(variable);
                operations_[owner].reads.push_back(point);
            }
        }
    }
    for (auto &operation : operations_) {
        // LEGACY switch/catch/finally entry computers still provide refinements
        // beyond this bound graph. Do not reject an operation using a broader
        // counterfactual input, or smuggle those computers into a clean-looking
        // query. Stores independent of local inputs can be checked normally.
        if (!operation.inputs.empty() && NeedsStructuredEntry(&loop, operation.source)) {
            operation.supported = false;
        }
    }
    FindEntries();
    FindObservations();
}

void LoopFlow::Preparation::Index(ir::AstNode const *node, size_t owner)
{
    if (node->IsScriptFunction() || node->IsMethodDefinition() || node->IsClassDefinition() ||
        node->IsClassDeclaration() || node->IsStructDeclaration() ||
        (node->IsExpression() && node->AsExpression()->IsTypeNode())) {
        return;
    }
    if (owner == NO_OPERATION &&
        (node->IsVariableDeclarator() || node->IsExpression() || IterationFor(node) != nullptr)) {
        owner = operations_.size();
        operations_.push_back({node, {}, {}, {}, {}, {}, {}, {}, nullptr, true});
    }
    if (owner != NO_OPERATION) {
        owners_.emplace(node, owner);
        auto &operation = operations_[owner];
        // LEGACY boundary: these operations need ownership of source exits or
        // unresolved callback timing, not merely a normal storage result.
        if (node->IsReturnStatement() || node->IsBreakStatement() || node->IsContinueStatement() ||
            (node->IsCallExpression() && node->AsCallExpression()->TrailingBlock() != nullptr)) {
            operation.supported = false;
        }
        // Existing metadata was not checked by this owner under closed inputs.
        // In particular, lowerings attach checked source inputs and contextual
        // attempts can retain partial results. Never certify them as a fresh
        // ordinary check simply because an expression already has a type.
        if ((node->IsExpression() && node->AsExpression()->TsType() != nullptr) ||
            (node->IsVariableDeclarator() && node->AsVariableDeclarator()->TsType() != nullptr)) {
            operation.supported = false;
        }
        if (node->IsArrowFunctionExpression()) {
            return;  // The function body has an independent checking context.
        }
    }
    node->Iterate([&](auto *child) { Index(child, owner); });
}

size_t LoopFlow::Preparation::Owner(ir::AstNode const *node) const
{
    auto found = owners_.find(node);
    return found != owners_.end() ? found->second : NO_OPERATION;
}

bool LoopFlow::Preparation::IsEntry(FlowPoint point, size_t owner) const
{
    std::vector<FlowPoint> work(predecessors_[point]);
    std::unordered_set<FlowPoint> visited;
    while (!work.empty()) {
        auto predecessor = work.back();
        work.pop_back();
        if (!visited.insert(predecessor).second || !values_.IsReachable(predecessor)) {
            continue;
        }
        if (predecessor == header_) {
            return true;
        }
        auto const &node = graph_.Nodes()[predecessor];
        if (node.source != nullptr) {
            if (Owner(node.source) != owner) {
                return true;
            }
        } else {
            work.insert(work.end(), predecessors_[predecessor].begin(), predecessors_[predecessor].end());
        }
    }
    return point == header_;
}

void LoopFlow::Preparation::FindEntries()
{
    auto const &nodes = graph_.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto owner = Owner(nodes[point].source);
        if (owner != NO_OPERATION && values_.IsReachable(point) && IsEntry(point, owner)) {
            operations_[owner].entries.push_back(point);
        }
    }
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
            CanRefineVariable(node->AsIdentifier()->Variable())) {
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

void LoopFlow::Preparation::FindObservations()
{
    // A stable Boolean alias reads the inputs of its initialized predicate.
    // Include those dependencies when selecting relevant guards; the ordinary
    // predicate computer still owns their actual refinement semantics.
    AliasInitializers aliases;
    for (auto *alias = entry_.aliases; alias != nullptr; alias = alias->previous) {
        aliases.emplace(alias->variable, alias->initializer);
    }
    auto const &nodes = graph_.Nodes();
    std::map<std::pair<ir::AstNode const *, bool>, size_t> ids;
    std::vector<std::optional<size_t>> generated(nodes.size());
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto kind = nodes[point].operation;
        if (kind != FlowOperation::CONDITION_TRUE && kind != FlowOperation::CONDITION_FALSE) {
            continue;
        }
        auto *expression = nodes[point].source->AsExpression();
        bool value = kind == FlowOperation::CONDITION_TRUE;
        auto [found, inserted] = ids.emplace(std::make_pair(expression, value), observations_.size());
        if (inserted) {
            observations_.push_back({expression, value, ReadBindings(expression, aliases)});
        }
        generated[point] = found->second;
    }
    conditions_[header_] = std::vector<size_t> {};
    std::vector<FlowPoint> work {header_};
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        auto output = *conditions_[point];
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr) {
            output.erase(
                std::remove_if(output.begin(), output.end(),
                               [&](auto observation) { return observations_[observation].inputs.count(written) != 0; }),
                output.end());
        }
        if (generated[point].has_value()) {
            auto value = *generated[point];
            auto position = std::lower_bound(output.begin(), output.end(), value);
            if (position == output.end() || *position != value) {
                output.insert(position, value);
            }
        }
        for (auto next : nodes[point].successors) {
            auto joined = conditions_[next].has_value() ? CommonObservations(*conditions_[next], output) : output;
            if (!conditions_[next].has_value() || joined != *conditions_[next]) {
                conditions_[next] = std::move(joined);
                work.push_back(next);
            }
        }
    }
    for (auto &operation : operations_) {
        if (operation.entries.empty()) {
            operation.supported = false;
            continue;
        }
        operation.guards = *conditions_[operation.entries.front()];
        for (auto point : operation.entries) {
            operation.guards = CommonObservations(operation.guards, *conditions_[point]);
        }
    }
}

void LoopFlow::Preparation::DependOnStores(size_t operation, FlowPoint read, varbinder::Variable const *variable)
{
    if (replaced_.count(variable) == 0) {
        return;
    }
    auto const &nodes = graph_.Nodes();
    std::vector<std::pair<FlowPoint, bool>> work {{read, false}};
    std::set<std::pair<FlowPoint, bool>> visited;
    while (!work.empty()) {
        auto [point, external] = work.back();
        work.pop_back();
        if (!visited.emplace(point, external).second) {
            continue;
        }
        for (auto predecessor : predecessors_[point]) {
            if (!values_.IsReachable(predecessor)) {
                continue;
            }
            auto const &node = nodes[predecessor];
            auto owner = Owner(node.source);
            bool outside = external || (node.source != nullptr && owner != operation);
            if (node.WrittenVariable() == variable && values_.TypeInputAt(predecessor) != variable) {
                // Earlier stores inside this same whole operation are checked
                // in their ordinary order. A recurrent store is a dependency:
                // reaching it crossed the source operation's boundary first.
                if (owner != NO_OPERATION && (owner != operation || outside)) {
                    operations_[operation].dependencies.insert(owner);
                }
                continue;
            }
            if (predecessor != header_) {
                work.emplace_back(predecessor, outside);
            }
        }
    }
}

void LoopFlow::Preparation::FindDependencies(size_t index)
{
    auto &operation = operations_[index];
    if (auto *iteration = IterationFor(operation.source); iteration != nullptr && iteration != &loop_) {
        auto owner = Owner(iteration->Right());
        if (owner != NO_OPERATION) {
            operation.dependencies.insert(owner);
        }
    }
    auto const &nodes = graph_.Nodes();
    for (auto point : operation.reads) {
        DependOnStores(index, point, nodes[point].source->AsIdentifier()->Variable());
    }
    for (auto guard : operation.guards) {
        auto const &observation = observations_[guard];
        bool relevant = std::any_of(observation.inputs.begin(), observation.inputs.end(),
                                    [&](auto *variable) { return operation.inputs.count(variable) != 0; });
        if (relevant) {
            auto owner = Owner(observation.expression);
            if (owner != NO_OPERATION && owner != index) {
                operation.dependencies.insert(owner);
            }
        }
    }
}

Type *LoopFlow::Preparation::InputType(Operation const &operation, varbinder::Variable const *variable) const
{
    std::vector<Type *> alternatives;
    for (auto point : operation.entries) {
        alternatives.push_back(values_.At(point, variable));
    }
    return CreateUnionType(checker_, std::move(alternatives));
}

bool LoopFlow::Preparation::Check(size_t index)
{
    auto &operation = operations_[index];
    auto &state = checker_->Analyzer().State();
    for (auto *input : operation.inputs) {
        if (input->TsType() == nullptr) {
            return false;
        }
    }
    struct RestoreContext final {
        CheckerContext &state;
        CheckerContext saved;
        ~RestoreContext()
        {
            state = std::move(saved);
        }
    } restore {state, state};
    // Contexts from the actual loop entry supply the containing function/class.
    // Only flow inputs change; lexical scope comes from the real source node.
    state.RestoreFlowFacts(entry_);
    state.ClearCompletion();
    for (auto *input : operation.inputs) {
        state.SetSmartCast(input, InputType(operation, input));
    }
    for (auto guard : operation.guards) {
        auto const &observation = observations_[guard];
        auto owner = Owner(observation.expression);
        bool relevant = std::any_of(observation.inputs.begin(), observation.inputs.end(),
                                    [&](auto *variable) { return operation.inputs.count(variable) != 0; });
        if (relevant && owner != NO_OPERATION && operations_[owner].checked != nullptr) {
            // LEGACY predicate extraction is reused explicitly. Its source
            // expression was checked with closed inputs; the finite must domain
            // above has killed the observation after every replacement write.
            ApplyConditionRefinements(checker_, const_cast<ir::Expression *>(observation.expression),
                                      observation.value);
        }
    }
    auto before = state.SaveFlowFacts();
    std::unordered_map<varbinder::Variable const *, Type *> inputs(before.types.begin(), before.types.end());
    ScopeContext scope(checker_, ir::EnclosingScope(operation.source));
    Type *type;
    if (auto *iteration = IterationFor(operation.source); iteration != nullptr) {
        type = checker_->Analyzer().CheckIterationBinding(const_cast<ir::ForOfStatement *>(iteration));
    } else {
        type = *checker_->Analyzer().CheckNode(const_cast<ir::AstNode *>(operation.source));
    }
    auto output = state.SaveFlowFacts();
    output.types.erase(std::remove_if(output.types.begin(), output.types.end(),
                                      [&](auto const &fact) {
                                          auto found = inputs.find(fact.first);
                                          return operation.written.count(fact.first) != 0 ||
                                                 (found != inputs.end() &&
                                                  checker_->Relation()->IsIdenticalTo(found->second, fact.second));
                                      }),
                       output.types.end());
    output.conditions.erase(std::remove_if(output.conditions.begin(), output.conditions.end(),
                                           [&](auto const &condition) {
                                               return std::find(before.conditions.begin(), before.conditions.end(),
                                                                condition) != before.conditions.end();
                                           }),
                            output.conditions.end());
    operation.checked =
        std::make_shared<Effect>(checker_, operation.source, type, operation.written, std::move(output.types),
                                 std::move(output.conditions), state.HasNormalContinuation());
    return true;
}

void LoopFlow::Preparation::PublishStores(size_t operation)
{
    std::unordered_map<ir::AstNode const *, Type const *> completed;
    // The ordinary graph constructor owns the shared storage-conversion proof.
    // These snapshots come only from a completed operation under closed inputs.
    for (auto const &node : operations_[operation].checked->graph.Nodes()) {
        if (node.storedType != nullptr) {
            completed.emplace(node.source, node.storedType);
        }
    }
    for (auto point : operations_[operation].stores) {
        auto found = completed.find(graph_.Nodes()[point].source);
        if (found != completed.end()) {
            stores_[point] = found->second;
        }
    }
}

bool LoopFlow::Preparation::Prepare(size_t operation, std::vector<State> &states)
{
    if (states[operation] != State::NEW) {
        return states[operation] == State::CHECKED;
    }
    states[operation] = State::ACTIVE;
    auto &record = operations_[operation];
    if (record.checked != nullptr) {
        PublishStores(operation);
        states[operation] = State::CHECKED;
        return true;
    }
    if (!record.supported) {
        states[operation] = State::DECLARED;
        return false;
    }
    FindDependencies(operation);
    bool supported = record.supported;
    for (auto dependency : record.dependencies) {
        supported = Prepare(dependency, states) && supported;
    }
    // A cycle and every operation depending on it retain their declared cover.
    // No member is checked using a provisional result from another member. The
    // later structured visit checks them normally under that closed widening.
    if (supported && Check(operation)) {
        PublishStores(operation);
        states[operation] = State::CHECKED;
        return true;
    }
    states[operation] = State::DECLARED;
    return false;
}

void LoopFlow::Preparation::CheckStores()
{
    std::vector<State> states(operations_.size(), State::NEW);
    AssignedVariables refined;
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        refined.insert(variable);
    }
    auto const &nodes = graph_.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto *variable = nodes[point].WrittenVariable();
        auto owner = Owner(nodes[point].source);
        if (owner != NO_OPERATION && values_.IsReachable(point) && refined.count(variable) != 0 &&
            nodes[point].operation == FlowOperation::WRITE && values_.TypeInputAt(point) != variable) {
            (void)Prepare(owner, states);
        }
    }
    for (auto const &operation : operations_) {
        if (operation.checked != nullptr) {
            checked_.emplace(operation.source, operation.checked);
        }
    }
}

LoopFlow::LoopFlow(Checker *checker, ir::LoopStatement const &loop)
    : checker_(checker),
      loop_(loop),
      function_(CurrentFunction(checker)),
      entry_(checker->Analyzer().State().SaveFlowFacts()),
      previous_(checker->Analyzer().loopFlow_)
{
    if (entry_.types.empty()) {
        checker_->Analyzer().loopFlow_ = this;
        return;
    }
    ControlFlowGraph graph(&loop);
    auto header = FindLoopHeader(graph, loop);
    std::vector<Type const *> stores(graph.Nodes().size());
    FlowTypes values(checker_, graph, header, entry_, &stores);
    AssignedVariables refined;
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        refined.insert(variable);
    }
    bool needsChecking = false;
    for (FlowPoint point = 0; point < graph.Nodes().size(); ++point) {
        auto const &node = graph.Nodes()[point];
        auto *written = node.WrittenVariable();
        if (node.operation == FlowOperation::WRITE && refined.count(written) != 0 &&
            values.TypeInputAt(point) != written && values.IsReachable(point)) {
            needsChecking = true;
            break;
        }
    }
    if (needsChecking) {
        CheckedOperations const *parent = nullptr;
        for (auto *outer = previous_; outer != nullptr; outer = outer->previous_) {
            if (outer->function_ == function_ && !outer->checked_.empty() && ContainsSource(&outer->loop_, &loop)) {
                parent = &outer->checked_;
                break;
            }
        }
        Preparation preparation(checker_, loop_, graph, header, entry_, values, stores, checked_, parent);
        preparation.CheckStores();
    }
    std::vector<std::pair<varbinder::Variable const *, Type *>> covers;
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        covers.emplace_back(variable, values.At(header, variable));
    }
    auto &state = checker_->Analyzer().State();
    for (auto const &[variable, type] : covers) {
        if (checker_->Relation()->IsIdenticalTo(type, variable->TsType())) {
            state.RemoveSmartCast(variable);
        } else {
            state.SetSmartCast(variable, type);
        }
    }
    // Preparation does not need this owner's replay path. Install it only
    // after construction succeeds; an exceptional type check must not leave
    // the analyzer pointing at a partially constructed owner.
    checker_->Analyzer().loopFlow_ = this;
}

LoopFlow::~LoopFlow()
{
    checker_->Analyzer().loopFlow_ = previous_;
}

std::optional<Type *> LoopFlow::Replay(ir::AstNode *node) const
{
    auto found = checked_.find(node);
    if (CurrentFunction(checker_) != function_ || found == checked_.end()) {
        return previous_ != nullptr ? previous_->Replay(node) : std::nullopt;
    }
    auto const &effect = *found->second;
    auto &state = checker_->Analyzer().State();
    if (effect.normal) {
        // A conditional store preserves the actual incoming value on its other
        // path. Replaying a saved final fact map would erase that dependence:
        // an old initializer fact could be resurrected after a replacement.
        // The immutable checked graph is a transfer over this visit's inputs,
        // including nested stores, short circuits and normal-path joins.
        auto input = state.SaveFlowFacts();
        FlowTypes values(checker_, effect.graph, effect.graph.Entry(), input);
        for (auto *variable : effect.written) {
            if (!CanRefineVariable(variable) || variable->TsType() == nullptr) {
                continue;
            }
            auto *type = values.At(effect.graph.NormalExit(), variable);
            if (checker_->Relation()->IsIdenticalTo(type, variable->TsType())) {
                state.RemoveSmartCast(variable);
            } else {
                state.SetSmartCast(variable, type);
            }
        }
        for (auto const &[variable, type] : effect.refinements) {
            auto *current = state.GetSmartCast(variable);
            state.SetSmartCast(variable, current == nullptr ? type : CreateIntersectionType(checker_, {current, type}));
        }
        // Stable predicate facts can carry correlations that independent type
        // covers cannot express. In particular, a non-returning conditional
        // operand leaves its opposite predicate on every normal continuation.
        for (auto const &condition : effect.conditions) {
            ApplyConditionRefinements(checker_, const_cast<ir::Expression *>(condition.expression), condition.value);
        }
    }
    if (!effect.normal) {
        checker_->Analyzer().AddStatus(CheckerStatus::MEET_THROW);
    }
    return effect.type;
}

void LoopFlow::RefineExit() const
{
    auto &state = checker_->Analyzer().State();
    if (!state.HasNormalContinuation()) {
        return;
    }
    ControlFlowGraph graph(checker_, &loop_);
    FlowTypes values(checker_, graph, FindLoopHeader(graph, loop_), entry_);
    if (!values.IsReachable(graph.NormalExit())) {
        return;
    }
    AssignedVariables bindings;
    for (auto const &[variable, type] : entry_.types) {
        (void)type;
        bindings.insert(variable);
    }
    for (auto const &node : graph.Nodes()) {
        auto *variable = node.WrittenVariable();
        if (CanRefineVariable(variable) && variable->TsType() != nullptr &&
            !ContainsSource(&loop_, variable->Declaration()->Node())) {
            bindings.insert(variable);
        }
    }
    for (auto *variable : bindings) {
        auto *cover = values.At(graph.NormalExit(), variable);
        auto *current = state.GetSmartCast(variable);
        current = current != nullptr ? current : variable->TsType();
        if (!checker_->Relation()->IsIdenticalTo(cover, current) && checker_->Relation()->IsSubtypeOf(cover, current)) {
            state.SetSmartCast(variable, cover);
        }
    }
}

}  // namespace ark::es2panda::checker
