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
#include "checker/checkerContext.h"
#include "checker/conditionFacts.h"
#include "checker/controlFlow.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/loopStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

template <typename Callback>
static void VisitBindingWrites(ir::AstNode const *node, Callback const &visit)
{
    if (node == nullptr) {
        return;
    }
    if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier()) && node->Variable() != nullptr) {
        visit(node->AsIdentifier());
    }
    node->Iterate([&](ir::AstNode *child) { VisitBindingWrites(child, visit); });
}

static void CollectAssignments(ir::AstNode const *node, AssignedVariables &variables)
{
    VisitBindingWrites(node, [&](ir::Identifier const *identifier) { variables.insert(identifier->Variable()); });
}

AssignedVariables CheckerContext::GetReassignedVariablesInNode(const ir::AstNode *node) const
{
    AssignedVariables variables;
    CollectAssignments(node, variables);
    return variables;
}

CheckerContext::CheckerContext(Checker *checker, CheckerStatus newStatus, ObjectType const *containingClass,
                               Signature const *containingSignature)
    : parent_(checker),
      status_(newStatus),
      capturedVars_(parent_->Allocator()->Adapter()),
      smartCasts_(parent_->Allocator()->Adapter()),
      containingClass_(containingClass),
      containingFunction_(containingSignature != nullptr ? containingSignature->Function() : nullptr)
{
}

Signature const *CheckerContext::ContainingSignature() const noexcept
{
    // Control-flow snapshots retain the function identity, not an obsolete
    // signature version from before return inference advanced.
    return containingFunction_ != nullptr ? containingFunction_->Signature() : nullptr;
}

void CheckerContext::SetContainingSignature(Signature const *signature) noexcept
{
    containingFunction_ = signature != nullptr ? signature->Function() : nullptr;
}

void CheckerContext::SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    // Immutable initialized copies denote the same value at this point.
    auto *binding = GetRefinementOrigin(*this, variable);
    auto *scope = binding->GetScope();
    bool global = scope != nullptr &&
                  (scope->IsGlobalScope() || (scope->Parent() != nullptr && scope->Parent()->IsGlobalScope()));
    if (!global && !binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        smartCasts_.insert_or_assign(binding, smartType);
    }
}

FlowFacts CheckerContext::SaveFlowFacts() const
{
    FlowFacts facts {};

    if (!smartCasts_.empty()) {
        facts.types.reserve(smartCasts_.size());

        for (auto const [variable, type] : smartCasts_) {
            facts.types.emplace_back(variable, type);
        }
    }

    facts.conditions = conditions_;
    facts.aliases = aliases_;
    return facts;
}

void CheckerContext::RestoreFlowFacts(FlowFacts const &other)
{
    conditions_ = other.conditions;
    aliases_ = other.aliases;
    if (other.types.empty()) {
        smartCasts_.clear();
        return;
    }
    std::unordered_map<varbinder::Variable const *, checker::Type *> restored;
    restored.reserve(other.types.size());
    // Preserve the first value if a snapshot contains a repeated variable.
    for (auto [variable, type] : other.types) {
        restored.emplace(variable, type);
    }

    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        if (auto saved = restored.find(it->first); saved != restored.end()) {
            it->second = saved->second;
            restored.erase(saved);
            ++it;
        } else {
            it = smartCasts_.erase(it);
        }
    }
    smartCasts_.insert(restored.begin(), restored.end());
}

static ConditionAlias const *CommonAliases(ConditionAlias const *left, ConditionAlias const *right)
{
    while (left != right) {
        if (left != nullptr && (right == nullptr || left->depth >= right->depth)) {
            left = left->previous;
        } else {
            right = right->previous;
        }
    }
    return left;
}

