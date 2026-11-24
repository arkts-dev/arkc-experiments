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
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/loopStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/tryStatement.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>
#include <utility>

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
    // Just block captured and modified variables here instead of finding all their usage occurrences.
    auto *scope = variable->GetScope();
    bool global = scope != nullptr &&
                  (scope->IsGlobalScope() || (scope->Parent() != nullptr && scope->Parent()->IsGlobalScope()));
    if (!global && !variable->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        smartCasts_.insert_or_assign(variable, smartType);
    }
}

SmartCastArray CheckerContext::CloneSmartCasts(bool const clearData) noexcept
{
    SmartCastArray smartCasts {};

    if (!smartCasts_.empty()) {
        smartCasts.reserve(smartCasts_.size());

        for (auto const [variable, type] : smartCasts_) {
            smartCasts.emplace_back(variable, type);
        }
    }

    if (clearData) {
        ClearSmartCasts();
    }

    return smartCasts;
}

void CheckerContext::RestoreSmartCasts(SmartCastArray const &otherSmartCasts)
{
    if (otherSmartCasts.empty()) {
        smartCasts_.clear();
        return;
    }
    std::unordered_map<varbinder::Variable const *, checker::Type *> restored;
    restored.reserve(otherSmartCasts.size());
    // Preserve the first value if a snapshot contains a repeated variable.
    for (auto [variable, type] : otherSmartCasts) {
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

void CheckerContext::CombineSmartCasts(SmartCastArray const &otherSmartCasts)
{
    std::unordered_map<varbinder::Variable const *, Type *> incoming;
    incoming.reserve(otherSmartCasts.size());
    for (auto const &[variable, type] : otherSmartCasts) {
        incoming.emplace(variable, type);
    }
    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        auto other = incoming.find(it->first);
        if (other == incoming.end()) {
            it = smartCasts_.erase(it);
            continue;
        }
        ES2PANDA_ASSERT(it->second != nullptr && other->second != nullptr);
        if (!parent_->Relation()->IsIdenticalTo(it->second, other->second)) {
            auto *joined = parent_->GetNormalizedType(CreateUnionType(parent_, {it->second, other->second}));
            if (parent_->Relation()->IsIdenticalTo(it->first->TsType(), joined)) {
                it = smartCasts_.erase(it);
                continue;
            }
            it->second = joined;
        }
        ++it;
    }
}

void CheckerContext::InvalidateSmartCastsForLoopHeader(const ir::LoopStatement &loop) noexcept
{
    AssignedVariables changed;
    auto collectReplacements = [&](ir::AstNode const *node) {
        VisitBindingWrites(node, [&](ir::Identifier const *identifier) {
            auto *variable = identifier->Variable();
            auto *fact = GetSmartCast(variable);
            // A direct ++ or -- on a known numeric representation writes that
            // same representation. Every other write may replace the value.
            if (identifier->Parent()->IsUpdateExpression() && fact != nullptr &&
                (fact->IsBuiltinNumeric() || fact->IsBigIntType())) {
                return;
            }
            changed.insert(variable);
        });
    };
    if (loop.IsForUpdateStatement()) {
        auto *statement = loop.AsForUpdateStatement();
        collectReplacements(statement->Test());
        collectReplacements(statement->Body());
        collectReplacements(statement->Update());
    } else if (loop.IsForOfStatement()) {
        auto *statement = loop.AsForOfStatement();
        collectReplacements(statement->Left());
        collectReplacements(statement->Body());
    } else {
        // while/do repeat both body and condition. A for initializer and a
        // for-of RHS execute once, outside the backedge.
        collectReplacements(&loop);
    }
    for (auto *variable : changed) {
        smartCasts_.erase(variable);
    }
}

checker::Type *CheckerContext::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = smartCasts_.find(variable);
    return it == smartCasts_.end() ? nullptr : it->second;
}

void CheckerContext::RecordJump(ir::BreakStatement const *statement)
{
    RecordJump(statement, statement->Target(), CheckerStatus::MEET_BREAK);
}

void CheckerContext::RecordJump(ir::ContinueStatement const *statement)
{
    auto *target = statement->Target();
    if (target != nullptr && target->IsLabelledStatement()) {
        target = target->AsLabelledStatement()->Body();
    }
    RecordJump(statement, target, CheckerStatus::MEET_CONTINUE);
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
    auto facts = CloneSmartCasts();
    // Crossed finally blocks transform this snapshot when their protected
    // region completes. A jump internal to a try never crosses its finalizer.
    jumps_.push_back({target->AsStatement(), statement, std::move(facts)});
    ClearSmartCasts();
}

static void RemoveExitedScopeFacts(ir::Statement const *jump, ir::Statement const *target, SmartCastArray &facts)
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
    facts.erase(std::remove_if(facts.begin(), facts.end(), [&](auto const &fact) {
                    auto *scope = fact.first->GetScope();
                    return scope != nullptr && scope->Node() != nullptr && exitedOwners.count(scope->Node()) != 0;
                }),
                facts.end());
}

bool CheckerContext::JoinJumps(ir::Statement const *target, bool isContinue, std::optional<SmartCastArray> normal)
{
    auto retained = std::remove_if(jumps_.begin(), jumps_.end(), [&](JumpState &edge) {
        if (edge.target != target || edge.jump->IsContinueStatement() != isContinue) {
            return false;
        }
        RemoveExitedScopeFacts(edge.jump, target, edge.facts);
        if (normal.has_value()) {
            RestoreSmartCasts(*normal);
            CombineSmartCasts(edge.facts);
            normal = CloneSmartCasts();
        } else {
            normal = std::move(edge.facts);
        }
        return true;
    });
    jumps_.erase(retained, jumps_.end());
    RestoreSmartCasts(normal.value_or(SmartCastArray {}));
    return normal.has_value();
}

bool CheckerContext::JoinBreaks(ir::Statement const *target, std::optional<SmartCastArray> normal)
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

bool CheckerContext::JoinContinues(ir::LoopStatement const *target, std::optional<SmartCastArray> normal)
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
SmartCastArray CheckerContext::TransferFinalizerFacts(SmartCastArray const &input, SmartCastArray const &output,
                                                      AssignedVariables const &written)
{
    RestoreSmartCasts(input);
    for (auto *variable : written) {
        RemoveSmartCast(variable);
    }
    for (auto [variable, type] : output) {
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
    return CloneSmartCasts();
}

void CheckerContext::CompleteFinally(ir::TryStatement const *statement, std::optional<SmartCastArray> normal,
                                     SmartCastArray const &output, AssignedVariables const &written,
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
        RestoreSmartCasts(transferred);
    } else {
        ClearSmartCasts();
    }
}
}  // namespace ark::es2panda::checker
