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
#include "checker/flowState.h"
#include "checker/flowTypes.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/loopStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/tryStatement.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static void CollectWrites(ir::AstNode const *node, AssignedVariables &variables, bool &hasAwait)
{
    if (node == nullptr) {
        return;
    }
    if (node->IsAwaitExpression()) {
        hasAwait = true;
    } else if (node->IsIdentifier() && ir::IsBindingWrite(node->AsIdentifier()) && node->Variable() != nullptr) {
        variables.insert(node->Variable());
    }
    node->Iterate([&](ir::AstNode *child) { CollectWrites(child, variables, hasAwait); });
}

AssignedVariables FlowState::GetReassignedVariablesInNode(const ir::AstNode *node) const
{
    AssignedVariables variables;
    bool hasAwait = false;
    CollectWrites(node, variables, hasAwait);
    if (!hasAwait) {
        return variables;
    }
    // LEGACY summary: explicit writes in nested bodies are included too. The
    // structured condition computers still consume this conservative
    // inventory rather than a shared execution state. Suspension must be in
    // that inventory, otherwise they can resurrect a pre-suspension guard.
    auto *root = node->IsScriptFunction() ? node->AsScriptFunction()->Body() : node;
    auto *function = root != nullptr ? util::Helpers::GetContainingFunction(root) : nullptr;
    auto *body = function != nullptr ? CheckedOperations::BoundBody(parent_, function) : nullptr;
    std::optional<ControlFlowGraph> region;
    auto *graph = body;
    if (graph == nullptr || root != function->Body()) {
        region.emplace(root);
        graph = &*region;
    }
    bool suspended = false;
    for (FlowPoint point = 0; point < graph->Nodes().size(); ++point) {
        if (graph->Nodes()[point].operation == FlowOperation::SUSPEND && graph->IsReachable(point)) {
            suspended = true;
            break;
        }
    }
    if (suspended) {
        AssignedVariables candidates;
        for (auto const &[variable, type] : smartCasts_) {
            (void)type;
            candidates.insert(variable);
        }
        if (function != nullptr && function->HasBody()) {
            std::optional<ControlFlowGraph> detachedBody;
            if (body == nullptr) {
                if (root == function->Body()) {
                    body = graph;
                } else {
                    detachedBody.emplace(function->Body());
                    body = &*detachedBody;
                }
            }
            for (auto const &point : body->Nodes()) {
                if (point.operation == FlowOperation::READ && point.source->IsIdentifier()) {
                    candidates.insert(point.source->AsIdentifier()->Variable());
                }
            }
        }
        for (auto *variable : candidates) {
            if (HasLocalStorage(variable) && variable->TsType() != nullptr &&
                !parent_->Relation()->IsSubtypeOf(
                    CheckedOperations::ExternalReplacementType(parent_, variable, function),
                    parent_->GlobalNeverType())) {
                variables.insert(variable);
            }
        }
    }
    return variables;
}

FlowState::FlowState(Checker *checker) : parent_(checker), smartCasts_(parent_->Allocator()->Adapter()) {}

void FlowState::SetSmartCast(varbinder::Variable const *const variable, checker::Type *const smartType) noexcept
{
    // Immutable initialized copies denote the same value at this point.
    auto *binding = GetRefinementOrigin(*this, variable);
    if (CanRefineVariable(binding)) {
        smartCasts_.insert_or_assign(binding, smartType);
    }
}

void FlowState::RefineByPredicate(varbinder::Variable const *variable, Type *type)
{
    ES2PANDA_ASSERT(variable != nullptr);
    if (type == nullptr) {
        return;
    }
    auto *binding = GetRefinementOrigin(*this, variable);
    if (!HasLocalStorage(binding)) {
        return;
    }
    if (binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED) &&
        !CheckedOperations::AllWritesPreserveType(parent_, binding, type)) {
        return;
    }
    // Facts retain immutable set expressions. Normalization belongs to a read;
    // recording membership need not prove a distinct normal form first.
    if (binding->TsType() == type) {
        smartCasts_.erase(binding);
    } else {
        smartCasts_.insert_or_assign(binding, type);
    }
}

FlowFacts FlowState::SaveFlowFacts() const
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
    facts.reachable = normalPathReachable_;
    return facts;
}