void CheckerContext::JoinFlowFacts(FlowFacts const &other)
{
    aliases_ = CommonAliases(aliases_, other.aliases);
    conditions_.erase(std::remove_if(conditions_.begin(), conditions_.end(), [&](auto const &condition) {
                          return std::find(other.conditions.begin(), other.conditions.end(),
                                           condition) == other.conditions.end();
                      }),
                      conditions_.end());
    std::unordered_map<varbinder::Variable const *, Type *> incoming;
    incoming.reserve(other.types.size());
    for (auto const &[variable, type] : other.types) {
        incoming.emplace(variable, type);
    }
    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        auto candidate = incoming.find(it->first);
        if (candidate == incoming.end()) {
            it = smartCasts_.erase(it);
            continue;
        }
        ES2PANDA_ASSERT(it->second != nullptr && candidate->second != nullptr);
        if (!parent_->Relation()->IsIdenticalTo(it->second, candidate->second)) {
            auto *joined = parent_->GetNormalizedType(CreateUnionType(parent_, {it->second, candidate->second}));
            if (parent_->Relation()->IsIdenticalTo(it->first->TsType(), joined)) {
                it = smartCasts_.erase(it);
                continue;
            }
            it->second = joined;
        }
        ++it;
    }
}

static varbinder::Variable const *WrittenBinding(ControlFlowGraph::Node const &node)
{
    if (node.operation != FlowOperation::WRITE && node.operation != FlowOperation::DECLARATION) {
        return nullptr;
    }
    if (node.source->IsIdentifier()) {
        return node.source->AsIdentifier()->Variable();
    }
    if (node.source->IsVariableDeclarator() && node.source->AsVariableDeclarator()->Id()->IsIdentifier()) {
        return node.source->AsVariableDeclarator()->Id()->AsIdentifier()->Variable();
    }
    return nullptr;
}

static bool IsLocalCopyBinding(varbinder::Variable const *variable)
{
    auto *declaration = variable == nullptr ? nullptr : variable->Declaration();
    return declaration != nullptr &&
           (declaration->IsParameterDecl() || variable->HasFlag(varbinder::VariableFlags::LOCAL)) &&
           !declaration->IsMethodDecl() && !declaration->IsFunctionDecl() &&
           !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED);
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
    if (assignment->OperatorType() != lexer::TokenType::PUNCTUATOR_SUBSTITUTION ||
        assignment->Left() != node.source || !assignment->Right()->IsIdentifier()) {
        return nullptr;
    }
    auto *source = assignment->Right()->AsIdentifier()->Variable();
    // Identical storage types rule out assignment conversions and changes of
    // readonly access. This copies a type cover, not a runtime value identity.
    // Subtype-preserving copies between different storage types require the
    // assignment qualification transfer before this domain can retain them.
    return IsLocalCopyBinding(target) && IsLocalCopyBinding(source) && target->TsType() != nullptr &&
                   source->TsType() != nullptr && checker->Relation()->IsIdenticalTo(target->TsType(), source->TsType())
               ? source
               : nullptr;
}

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

namespace {
// Finite backward value flow through the bound execution graph. A query visits
// (program point, binding) pairs, following copies and type-preserving updates
// until it reaches an entry value or an opaque store. Repeated definition sites
// establish no identity between values from different iterations.
class LoopHeaderTypes final {
public:
    LoopHeaderTypes(Checker *checker, CheckerContext const &entry, ir::LoopStatement const &loop)
        : checker_(checker), entry_(entry), graph_(&loop), header_(FindLoopHeader(graph_, loop)),
          predecessors_(graph_.Nodes().size()), reachable_(graph_.Nodes().size()), typeInputs_(graph_.Nodes().size())
    {
        auto const &nodes = graph_.Nodes();
        for (FlowPoint point = 0; point < nodes.size(); ++point) {
            typeInputs_[point] = StoreTypeInput(checker, nodes[point]);
            for (auto next : nodes[point].successors) {
                predecessors_[next].push_back(point);
            }
        }
        std::vector<FlowPoint> work {header_};
        reachable_[header_] = true;
        while (!work.empty()) {
            auto point = work.back();
            work.pop_back();
            if (auto *written = WrittenBinding(nodes[point]); written != nullptr && typeInputs_[point] != written) {
                needsQuery_.insert(written);
            }
            for (auto next : nodes[point].successors) {
                if (!reachable_[next]) {
                    reachable_[next] = true;
                    work.push_back(next);
                }
            }
        }
    }

