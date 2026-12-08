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
#include "checker/typeNarrowing.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "util/helpers.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <limits>
#include <optional>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static constexpr size_t NO_OPERATION = std::numeric_limits<size_t>::max();

static bool IsFunctionBody(ir::AstNode const &region)
{
    auto *parent = region.Parent();
    return parent != nullptr && parent->IsScriptFunction() && parent->AsScriptFunction()->Body() == &region;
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

FlowTransfer CheckedOperations::Effect::Transfer(Checker *checker, ir::AstNode const *source, FlowFacts facts) const
{
    std::vector<FlowPoint> exits {range.exit};
    if (range.otherExit.has_value()) {
        exits.push_back(*range.otherExit);
    }
    return FlowTypes::Transfer(checker, *graph, range.entry, *source, std::move(exits), std::move(facts));
}

class CheckedOperations::Preparation final {
public:
    Preparation(Checker *checker, ir::AstNode const &region, ControlFlowGraph const &graph, FlowPoint header,
                FlowFacts const &entry, FlowTypes const &values, FlowTypes::StoreTypes &stores, Records &checked,
                Records const *parent);
    void CheckStores(AssignedVariables const &variables);

private:
    enum class State { NEW, ACTIVE, CHECKED, DECLARED };

    struct Operation final {
        explicit Operation(ir::AstNode const *node) : source(node) {}

        ir::AstNode const *source;
        std::optional<ControlFlowGraph::Evaluation> range;
        std::vector<std::pair<FlowPoint, varbinder::Variable const *>> reads;
        std::vector<FlowPoint> stores;
        AssignedVariables inputs;
        std::set<size_t> dependencies;
        std::vector<FlowConditions::Guard const *> guards;
        std::optional<Effect> checked;
        bool supported {true};
    };

    void Index(ir::AstNode const *node, size_t owner);
    size_t Owner(ir::AstNode const *node) const;
    void FindDependencies(size_t operation);
    void DependOnStores(size_t operation, FlowPoint read, varbinder::Variable const *variable);
    bool Prepare(size_t operation, std::vector<State> &states);
    bool Check(size_t operation);
    Type *InputType(Operation const &operation, varbinder::Variable const *variable) const;
    void PublishStores(size_t operation);

    Checker *const checker_;
    ir::AstNode const &region_;
    ControlFlowGraph const &graph_;
    FlowFacts const &entry_;
    FlowTypes const &values_;
    FlowTypes::StoreTypes &stores_;
    Records &checked_;
    std::unordered_map<ir::AstNode const *, size_t> owners_;
    std::vector<Operation> operations_;
    AssignedVariables replaced_;
    FlowConditions const conditions_;
};

CheckedOperations::Preparation::Preparation(Checker *checker, ir::AstNode const &region, ControlFlowGraph const &graph,
                                            FlowPoint header, FlowFacts const &entry, FlowTypes const &values,
                                            FlowTypes::StoreTypes &stores, Records &checked, Records const *parent)
    : checker_(checker),
      region_(region),
      graph_(graph),
      entry_(entry),
      values_(values),
      stores_(stores),
      checked_(checked),
      conditions_(checker, graph, header, &values, {}, nullptr, entry.aliases)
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
    for (auto point : values_.points_) {
        auto owner = Owner(nodes[point].source);
        if (owner == NO_OPERATION) {
            continue;
        }
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr) {
            operations_[owner].stores.push_back(point);
            if (values_.TypeInputAt(point) != written) {
                replaced_.insert(written);
            }
        }
        auto addInput = [&](varbinder::Variable const *variable, ir::AstNode const *capture = nullptr) {
            if (!HasLocalStorage(variable) ||
                (capture != nullptr && ir::IsInSubtree(variable->Declaration()->Node(), capture))) {
                return;
            }
            auto &operation = operations_[owner];
            operation.inputs.insert(variable);
            operation.reads.emplace_back(point, variable);
            // A captured input may change across calls or suspension. Early
            // checking needs an independent lifetime proof for such an input.
            if (variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
                operation.supported = false;
            }
        };
        auto const &node = nodes[point];
        if (node.operation == FlowOperation::READ && node.source->IsIdentifier()) {
            addInput(node.source->AsIdentifier()->Variable());
        } else if (node.operation == FlowOperation::FUNCTION || node.operation == FlowOperation::CLASS) {
            // Checking the nested body can use the reaching types of captured
            // locals. Its reads belong to its own graph, so add the capture
            // dependencies at its creation point in the enclosing graph.
            for (auto *variable : varbinder::FindCaptured(checker_->Allocator(), node.source)) {
                addInput(variable, node.source);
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
    for (auto &operation : operations_) {
        operation.range = graph_.EvaluationOf(operation.source);
        if (!operation.range.has_value()) {
            operation.supported = false;
        } else if (!operation.inputs.empty()) {
            // Checked inputs come from the evaluation's entry. A finalizer
            // with several entries still uses ordinary checking above.
            auto point = operation.range->entry;
            operation.supported = operation.supported && values_.IsReachable(point);
            operation.guards = conditions_.CommonAt({point});
        }
    }
}

void CheckedOperations::Preparation::Index(ir::AstNode const *node, size_t owner)
{
    if (node->IsExpression() && node->AsExpression()->IsTypeNode()) {
        return;
    }
    if (node->IsScriptFunction() || node->IsMethodDefinition() || node->IsClassDefinition() ||
        node->IsClassDeclaration() || node->IsStructDeclaration()) {
        if (owner != NO_OPERATION) {
            owners_.emplace(node, owner);
        }
        return;
    }
    if (owner == NO_OPERATION &&
        (node->IsVariableDeclarator() || node->IsExpression() || IterationFor(node) != nullptr)) {
        owner = operations_.size();
        operations_.emplace_back(node);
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
        for (auto predecessor : graph_.Predecessors()[point]) {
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
            // The input type follows the backedge at the loop header. Follow
            // it here too, or a store reached on the next iteration can rely
            // on a provisional overload choice from this one.
            work.emplace_back(predecessor, outside);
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
    for (auto [point, variable] : operation.reads) {
        DependOnStores(index, point, variable);
    }
    for (auto *observation : operation.guards) {
        if (observation->DependsOn(operation.inputs)) {
            auto owner = Owner(observation->expression);
            if (owner != NO_OPERATION && owner != index) {
                operation.dependencies.insert(owner);
            }
        }
    }
}

Type *CheckedOperations::Preparation::InputType(Operation const &operation, varbinder::Variable const *variable) const
{
    ES2PANDA_ASSERT(operation.range.has_value());
    return values_.At(operation.range->entry, variable);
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
    struct RestoreFlow final {
        FlowState &state;
        FlowState saved;
        ~RestoreFlow()
        {
            state = std::move(saved);
        }
    } restore {state, state};
    // Only flow inputs change. The source node supplies lexical ownership.
    state.RestoreFlowFacts(entry_);
    for (auto *input : operation.inputs) {
        state.SetSmartCast(input, InputType(operation, input));
    }
    std::vector<ConditionObservation> observations;
    for (auto *observation : operation.guards) {
        auto owner = Owner(observation->expression);
        if (observation->DependsOn(operation.inputs) && owner != NO_OPERATION &&
            operations_[owner].checked.has_value()) {
            // These predicates were checked with closed inputs and remained
            // true on every incoming path. Apply their bounds to the input
            // types already supplied by reaching stores.
            for (auto [input, bound] : GetConditionTypeBounds(checker_, observation->expression, observation->value)) {
                if (operation.inputs.count(input) != 0) {
                    auto *current = state.GetSmartCast(input);
                    auto *source = current != nullptr ? current : input->TsType();
                    state.RefineByPredicate(input, NarrowToTypeBound(checker_, source, bound));
                }
            }
            observations.push_back({observation->expression, observation->value});
        }
    }
    ApplyConditionObservations(checker_, Span<ConditionObservation const>(observations));
    ScopeContext scope(checker_, ir::EnclosingScope(operation.source));
    Type *type;
    auto *iteration = IterationFor(operation.source);
    if (iteration != nullptr) {
        type = checker_->Analyzer().CheckIterationBinding(const_cast<ir::ForOfStatement *>(iteration));
    } else {
        type = *checker_->Analyzer().CheckNode(const_cast<ir::AstNode *>(operation.source));
    }
    ES2PANDA_ASSERT(operation.range.has_value());
    Effect effect {type, &graph_, *operation.range, state.HasNormalContinuation(), {}};
    for (auto point : operation.stores) {
        auto const &node = graph_.Nodes()[point];
        auto *binding = node.WrittenVariable();
        if (binding == nullptr || !binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
            continue;
        }
        auto accepted = state.stores_.find(node.source);
        auto *stored = accepted != state.stores_.end() ? accepted->second : nullptr;
        if (iteration != nullptr && stored == nullptr) {
            // Iteration binding supplies the selected conversion directly.
            stored = GetCompletedStoreType(checker_, type, binding);
        }
        if (stored != nullptr) {
            effect.captures.push_back({node.source, binding, stored});
        }
    }
    operation.checked = std::move(effect);
    return true;
}

void CheckedOperations::Preparation::PublishStores(size_t operation)
{
    for (auto point : operations_[operation].stores) {
        if (auto *stored = graph_.StoredTypeAt(checker_, point); stored != nullptr) {
            stores_[point] = stored;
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
    if (record.checked.has_value()) {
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
    for (auto point : values_.points_) {
        auto *variable = nodes[point].WrittenVariable();
        auto owner = Owner(nodes[point].source);
        if (owner != NO_OPERATION && variables.count(variable) != 0 && nodes[point].operation == FlowOperation::WRITE &&
            values_.TypeInputAt(point) != variable) {
            (void)Prepare(owner, states);
        }
    }
    for (auto const &operation : operations_) {
        if (operation.checked.has_value()) {
            checked_.emplace(operation.source, *operation.checked);
        }
    }
}

CheckedOperations::CheckedOperations(Checker *checker, ir::AstNode const &region)
    : checker_(checker),
      region_(region),
      function_(util::Helpers::GetContainingFunction(&region)),
      flow_(&checker->Analyzer().State()),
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

FlowFacts::Types CheckedOperations::Prepare(ControlFlowGraph const &graph, FlowPoint entry,
                                            AssignedVariables const &variables)
{
    // Preparation borrows the active function's complete checking context.
    // Another body's writes remain unknown; restoring flow facts alone would
    // not restore its inference, catch or diagnostic context.
    ES2PANDA_ASSERT(&checker_->Analyzer().State() == flow_);
    // A transfer outside this loop cannot contribute to its next iteration.
    // Keep an enclosing loop's writes out of this iteration's inputs.
    FlowTypes::StoreTypes stores;
    FlowTypes values(checker_, graph, entry, &stores, region_);
    values.CollectOperations(entry_);
    bool needsChecking = false;
    for (auto point : values.points_) {
        auto const &node = graph.Nodes()[point];
        auto *written = node.WrittenVariable();
        if (node.operation == FlowOperation::WRITE && variables.count(written) != 0 &&
            values.TypeInputAt(point) != written) {
            needsChecking = true;
            break;
        }
    }
    if (needsChecking) {
        Records const *parent = nullptr;
        for (auto *outer = previous_; outer != nullptr; outer = outer->previous_) {
            if (outer->flow_ == flow_ && !outer->checked_.empty() && ir::IsInSubtree(&region_, &outer->region_)) {
                parent = &outer->checked_;
                break;
            }
        }
        Preparation preparation(checker_, region_, graph, entry, entry_, values, stores, checked_, parent);
        preparation.CheckStores(variables);
        for (auto const &[source, effect] : checked_) {
            (void)source;
            for (auto const &store : effect.captures) {
                RecordStore(store.source, store.binding, store.type);
            }
        }
    }
    FlowFacts::Types covers;
    for (auto *variable : variables) {
        covers.emplace(variable, values.At(entry, variable));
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
    return flow_ == &checker_->Analyzer().State() && function_ != nullptr && store.has_value() &&
           HasLocalStorage(store->second) && store->second->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) &&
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
    auto &state = checker_->Analyzer().State();
    ES2PANDA_ASSERT(&state == flow_);
    auto [entry, inserted] = state.stores_.emplace(source, stored);
    if (!inserted && entry->second != stored) {
        // A loop's prepared visit and its enclosing region can supply different
        // covers for one store. Capture checking needs to account for both.
        entry->second = CreateUnionType(checker_, {const_cast<Type *>(entry->second), const_cast<Type *>(stored)});
    }
}

Type *CheckedOperations::StoredType(ir::AstNode const *source) const
{
    auto *function = util::Helpers::GetContainingFunction(source);
    for (auto *owner = this; owner != nullptr; owner = owner->previous_) {
        if (owner->function_ != function) {
            continue;
        }
        auto const &stores = owner->flow_->stores_;
        auto stored = stores.find(source);
        if (stored != stores.end()) {
            return const_cast<Type *>(stored->second);
        }
        if (IsFunctionBody(owner->region_)) {
            break;
        }
    }
    return nullptr;
}

bool CheckedOperations::StorePreservesType(ControlFlowGraph const &graph, ir::AstNode const *source,
                                           Type const *type) const
{
    if (auto *stored = StoredType(source); stored != nullptr) {
        return checker_->Relation()->IsSubtypeOf(stored, type);
    }
    // An absent graph point is unmodelled, not unreachable. In particular a
    // class initializer or another function's write cannot be checked by
    // borrowing only this function's flow facts and lexical scope.
    bool modelled = false;
    for (auto point : graph.PointsFor(source)) {
        if (graph.Nodes()[point].WrittenVariable() != nullptr) {
            modelled = true;
            if (graph.IsReachable(point)) {
                return false;
            }
        }
    }
    return modelled;
}

template <class Visit>
static bool VisitBindingStores(ir::ScriptFunction const *function, varbinder::Variable const *variable, Visit visit)
{
    // Include nested bodies because they can write a captured local in the
    // declaring activation. An unresolved write cannot certify preservation.
    return !function->IsAnyChild([&](ir::AstNode const *node) {
        if (node->IsVariableDeclarator() && node->AsVariableDeclarator()->Id()->IsIdentifier() &&
            node->AsVariableDeclarator()->Id()->AsIdentifier()->Variable() == variable) {
            return !visit(node);
        }
        if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier())) {
            auto *written = node->AsIdentifier()->Variable();
            return written == nullptr || (written == variable && !visit(node));
        }
        return false;
    });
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
    auto const &graph = BoundGraph();
    (void)Prepare(graph, graph.Entry(), {variable});
    bool initialized = false;
    // Initialization is a store too. An async initializer can resume after
    // its parent publishes a Promise into the captured binding.
    bool const preserves = VisitBindingStores(declaringFunction, variable, [&](auto *source) {
        initialized |= source->IsVariableDeclarator();
        return StorePreservesType(graph, source, type);
    });
    return initialized && preserves;
}

bool CheckedOperations::AllWritesPreserveType(Checker *checker, varbinder::Variable const *variable, Type const *type)
{
    auto const *flow = &checker->Analyzer().State();
    if (checker->Analyzer().IsCheckingUnreachable()) {
        return false;
    }
    for (auto *owner = checker->Analyzer().checkedOperations_; owner != nullptr; owner = owner->previous_) {
        if (owner->preserving_.count(variable) != 0) {
            return false;
        }
    }
    for (auto *owner = checker->Analyzer().checkedOperations_; owner != nullptr; owner = owner->previous_) {
        if (owner->flow_ == flow && owner->function_ != nullptr && IsFunctionBody(owner->region_)) {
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
    for (auto point : graph.PointsFor(store)) {
        auto operation = nodes[point].operation;
        if (operation == FlowOperation::WRITE || operation == FlowOperation::DEFAULT_INITIALIZATION) {
            stores.insert(point);
        }
    }
    if (stores.empty()) {
        return false;
    }
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        auto const &node = nodes[point];
        if ((node.operation == FlowOperation::FUNCTION || node.operation == FlowOperation::CLASS) &&
            ir::IsInSubtree(function, node.source) && graph.IsReachable(point)) {
            captures.push_back(point);
        }
    }
    if (captures.empty()) {
        return false;
    }
    auto const &predecessors = graph.Predecessors();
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

ControlFlowGraph const &CheckedOperations::BoundGraph()
{
    auto *graphs = checker_->Analyzer().bodyGraphs_;
    if (graphs != nullptr && IsFunctionBody(region_)) {
        return graphs->Bound(&region_);
    }
    if (boundGraph_ == nullptr) {
        boundGraph_ = std::make_unique<ControlFlowGraph const>(&region_);
    }
    return *boundGraph_;
}

ControlFlowGraph const *CheckedOperations::CurrentBodyGraph(Checker *checker, ir::ScriptFunction const *function)
{
    auto &analyzer = checker->Analyzer();
    auto *frame = FunctionFrame(checker, function);
    auto *graphs = analyzer.bodyGraphs_;
    if (frame == nullptr || frame->flow_ != &analyzer.State() ||
        (graphs != nullptr && graphs->IsInvalidated(&frame->region_))) {
        return nullptr;
    }
    return &frame->BoundGraph();
}

FlowTransfer CheckedOperations::TransferExpression(Checker *checker, ir::Expression const *expression, FlowFacts entry,
                                                   ir::Expression const *operand)
{
    auto const *graph = CurrentBodyGraph(checker, util::Helpers::GetContainingFunction(expression));
    std::optional<ControlFlowGraph> detached;
    auto evaluation = graph != nullptr ? graph->EvaluationOf(expression) : std::nullopt;
    auto alternative = graph != nullptr && operand != nullptr ? graph->EvaluationOf(operand) : std::nullopt;
    if (!evaluation.has_value() || (operand != nullptr && !alternative.has_value())) {
        // LEGACY standalone lowering checks and source rewrites can require
        // a graph of the expression in its current form.
        graph = &detached.emplace(expression);
        evaluation = graph->EvaluationOf(expression);
        alternative = operand != nullptr ? graph->EvaluationOf(operand) : std::nullopt;
    }
    ES2PANDA_ASSERT(evaluation.has_value());
    ES2PANDA_ASSERT(operand == nullptr || alternative.has_value());
    std::vector<FlowPoint> exits {alternative.has_value() ? alternative->entry : evaluation->exit};
    if (!alternative.has_value() && evaluation->otherExit.has_value()) {
        exits.push_back(*evaluation->otherExit);
    }
    auto *scope = expression;
    if (operand != nullptr) {
        // The operand entry can only be reached through the selecting test.
        scope = expression->IsConditionalExpression() ? expression->AsConditionalExpression()->Test()
                                                      : expression->AsBinaryExpression()->Left();
    }
    return FlowTypes::Transfer(checker, *graph, evaluation->entry, *scope, std::move(exits), std::move(entry));
}

CheckedOperations *CheckedOperations::FunctionFrame(Checker *checker, ir::ScriptFunction const *function)
{
    for (auto *frame = checker->Analyzer().checkedOperations_; frame != nullptr; frame = frame->previous_) {
        if (frame->function_ == function && IsFunctionBody(frame->region_)) {
            return frame;
        }
    }
    return nullptr;
}

ControlFlowGraph const *CheckedOperations::BoundBody(Checker *checker, ir::ScriptFunction const *function)
{
    if (function == nullptr || !function->HasBody()) {
        return nullptr;
    }
    if (auto *graphs = checker->Analyzer().bodyGraphs_; graphs != nullptr) {
        auto *body = function->Body();
        return graphs->IsInvalidated(body) ? nullptr : &graphs->Bound(body);
    }
    auto *frame = FunctionFrame(checker, function);
    return frame != nullptr ? &frame->BoundGraph() : nullptr;
}

static bool WritesBinding(ir::AstNode const *node, varbinder::Variable const *variable)
{
    return variable != nullptr && node->IsAnyChild([&](auto *child) {
        return child->IsIdentifier() && child->AsIdentifier()->Variable() == variable &&
               ir::IsBindingWrite(child->AsIdentifier());
    });
}

CheckedOperations *CheckedOperations::ReadFrame(Checker *checker, ir::Identifier const *read)
{
    auto *variable = read->Variable();
    if (!CanRefineVariable(variable) || variable->TsType() == nullptr || variable->Declaration()->Node() == nullptr) {
        return nullptr;
    }
    auto *function = util::Helpers::GetContainingFunction(read);
    if (function == nullptr || util::Helpers::GetContainingFunction(variable->Declaration()->Node()) != function) {
        return nullptr;
    }
    return FunctionFrame(checker, function);
}

bool CheckedOperations::IsReadGuardedBy(Checker *checker, ir::Identifier const *read, ConditionObservation const &guard)
{
    auto *variable = read->Variable();
    auto *frame = ReadFrame(checker, read);
    return frame != nullptr && !WritesBinding(guard.expression, variable) &&
           frame->BoundGraph().IsReadGuardedBy(read, variable, guard.expression, guard.value);
}

std::vector<CheckedOperations::StoredValue> CheckedOperations::ReachingValues(
    Checker *checker, ir::Identifier const *read, varbinder::Variable const *preserved,
    ControlFlowGraph::BranchFilter const &possible)
{
    auto *frame = ReadFrame(checker, read);
    if (frame == nullptr) {
        return {};
    }
    auto *variable = read->Variable();
    auto const &graph = frame->BoundGraph();
    auto stores = graph.ReachingStores(read, variable, preserved, possible);
    // Guarded alternatives are needed only at a merge. Facts about a
    // replaceable input have a shorter lifetime, proved separately at its read.
    bool guarded = preserved == nullptr && stores.size() > 1;
    if (guarded && frame->guards_ == nullptr) {
        frame->guards_ = std::make_unique<FlowConditions>(checker, graph, graph.Entry());
    }
    std::vector<StoredValue> values;
    for (auto point : stores) {
        std::vector<ConditionObservation> guards;
        if (guarded) {
            for (auto *guard : frame->guards_->CommonAt({point})) {
                guards.push_back({guard->expression, guard->value});
            }
            if (possible && std::any_of(guards.begin(), guards.end(),
                                        [&](auto const &guard) { return !possible(guard.expression, guard.value); })) {
                continue;
            }
        }
        auto *store = graph.Nodes()[point].source;
        ir::Expression const *value = nullptr;
        if (store->IsVariableDeclarator()) {
            value = store->AsVariableDeclarator()->Init();
        } else if (store->IsIdentifier() && store->Parent()->IsAssignmentExpression()) {
            auto *assignment = store->Parent()->AsAssignmentExpression();
            if (assignment->Left() == store && assignment->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
                value = assignment->Right();
            }
        }
        // Conversion can change truthiness (for example by rounding to zero).
        // A source predicate survives only a value-preserving store. Future or
        // untyped loop stores supply no evidence about the completed conversion.
        if (value == nullptr || value->TsType() == nullptr || WritesBinding(value, preserved) ||
            ContainsTypeError(value->TsType()) ||
            !checker->Relation()->IsSubtypeOf(checker->MaybeBoxType(value->TsType()),
                                              checker->MaybeBoxType(variable->TsType()))) {
            return {};
        }
        values.push_back({value, std::move(guards)});
    }
    return values;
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
    // same function cannot change those slots. The binder marks locals written
    // across a function or class boundary.
    if (declaringFunction == function && !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        return checker->GlobalNeverType();
    }
    std::vector<ir::AstNode const *> writes;
    std::vector<ir::AstNode const *> initializers;
    bool const known = VisitBindingStores(declaringFunction, variable, [&](auto *source) {
        (source->IsVariableDeclarator() ? initializers : writes).push_back(source);
        return true;
    });
    if (!known) {
        return declared;
    }
    // A lexical binding that is never assigned after initialization cannot be
    // replaced. Repeated declarations in a loop create independent captures.
    if (writes.empty() && !declaration->IsVarDecl()) {
        return checker->GlobalNeverType();
    }
    auto *owner = checker->Analyzer().checkedOperations_;
    auto *graph = BoundBody(checker, declaringFunction);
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
        auto *writeGraph = writer == declaringFunction ? graph : BoundBody(checker, writer);
        if (writeGraph != nullptr) {
            for (auto point : writeGraph->PointsFor(source)) {
                auto const &node = writeGraph->Nodes()[point];
                if (node.WrittenVariable() == variable && node.operation != FlowOperation::DECLARATION) {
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

FunctionExits CheckedOperations::Exits(ir::ScriptFunction *function)
{
    FunctionExits exits;
    if (function->ReturnTypeAnnotation() != nullptr || function->IsConstructor() || function->IsStaticBlock() ||
        (!function->HasReturnStatement() && (!function->IsArrow() || !function->HasThrowStatement()))) {
        return exits;
    }

    auto *graphs = checker_->Analyzer().bodyGraphs_;
    std::optional<ControlFlowGraph> rewritten;
    auto const *graph = graphs != nullptr && graphs->IsInvalidated(function->Body())
                            ? &rewritten.emplace(function->Body())
                            : &BoundGraph();
    auto reachable = graph->CheckedReachability(checker_, function->Body());
    exits.canFallThrough = reachable[graph->NormalExit()];
    for (FlowPoint point = 0; point < graph->Nodes().size(); ++point) {
        auto const &node = graph->Nodes()[point];
        if (node.operation != FlowOperation::RETURN_EXIT || !reachable[point]) {
            continue;
        }
        auto *statement = const_cast<ir::ReturnStatement *>(node.source->AsReturnStatement());
        if (statement->ReturnType() != nullptr &&
            (statement->Argument() == nullptr || statement->Argument()->TsType() != nullptr)) {
            exits.returns.push_back(statement);
        }
    }
    // The graph is built backwards. Keep result types in source order.
    std::stable_sort(exits.returns.begin(), exits.returns.end(),
                     [](auto *left, auto *right) { return left->Start().index < right->Start().index; });
    return exits;
}

FunctionExits CheckFunctionBody(Checker *checker, ir::ScriptFunction *function)
{
    ES2PANDA_ASSERT(function->HasBody());
    CheckedOperations operations(checker, *function->Body());
    checker->Analyzer().CheckNode(function->Body());
    return operations.Exits(function);
}

std::optional<Type *> CheckedOperations::Replay(ir::AstNode *node) const
{
    auto found = checked_.find(node);
    bool const ownsFlow = flow_ == &checker_->Analyzer().State();
    if (!ownsFlow || found == checked_.end()) {
        // A body attempt owns its entire source visit. It must not fall back
        // to an older attempt of this same function after a contextual retry.
        if (ownsFlow && IsFunctionBody(region_)) {
            return std::nullopt;
        }
        return previous_ != nullptr ? previous_->Replay(node) : std::nullopt;
    }
    auto const &effect = found->second;
    auto &state = checker_->Analyzer().State();
    if (effect.continues) {
        state.ApplyTransfer(effect.Transfer(checker_, node, state.SaveFlowFacts()));
    } else {
        state.EndPath();
    }
    return effect.type;
}

}  // namespace ark::es2panda::checker