void FlowState::RestoreFlowFacts(FlowFacts const &other)
{
    normalPathReachable_ = other.reachable;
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

void FlowState::JoinFlowFacts(FlowFacts const &other)
{
    aliases_ = CommonAliases(aliases_, other.aliases);
    conditions_.erase(std::remove_if(conditions_.begin(), conditions_.end(),
                                     [&](auto const &condition) {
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
        if (it->second != candidate->second) {
            auto *joined = CreateUnionType(parent_, {it->second, candidate->second});
            if (it->first->TsType() == joined) {
                it = smartCasts_.erase(it);
                continue;
            }
            it->second = joined;
        }
        ++it;
    }
}

checker::Type *FlowState::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = smartCasts_.find(GetRefinementOrigin(*this, variable));
    return it == smartCasts_.end() ? nullptr : it->second;
}

void FlowState::RecordJump(ir::BreakStatement const *statement)
{
    RecordJump(statement, statement->Target());
}

void FlowState::RecordJump(ir::ContinueStatement const *statement)
{
    RecordJump(statement, statement->Target());
}

void FlowState::RecordJump(ir::Statement const *statement, ir::AstNode const *target)
{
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
    EndPath();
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
    facts.conditions.erase(std::remove_if(facts.conditions.begin(), facts.conditions.end(),
                                          [&](auto const &condition) {
                                              for (auto *node = static_cast<ir::AstNode const *>(condition.expression);
                                                   node != nullptr; node = node->Parent()) {
                                                  if (exitedOwners.count(node) != 0) {
                                                      return true;
                                                  }
                                              }
                                              return false;
                                          }),
                           facts.conditions.end());
    facts.types.erase(std::remove_if(facts.types.begin(), facts.types.end(),
                                     [&](auto const &fact) {
                                         auto *scope = fact.first->GetScope();
                                         return scope != nullptr && scope->Node() != nullptr &&
                                                exitedOwners.count(scope->Node()) != 0;
                                     }),
                      facts.types.end());
}

bool FlowState::JoinJumps(ir::Statement const *target, bool isContinue, std::optional<FlowFacts> normal)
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
    RestoreFlowFacts(normal.value_or(FlowFacts::Unreachable()));
    return normal.has_value();
}

bool FlowState::JoinBreaks(ir::Statement const *target, std::optional<FlowFacts> normal)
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

bool FlowState::JoinContinues(ir::LoopStatement const *target, std::optional<FlowFacts> normal)
{
    return JoinJumps(target, true, std::move(normal));
}

void FlowState::RecordReturn(ir::ReturnStatement *statement)
{
    returnStatements_.push_back(statement);
}

void FlowState::DiscardReturnsOverriddenByFinally(ir::TryStatement const *statement)
{
    returnStatements_.erase(std::remove_if(returnStatements_.begin(), returnStatements_.end(),
                                           [statement](auto *result) {
                                               for (auto *child = static_cast<ir::AstNode const *>(result);
                                                    child != nullptr; child = child->Parent()) {
                                                   if (child->Parent() == statement) {
                                                       return child != statement->FinallyBlock();
                                                   }
                                               }
                                               return false;
                                           }),
                            returnStatements_.end());
}

FlowFacts FlowState::TransferFinalizerFacts(ControlFlowGraph const &graph, FlowFacts input, FlowFacts const &output)
{
    auto known = GetKnownBranchValues(parent_, graph, input);
    auto possible = [&known](ir::Expression const *expression, bool value) {
        auto found = known.find(expression);
        return found == known.end() || found->second == value;
    };
    auto facts = FlowTypes::Transfer(parent_, graph, graph.Entry(), graph.NormalExit(), std::move(input), possible);
    if (!facts.reachable) {
        return facts;
    }
    RestoreFlowFacts(facts);
    // LEGACY: the source checker still owns saved predicates and successful
    // assertion refinements. Its merged output is a postcondition for all
    // completing paths. Keep it alongside each path's graph transfer until
    // the checked graph owns these facts too.
    for (auto const &condition : output.conditions) {
        if (std::find(conditions_.begin(), conditions_.end(), condition) == conditions_.end()) {
            conditions_.push_back(condition);
        }
    }
    for (auto [variable, type] : output.types) {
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
        SetSmartCast(variable, type);
    }
    return SaveFlowFacts();
}

void FlowState::CompleteFinally(ir::TryStatement const *statement, std::optional<FlowFacts> normal,
                                FlowFacts const &output)
{
    auto *body = statement->FinallyBlock();
    std::optional<ControlFlowGraph> graph;
    auto transfer = [&](FlowFacts input) {
        if (!graph.has_value()) {
            graph.emplace(parent_, body);
        }
        auto facts = TransferFinalizerFacts(*graph, std::move(input), output);
        auto *scope = body->Scope();
        if (scope != nullptr) {
            auto local = [scope](auto const &fact) {
                for (auto *owner = fact.first->GetScope(); owner != nullptr; owner = owner->Parent()) {
                    if (owner == scope) {
                        return true;
                    }
                }
                return false;
            };
            facts.types.erase(std::remove_if(facts.types.begin(), facts.types.end(), local), facts.types.end());
        }
        return facts;
    };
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
        if (!output.reachable) {
            return true;
        }
        edge.facts = transfer(std::move(edge.facts));
        return !edge.facts.reachable;
    });
    jumps_.erase(retained, jumps_.end());
    // LEGACY: return inference still records source statements. A conditional
    // finalizer can override only some returns, but a single merged output only
    // proves that every incoming return is overridden when it cannot complete.
    // The post-check reachability graph also lacks the pending branch facts.
    // A finalizer that returns on precisely the break path can still leave a
    // false missing-return diagnostic after the enclosing loop.
    if (!output.reachable) {
        DiscardReturnsOverriddenByFinally(statement);
    }
    if (normal.has_value() && output.reachable) {
        RestoreFlowFacts(transfer(std::move(*normal)));
    } else {
        ClearFlowFacts();
        EndPath();
    }
}
}  // namespace ark::es2panda::checker