    Type *TypeFor(varbinder::Variable const *variable) const
    {
        ES2PANDA_ASSERT(variable->TsType() != nullptr);
        // Updates and self-copies retain the input cover. A loop with only
        // those stores needs no separate graph walk for each numeric binding.
        if (needsQuery_.find(variable) == needsQuery_.end()) {
            auto *input = entry_.GetSmartCast(variable);
            return input != nullptr ? input : variable->TsType();
        }
        auto const &nodes = graph_.Nodes();
        std::unordered_map<varbinder::Variable const *, std::vector<bool>> visited;
        std::vector<std::pair<FlowPoint, varbinder::Variable const *>> work {{header_, variable}};
        std::vector<Type *> origins;
        while (!work.empty()) {
            auto [point, binding] = work.back();
            work.pop_back();
            auto [found, inserted] = visited.try_emplace(binding, nodes.size(), false);
            (void)inserted;
            if (found->second[point]) {
                continue;
            }
            found->second[point] = true;
            if (point == header_) {
                auto *input = entry_.GetSmartCast(binding);
                origins.push_back(input != nullptr ? input : binding->TsType());
            }
            for (auto predecessor : predecessors_[point]) {
                if (!reachable_[predecessor]) {
                    continue;
                }
                if (WrittenBinding(nodes[predecessor]) == binding) {
                    if (auto *source = typeInputs_[predecessor]; source != nullptr) {
                        work.emplace_back(predecessor, source);
                    } else {
                        // LEGACY precision boundary: an opaque successful store
                        // still contributes its declared storage cover. Querying
                        // its checked result requires an operation-checking and
                        // flow-effect owner; do not estimate unchecked RHS types
                        // or publish optimistic expression metadata here.
                        return variable->TsType();
                    }
                } else {
                    work.emplace_back(predecessor, binding);
                }
            }
        }
        ES2PANDA_ASSERT(!origins.empty());
        return CreateUnionType(checker_, std::move(origins));
    }

private:
    Checker *const checker_;
    CheckerContext const &entry_;
    ControlFlowGraph const graph_;
    FlowPoint const header_;
    std::vector<std::vector<FlowPoint>> predecessors_;
    std::vector<bool> reachable_;
    std::vector<varbinder::Variable const *> typeInputs_;
    std::unordered_set<varbinder::Variable const *> needsQuery_;
};
}  // namespace

void CheckerContext::InvalidateSmartCastsForLoopHeader(const ir::LoopStatement &loop) noexcept
{
    if (smartCasts_.empty()) {
        return;
    }
    LoopHeaderTypes values(parent_, *this, loop);
    std::vector<std::pair<varbinder::Variable const *, Type *>> covers;
    covers.reserve(smartCasts_.size());
    // All queries see the same entry. Updating facts while querying another
    // binding would make a copy cycle depend on unordered-map iteration order.
    for (auto const &[variable, type] : smartCasts_) {
        (void)type;
        covers.emplace_back(variable, values.TypeFor(variable));
    }
    for (auto const &[variable, type] : covers) {
        if (parent_->Relation()->IsIdenticalTo(type, variable->TsType())) {
            smartCasts_.erase(variable);
        } else {
            smartCasts_.insert_or_assign(variable, type);
        }
    }
}

checker::Type *CheckerContext::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = smartCasts_.find(GetRefinementOrigin(*this, variable));
    return it == smartCasts_.end() ? nullptr : it->second;
}

