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

#include "checker/checkedOperations.h"
#include "checker/checker.h"
#include "checker/conditionFacts.h"
#include "checker/flowTypes.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "util/helpers.h"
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

static bool ContainsSource(ir::AstNode const *root, ir::AstNode const *node)
{
    for (; node != nullptr; node = node->Parent()) {
        if (node == root) {
            return true;
        }
    }
    return false;
}

static bool IsFunctionBody(ir::AstNode const &region)
{
    auto *parent = region.Parent();
    return parent != nullptr && parent->IsScriptFunction() && parent->AsScriptFunction()->Body() == &region;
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
// future stores. Their region retains immutable completed operations;
// predecessors, observations and dependency state are released before its body.
struct CheckedOperations::Effect final {
    Effect(Checker *checker, ir::AstNode const *source, Type *result,
           std::vector<std::pair<varbinder::Variable const *, Type *>> facts,
           std::vector<ConditionObservation> observations, bool continues)
        : type(result),
          graph(checker, source),
          refinements(std::move(facts)),
          conditions(std::move(observations)),
          normal(continues && graph.IsReachable(graph.NormalExit()))
    {
    }
    Type *const type;
    ControlFlowGraph const graph;
    std::vector<std::pair<varbinder::Variable const *, Type *>> const refinements;
    std::vector<ConditionObservation> const conditions;
    bool const normal;
};

class CheckedOperations::Preparation final {
public:
    Preparation(Checker *checker, ir::AstNode const &region, ControlFlowGraph const &graph, FlowPoint header,
                FlowFacts const &entry, FlowTypes const &values, std::vector<Type const *> &stores, Records &checked,
                Records const *parent);
    void CheckStores(AssignedVariables const &variables);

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
    ir::AstNode const &region_;
    ControlFlowGraph const &graph_;
    FlowPoint const header_;
    FlowFacts const &entry_;
    FlowTypes const &values_;
    std::vector<Type const *> &stores_;
    Records &checked_;
    std::unordered_map<ir::AstNode const *, size_t> owners_;
    std::vector<Operation> operations_;
    std::vector<std::vector<FlowPoint>> predecessors_;
    AssignedVariables replaced_;
    std::vector<Observation> observations_;
    std::vector<std::optional<std::vector<size_t>>> conditions_;
};

CheckedOperations::Preparation::Preparation(Checker *checker, ir::AstNode const &region, ControlFlowGraph const &graph,
                                            FlowPoint header, FlowFacts const &entry, FlowTypes const &values,
                                            std::vector<Type const *> &stores, Records &checked, Records const *parent)
    : checker_(checker),
      region_(region),
      graph_(graph),
      header_(header),
      entry_(entry),
      values_(values),
      stores_(stores),
      checked_(checked),
      predecessors_(graph.Nodes().size()),
      conditions_(graph.Nodes().size())
{
    Index(&region, NO_OPERATION);
    for (auto &operation : operations_) {
        if (auto found = checked.find(operation.source); found != checked.end()) {
            operation.checked = found->second;
        } else if (parent != nullptr) {
            if (auto inherited = parent->find(operation.source); inherited != parent->end()) {
                operation.checked = inherited->second;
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
            if (HasLocalStorage(variable)) {
                operations_[owner].inputs.insert(variable);
                operations_[owner].reads.push_back(point);
                // A captured input may change across calls or suspension. Do
                // not precheck its reader in a broader counterfactual context;
                // an independent lifetime proof is needed before preparing it.
                if (variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
                    operations_[owner].supported = false;
                }
            }
        }
    }
    for (auto &operation : operations_) {
        // LEGACY switch/catch/finally entry computers still provide refinements
        // beyond this bound graph. Do not reject an operation using a broader
        // counterfactual input, or smuggle those computers into a clean-looking
        // query. Stores independent of local inputs can be checked normally.
        if (!operation.inputs.empty() && NeedsStructuredEntry(&region, operation.source)) {
            operation.supported = false;
        }
    }
    FindEntries();
    FindObservations();
}

void CheckedOperations::Preparation::Index(ir::AstNode const *node, size_t owner)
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

size_t CheckedOperations::Preparation::Owner(ir::AstNode const *node) const
{
    auto found = owners_.find(node);
    return found != owners_.end() ? found->second : NO_OPERATION;
}

bool CheckedOperations::Preparation::IsEntry(FlowPoint point, size_t owner) const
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

void CheckedOperations::Preparation::FindEntries()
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

void CheckedOperations::Preparation::FindObservations()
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
        auto *written = nodes[point].WrittenVariable();
        bool const suspended = nodes[point].operation == FlowOperation::SUSPEND;
        if (written != nullptr || suspended) {
            auto changed = [&](varbinder::Variable const *variable) {
                return variable == written ||
                       (suspended && (variable->TsType() == nullptr ||
                                      !checker_->Relation()->IsSubtypeOf(
                                          ExternalReplacementType(checker_, variable, graph_.Function()),
                                          checker_->GlobalNeverType())));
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

void CheckedOperations::Preparation::DependOnStores(size_t operation, FlowPoint read,
                                                    varbinder::Variable const *variable)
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

void CheckedOperations::Preparation::FindDependencies(size_t index)
{
    auto &operation = operations_[index];
    if (auto *iteration = IterationFor(operation.source); iteration != nullptr && iteration != &region_) {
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

Type *CheckedOperations::Preparation::InputType(Operation const &operation, varbinder::Variable const *variable) const
{
    std::vector<Type *> alternatives;
    for (auto point : operation.entries) {
        alternatives.push_back(values_.At(point, variable));
    }
    return CreateUnionType(checker_, std::move(alternatives));
}

bool CheckedOperations::Preparation::Check(size_t index)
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
    // The active region supplies the containing function/class.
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
    operation.checked = std::make_shared<Effect>(checker_, operation.source, type, std::move(output.types),
                                                 std::move(output.conditions), state.HasNormalContinuation());
    return true;
}

void CheckedOperations::Preparation::PublishStores(size_t operation)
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

bool CheckedOperations::Preparation::Prepare(size_t operation, std::vector<State> &states)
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

void CheckedOperations::Preparation::CheckStores(AssignedVariables const &variables)
{
    std::vector<State> states(operations_.size(), State::NEW);
    auto const &nodes = graph_.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto *variable = nodes[point].WrittenVariable();
        auto owner = Owner(nodes[point].source);
        if (owner != NO_OPERATION && values_.IsReachable(point) && variables.count(variable) != 0 &&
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

CheckedOperations::CheckedOperations(Checker *checker, ir::AstNode const &region)
    : checker_(checker),
      region_(region),
      function_(CurrentFunction(checker)),
      previous_(checker->Analyzer().checkedOperations_),
      entry_(checker->Analyzer().State().SaveFlowFacts())
{
    checker_->Analyzer().checkedOperations_ = this;
}

CheckedOperations::~CheckedOperations()
{
    ES2PANDA_ASSERT(checker_->Analyzer().checkedOperations_ == this);
    checker_->Analyzer().checkedOperations_ = previous_;
}

std::vector<std::pair<varbinder::Variable const *, Type *>> CheckedOperations::Prepare(
    ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts, AssignedVariables const &variables)
{
    // Preparation borrows the active function's complete checking context.
    // Another body's writes remain unknown; restoring flow facts alone would
    // not restore its inference, catch or diagnostic context.
    ES2PANDA_ASSERT(CurrentFunction(checker_) == function_);
    std::vector<Type const *> stores(graph.Nodes().size());
    FlowTypes values(checker_, graph, entry, facts, &stores);
    bool needsChecking = false;
    for (FlowPoint point = 0; point < graph.Nodes().size(); ++point) {
        auto const &node = graph.Nodes()[point];
        auto *written = node.WrittenVariable();
        if (node.operation == FlowOperation::WRITE && variables.count(written) != 0 &&
            values.TypeInputAt(point) != written && values.IsReachable(point)) {
            needsChecking = true;
            break;
        }
    }
    if (needsChecking) {
        Records const *parent = nullptr;
        for (auto *outer = previous_; outer != nullptr; outer = outer->previous_) {
            if (outer->function_ == function_ && !outer->checked_.empty() &&
                ContainsSource(&outer->region_, &region_)) {
                parent = &outer->checked_;
                break;
            }
        }
        Preparation preparation(checker_, region_, graph, entry, facts, values, stores, checked_, parent);
        preparation.CheckStores(variables);
        for (auto const &[source, effect] : checked_) {
            (void)source;
            auto const &nodes = effect->graph.Nodes();
            for (FlowPoint point = 0; point < nodes.size(); ++point) {
                auto const &node = nodes[point];
                if (node.storedType != nullptr && effect->graph.IsReachable(point)) {
                    RecordStore(node.source, node.WrittenVariable(), node.storedType);
                }
            }
        }
    }
    std::vector<std::pair<varbinder::Variable const *, Type *>> covers;
    for (auto *variable : variables) {
        covers.emplace_back(variable, values.At(entry, variable));
    }
    return covers;
}

static std::optional<std::pair<ir::AstNode const *, varbinder::Variable const *>> LocalStore(ir::AstNode const *node)
{
    if (node->IsAssignmentExpression()) {
        auto *left = node->AsAssignmentExpression()->Left();
        if (left->IsIdentifier()) {
            return std::make_pair(left, left->AsIdentifier()->Variable());
        }
    } else if (node->IsVariableDeclarator()) {
        auto *id = node->AsVariableDeclarator()->Id();
        auto *parent = node->Parent();
        // Iteration checking publishes the element store separately from the
        // declaration's default-initialization check. Never certify the latter
        // as the value assigned on each iteration.
        if (id->IsIdentifier() && (parent == nullptr || IterationFor(parent) == nullptr)) {
            return std::make_pair(node, id->AsIdentifier()->Variable());
        }
    }
    return std::nullopt;
}

static bool HasFreshValues(ir::AstNode const *node)
{
    if ((node->IsExpression() && node->AsExpression()->IsTypeNode()) ||
        (node->IsIdentifier() && !node->AsIdentifier()->IsReference())) {
        return true;
    }
    if ((node->IsExpression() && node->AsExpression()->TsType() != nullptr) ||
        (node->IsVariableDeclarator() && node->AsVariableDeclarator()->TsType() != nullptr)) {
        return false;
    }
    bool fresh = true;
    node->Iterate([&](auto *child) { fresh = fresh && HasFreshValues(child); });
    return fresh;
}

bool CheckedOperations::IsFreshStore(ir::AstNode const *node) const
{
    auto store = LocalStore(node);
    return function_ != nullptr && store.has_value() && HasLocalStorage(store->second) &&
           store->second->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) &&
           util::Helpers::GetContainingFunction(node) == function_ && HasFreshValues(node);
}

void CheckedOperations::RecordStore(ir::AstNode const *operation, Type const *type)
{
    auto store = LocalStore(operation);
    ES2PANDA_ASSERT(store.has_value());
    RecordStore(store->first, store->second, type);
}

void CheckedOperations::RecordStore(ir::AstNode const *source, varbinder::Variable const *variable, Type const *type)
{
    if (!HasLocalStorage(variable) || !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) ||
        util::Helpers::GetContainingFunction(source) != function_) {
        return;
    }
    auto *stored = GetCompletedStoreType(checker_, type, variable);
    if (stored == nullptr) {
        return;
    }
    for (auto *owner = this; owner != nullptr && owner->function_ == function_; owner = owner->previous_) {
        if (ContainsSource(&owner->region_, source)) {
            owner->stores_.emplace(source, stored);
        }
        if (IsFunctionBody(owner->region_)) {
            break;  // Never publish into an older contextual attempt of this body.
        }
    }
}

Type *CheckedOperations::StoredType(ir::AstNode const *source) const
{
    std::vector<Type *> covers;
    auto *function = util::Helpers::GetContainingFunction(source);
    for (auto *owner = this; owner != nullptr; owner = owner->previous_) {
        if (owner->function_ == function) {
            if (auto stored = owner->stores_.find(source); stored != owner->stores_.end()) {
                covers.push_back(const_cast<Type *>(stored->second));
            }
            if (IsFunctionBody(owner->region_)) {
                break;
            }
        }
    }
    return covers.empty() ? nullptr : CreateUnionType(checker_, std::move(covers));
}

bool CheckedOperations::StorePreservesType(ir::AstNode const *source, Type const *type) const
{
    if (auto *stored = StoredType(source); stored != nullptr) {
        return checker_->Relation()->IsSubtypeOf(stored, type);
    }
    // An absent graph point is unmodelled, not unreachable. In particular a
    // class initializer or another function's write cannot be checked by
    // borrowing only this function's flow facts and lexical scope.
    bool modelled = false;
    for (FlowPoint point = 0; point < boundGraph_->Nodes().size(); ++point) {
        auto const &node = boundGraph_->Nodes()[point];
        if (node.source == source && node.WrittenVariable() != nullptr) {
            modelled = true;
            if (boundGraph_->IsReachable(point)) {
                return false;
            }
        }
    }
    return modelled;
}

bool CheckedOperations::WritesPreserveType(varbinder::Variable const *variable, Type const *type)
{
    // This sufficient proof includes the initial value domain. Parameter entry
    // has no owned source initializer, so retain its declared cover. Excluding
    // entry stores after a guard requires a separate lifetime proof; never
    // substitute a parameter's constraint for its possible incoming values.
    auto *declaration = variable->Declaration();
    auto *declaringFunction =
        declaration->Node() != nullptr ? util::Helpers::GetContainingFunction(declaration->Node()) : nullptr;
    if (declaringFunction == nullptr || declaration->IsParameterDecl() || !preserving_.insert(variable).second) {
        return false;
    }
    struct Finish final {
        AssignedVariables &active;
        varbinder::Variable const *variable;
        ~Finish()
        {
            active.erase(variable);
        }
    } finish {preserving_, variable};
    if (boundGraph_ == nullptr) {
        boundGraph_ = std::make_unique<ControlFlowGraph const>(&region_);
    }
    (void)Prepare(*boundGraph_, boundGraph_->Entry(), entry_, {variable});
    bool preserves = true;
    bool initialized = false;
    declaringFunction->IterateRecursively([&](ir::AstNode const *node) {
        if (!preserves) {
            return;
        }
        if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
            node->AsVariableDeclarator()->Id()->AsIdentifier()->Variable() == variable) {
            // Initialization is a store too. An async initializer can resume
            // after its parent publishes a Promise into the captured binding.
            // Ignoring it would make a fresh predicate unsafe across await.
            initialized = true;
            preserves = StorePreservesType(node, type);
        } else if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier())) {
            auto *written = node->AsIdentifier()->Variable();
            if (written == nullptr || written == variable) {
                preserves = written != nullptr && StorePreservesType(node, type);
            }
        }
    });
    return initialized && preserves;
}

bool CheckedOperations::AllWritesPreserveType(Checker *checker, varbinder::Variable const *variable, Type const *type)
{
    auto *function = CurrentFunction(checker);
    if (function == nullptr || checker->Analyzer().IsCheckingUnreachable()) {
        return false;
    }
    for (auto *owner = checker->Analyzer().checkedOperations_; owner != nullptr; owner = owner->previous_) {
        if (owner->preserving_.count(variable) != 0) {
            return false;
        }
    }
    for (auto *owner = checker->Analyzer().checkedOperations_; owner != nullptr; owner = owner->previous_) {
        if (owner->function_ == function && IsFunctionBody(owner->region_)) {
            return owner->WritesPreserveType(variable, type);
        }
    }
    return false;
}

// Source stores that finish before a closure/class is created, and cannot
// execute again after that creation, cannot replace its captured slot while it
// waits. Both conditions matter: a loop initializer can dominate creation and
// still run again. This uses bound execution edges, never cached type metadata.
static bool CompletesBeforeCapture(ControlFlowGraph const &graph, ir::AstNode const *store,
                                   ir::ScriptFunction const *function)
{
    auto const &nodes = graph.Nodes();
    std::unordered_set<FlowPoint> stores;
    std::vector<FlowPoint> captures;
    std::vector<std::vector<FlowPoint>> predecessors(nodes.size());
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto const &node = nodes[point];
        for (auto next : node.successors) {
            predecessors[next].push_back(point);
        }
        if (node.source == store &&
            (node.operation == FlowOperation::WRITE || node.operation == FlowOperation::DEFAULT_INITIALIZATION)) {
            stores.insert(point);
        }
        if ((node.operation == FlowOperation::FUNCTION || node.operation == FlowOperation::CLASS) &&
            ContainsSource(node.source, function) && graph.IsReachable(point)) {
            captures.push_back(point);
        }
    }
    if (stores.empty() || captures.empty()) {
        return false;
    }
    for (auto capture : captures) {
        std::vector<bool> visited(nodes.size());
        std::vector<FlowPoint> work {capture};
        while (!work.empty()) {
            auto point = work.back();
            work.pop_back();
            if (visited[point]) {
                continue;
            }
            visited[point] = true;
            if (point == graph.Entry()) {
                return false;  // A creation path that has not completed this store.
            }
            if (stores.count(point) == 0) {
                for (auto previous : predecessors[point]) {
                    if (graph.IsReachable(previous)) {
                        work.push_back(previous);
                    }
                }
            }
        }
        // Reexecuting a lexical declaration creates a new binding, not a
        // replacement of this capture. A var initializer or an assignment can
        // instead revisit the same storage and must also pass the recurrence check.
        auto *binding = store->IsVariableDeclarator() ? store->AsVariableDeclarator()->Id()->Variable() : nullptr;
        auto *declaration = binding != nullptr ? binding->Declaration() : nullptr;
        if (declaration != nullptr && (declaration->IsLetOrConstDecl() || declaration->IsReadonlyDecl())) {
            continue;
        }
        std::fill(visited.begin(), visited.end(), false);
        work = {capture};
        while (!work.empty()) {
            auto point = work.back();
            work.pop_back();
            if (visited[point]) {
                continue;
            }
            visited[point] = true;
            if (stores.count(point) != 0) {
                return false;  // The same binding can be initialized/replaced again.
            }
            work.insert(work.end(), nodes[point].successors.begin(), nodes[point].successors.end());
        }
    }
    return true;
}

Type *CheckedOperations::ExternalReplacementType(Checker *checker, varbinder::Variable const *variable,
                                                 ir::ScriptFunction const *function)
{
    ES2PANDA_ASSERT(HasLocalStorage(variable) && variable->TsType() != nullptr);
    auto *declaration = variable->Declaration();
    auto *declaringFunction =
        declaration->Node() != nullptr ? util::Helpers::GetContainingFunction(declaration->Node()) : nullptr;
    auto *declared = variable->TsType();
    if (function == nullptr || declaringFunction == nullptr || !declaringFunction->HasBody()) {
        return declared;
    }
    // Each activation owns its parameters and locals. Other activations of the
    // same function cannot change those slots. Binding records every writer
    // across a function/class boundary; ordinary local-only writes need no scan.
    if (declaringFunction == function && !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        return checker->GlobalNeverType();
    }
    std::vector<ir::AstNode const *> writes;
    std::vector<ir::VariableDeclarator const *> initializers;
    bool unknown = false;
    declaringFunction->IterateRecursively([&](ir::AstNode const *node) {
        if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
            node->AsVariableDeclarator()->Id()->AsIdentifier()->Variable() == variable) {
            initializers.push_back(node->AsVariableDeclarator());
        } else if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier())) {
            auto *written = node->AsIdentifier()->Variable();
            if (written == variable) {
                writes.push_back(node);
            } else if (written == nullptr) {
                unknown = true;
            }
        }
    });
    if (unknown) {
        return declared;
    }
    // A lexical binding that is never assigned after initialization cannot be
    // replaced. Repeated declarations in a loop create independent captures.
    if (writes.empty() && !declaration->IsVarDecl()) {
        return checker->GlobalNeverType();
    }
    auto *owner = checker->Analyzer().checkedOperations_;
    auto activeGraph = [&](ir::ScriptFunction const *body) -> ControlFlowGraph const * {
        for (auto *frame = owner; frame != nullptr; frame = frame->previous_) {
            if (frame->function_ == body && IsFunctionBody(frame->region_)) {
                if (frame->boundGraph_ == nullptr) {
                    frame->boundGraph_ = std::make_unique<ControlFlowGraph const>(&frame->region_);
                }
                return frame->boundGraph_.get();
            }
        }
        return nullptr;
    };
    auto *graph = activeGraph(declaringFunction);
    std::unique_ptr<ControlFlowGraph const> temporary;
    if (graph == nullptr) {
        temporary = std::make_unique<ControlFlowGraph const>(declaringFunction->Body());
        graph = temporary.get();
    }
    std::vector<Type *> covers;
    auto replacement = [&](ir::AstNode const *source) {
        bool modelled = false;
        bool reachable = false;
        bool localStore = true;
        auto *writer = util::Helpers::GetContainingFunction(source);
        auto *writeGraph = writer == declaringFunction ? graph : activeGraph(writer);
        if (writeGraph != nullptr) {
            for (FlowPoint point = 0; point < writeGraph->Nodes().size(); ++point) {
                auto const &node = writeGraph->Nodes()[point];
                if (node.source == source && node.WrittenVariable() == variable &&
                    node.operation != FlowOperation::DECLARATION) {
                    modelled = true;
                    reachable = reachable || writeGraph->IsReachable(point);
                    localStore = localStore && node.operation != FlowOperation::UNKNOWN_WRITE;
                }
            }
        }
        if (modelled && (!reachable || (declaringFunction == function && writer == function && localStore))) {
            return;  // Not another activation's write to this activation's slot.
        }
        if (declaringFunction != function && CompletesBeforeCapture(*graph, source, function)) {
            return;
        }
        auto *stored = owner != nullptr ? owner->StoredType(source) : nullptr;
        covers.push_back(stored != nullptr ? stored : declared);
    };
    for (auto *source : writes) {
        replacement(source);
    }
    if (declaringFunction != function) {
        for (auto *initializer : initializers) {
            replacement(initializer);
        }
    }
    if (initializers.empty() && !declaration->IsParameterDecl()) {
        covers.push_back(declared);
    }
    return covers.empty() ? checker->GlobalNeverType() : CreateUnionType(checker, std::move(covers));
}

void CheckFunctionBody(Checker *checker, ir::ScriptFunction *function)
{
    ES2PANDA_ASSERT(function->HasBody());
    CheckedOperations operations(checker, *function->Body());
    checker->Analyzer().CheckNode(function->Body());
}

std::optional<Type *> CheckedOperations::Replay(ir::AstNode *node) const
{
    auto found = checked_.find(node);
    auto *function = CurrentFunction(checker_);
    if (function != function_ || found == checked_.end()) {
        // A body attempt owns its entire source visit. It must not fall back
        // to an older attempt of this same function after a contextual retry.
        if (function == function_ && IsFunctionBody(region_)) {
            return std::nullopt;
        }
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
        state.RestoreFlowFacts(FlowTypes::Transfer(checker_, effect.graph, effect.graph.Entry(),
                                                   effect.graph.NormalExit(), state.SaveFlowFacts()));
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

}  // namespace ark::es2panda::checker