void CheckerContext::RecordJump(ir::BreakStatement const *statement)
{
    RecordJump(statement, statement->Target(), CheckerStatus::MEET_BREAK);
}

void CheckerContext::RecordJump(ir::ContinueStatement const *statement)
{
    RecordJump(statement, statement->Target(), CheckerStatus::MEET_CONTINUE);
}

void CheckerContext::RecordJump(ir::Statement const *statement, ir::AstNode const *target, CheckerStatus completion)
{
    status_ |= completion;
    if (target == nullptr || !target->IsStatement()) {
        ES2PANDA_ASSERT(parent_->IsAnyError());
        return;
    }
    auto *ancestor = statement->Parent();
    while (ancestor != nullptr && ancestor != target) {
        ancestor = ancestor->Parent();
    }
    if (ancestor != target) {
        ES2PANDA_ASSERT(parent_->IsAnyError());
        return;
    }
    auto facts = SaveFlowFacts();
    // Crossed finally blocks transform this snapshot when their protected
    // region completes. A jump internal to a try never crosses its finalizer.
    jumps_.push_back({target->AsStatement(), statement, std::move(facts)});
    ClearFlowFacts();
}

static void RemoveExitedScopeFacts(ir::Statement const *jump, ir::Statement const *target, FlowFacts &facts)
{
    std::unordered_set<ir::AstNode const *> exitedOwners;
    auto *ancestor = jump->Parent();
    for (; ancestor != nullptr && ancestor != target; ancestor = ancestor->Parent()) {
        if (ancestor->IsScopeBearer()) {
            exitedOwners.insert(ancestor->Scope()->Node());
        }
    }
    ES2PANDA_ASSERT(ancestor == target);
    if (jump->IsBreakStatement() && target->IsScopeBearer()) {
        exitedOwners.insert(target->Scope()->Node());
    }
    // Scope exit occurs after crossed finalizers, which can still read and
    // establish facts about these locals. Prune at arrival, not at the jump.
    // A loop's declaration and execution scopes share one syntax owner; the
    // initializer's bindings belong to the former, not the AST's Scope().
    facts.conditions.erase(std::remove_if(facts.conditions.begin(), facts.conditions.end(), [&](auto const &condition) {
                               for (auto *node = static_cast<ir::AstNode const *>(condition.expression); node != nullptr;
                                    node = node->Parent()) {
                                   if (exitedOwners.count(node) != 0) {
                                       return true;
                                   }
                               }
                               return false;
                           }),
                           facts.conditions.end());
    facts.types.erase(std::remove_if(facts.types.begin(), facts.types.end(), [&](auto const &fact) {
                          auto *scope = fact.first->GetScope();
                          return scope != nullptr && scope->Node() != nullptr && exitedOwners.count(scope->Node()) != 0;
                      }),
                      facts.types.end());
}

bool CheckerContext::JoinJumps(ir::Statement const *target, bool isContinue, std::optional<FlowFacts> normal)
{
    auto retained = std::remove_if(jumps_.begin(), jumps_.end(), [&](JumpState &edge) {
        if (edge.target != target || edge.jump->IsContinueStatement() != isContinue) {
            return false;
        }
        RemoveExitedScopeFacts(edge.jump, target, edge.facts);
        if (normal.has_value()) {
            RestoreFlowFacts(*normal);
            JoinFlowFacts(edge.facts);
            normal = SaveFlowFacts();
        } else {
            normal = std::move(edge.facts);
        }
        return true;
    });
    jumps_.erase(retained, jumps_.end());
    RestoreFlowFacts(normal.value_or(FlowFacts {}));
    return normal.has_value();
}

bool CheckerContext::JoinBreaks(ir::Statement const *target, std::optional<FlowFacts> normal)
{
    bool const reachable = JoinJumps(target, false, std::move(normal));
    if (target->IsScopeBearer()) {
        for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
            auto *scope = it->first->GetScope();
            if (scope != nullptr && scope->Node() != nullptr && scope->Node() == target->Scope()->Node()) {
                it = smartCasts_.erase(it);
            } else {
                ++it;
            }
        }
    }
    return reachable;
}

bool CheckerContext::JoinContinues(ir::LoopStatement const *target, std::optional<FlowFacts> normal)
{
    return JoinJumps(target, true, std::move(normal));
}

void CheckerContext::RecordReturn(ir::ReturnStatement *statement)
{
    returnStatements_.push_back(statement);
}

void CheckerContext::DiscardReturnsOverriddenByFinally(ir::TryStatement const *statement)
{
    returnStatements_.erase(std::remove_if(returnStatements_.begin(), returnStatements_.end(),
                                  [statement](auto *result) {
                                      for (auto *child = static_cast<ir::AstNode const *>(result); child != nullptr;
                                           child = child->Parent()) {
                                          if (child->Parent() == statement) {
                                              return child != statement->FinallyBlock();
                                          }
                                      }
                                      return false;
                                  }),
                   returnStatements_.end());
}

// LEGACY: finalizer output is checked once against the conservative input cover
// assembled by the try visitor's syntactic write scan. Its normal postcondition
// is valid for every covered entry, including pending jumps. This transfers that
// postcondition; it neither computes exception-prefix states nor a loop fixed point.
FlowFacts CheckerContext::TransferFinalizerFacts(FlowFacts const &input, FlowFacts const &output,
                                                AssignedVariables const &written)
{
    RestoreFlowFacts(input);
    for (auto *variable : written) {
        RemoveSmartCast(variable);
    }
    for (auto const &condition : output.conditions) {
        if (std::find(conditions_.begin(), conditions_.end(), condition) == conditions_.end()) {
            conditions_.push_back(condition);
        }
    }
    for (auto [variable, type] : output.types) {
        if (written.count(variable) == 0) {
            auto *previous = GetSmartCast(variable);
            if (previous == nullptr) {
                previous = variable->TsType();
            }
            if (parent_->Relation()->IsSubtypeOf(previous, type)) {
                continue;
            }
            if (!parent_->Relation()->IsSubtypeOf(type, previous)) {
                // Internal scalar recovery facts have no reference intersection.
                if (previous->IsPrimitiveType() || type->IsPrimitiveType()) {
                    continue;
                }
                type = parent_->GetNormalizedType(CreateIntersectionType(parent_, {previous, type}));
            }
        }
        SetSmartCast(variable, type);
    }
    return SaveFlowFacts();
}

void CheckerContext::CompleteFinally(ir::TryStatement const *statement, std::optional<FlowFacts> normal,
                                     FlowFacts const &output, AssignedVariables const &written,
                                     CheckerStatus completion)
{
    auto crossesFinalizer = [statement](JumpState const &edge) {
        for (auto *child = static_cast<ir::AstNode const *>(edge.jump); child != nullptr && child != edge.target;
             child = child->Parent()) {
            if (child->Parent() == statement) {
                return child != statement->FinallyBlock();
            }
        }
        return false;
    };
    auto retained = std::remove_if(jumps_.begin(), jumps_.end(), [&](JumpState &edge) {
        if (!crossesFinalizer(edge)) {
            return false;
        }
        if (completion != CheckerStatus::NO_OPTS) {
            return true;
        }
        edge.facts = TransferFinalizerFacts(edge.facts, output, written);
        return false;
    });
    jumps_.erase(retained, jumps_.end());
    if (completion != CheckerStatus::NO_OPTS) {
        DiscardReturnsOverriddenByFinally(statement);
    }
    if (normal.has_value() && completion == CheckerStatus::NO_OPTS) {
        auto transferred = TransferFinalizerFacts(*normal, output, written);
        RestoreFlowFacts(transferred);
    } else {
        ClearFlowFacts();
    }
}
}  // namespace ark::es2panda::checker
