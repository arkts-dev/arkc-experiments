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
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/scriptFunction.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statement.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/loopStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/whileStatement.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>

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
      containingFunction_(containingSignature != nullptr ? containingSignature->Function() : nullptr),
      exitStates_(parent_->Allocator()->Adapter())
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

void CheckerContext::RemoveSmartCasts(SmartCastArray const &otherSmartCasts) noexcept
{
    if (smartCasts_.empty() || otherSmartCasts.empty()) {
        smartCasts_.clear();
        return;
    }
    std::unordered_set<varbinder::Variable const *> variables;
    variables.reserve(otherSmartCasts.size());
    for (auto const &smartCast : otherSmartCasts) {
        variables.insert(smartCast.first);
    }
    for (auto it = smartCasts_.begin(); it != smartCasts_.end();) {
        if (variables.count(it->first) == 0) {
            it = smartCasts_.erase(it);
        } else {
            ++it;
        }
    }
}

//  Auxiliary private method returning combined type (if types differ) or 'nullptr' if types are identical
//  and no smart cast change is required.
checker::Type *CheckerContext::CombineTypes(checker::Type *const typeOne, checker::Type *const typeTwo) const noexcept
{
    ES2PANDA_ASSERT(typeOne != nullptr && typeTwo != nullptr);
    auto *const checker = parent_;

    if (checker->Relation()->IsIdenticalTo(typeOne, typeTwo)) {
        return nullptr;
    }

    return checker::CreateUnionType(checker, {typeOne, typeTwo});
}

void CheckerContext::CombineSmartCasts(SmartCastArray const &otherSmartCasts)
{
    auto *const checker = parent_;

    for (auto [variable, type] : otherSmartCasts) {
        auto const it = smartCasts_.find(variable);
        if (it == smartCasts_.end()) {
            continue;
        }
        // Smart cast presents in both sets
        if (auto *const smartType = CombineTypes(it->second, type); smartType != nullptr) {
            // Remove it or set to new combined value
            if (checker->Relation()->IsIdenticalTo(it->first->TsType(), smartType)) {
                smartCasts_.erase(it);
            } else {
                it->second = smartType;
            }
        }
    }

    // Remove smart casts that don't present in the other set.
    RemoveSmartCasts(otherSmartCasts);
}

// The return value shows if the 'IN_LOOP' flag should be cleared on exit from the loop (case of nested loops).
bool CheckerContext::EnterLoop() noexcept
{
    bool const clearFlag = !IsInLoop();
    status_ |= CheckerStatus::IN_LOOP;
    return clearFlag;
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

void CheckerContext::ExitLoop(bool const clearFlag, ir::LoopStatement *loopStatement) noexcept
{
    if (clearFlag) {
        status_ &= ~CheckerStatus::IN_LOOP;
    }
    // A return/throw in a possibly unentered body does not terminate the whole
    // loop. Until normal-completion edges are explicit, retaining such a marker
    // would discard reachable paths in an enclosing if statement.
    status_ &= ~(CheckerStatus::MEET_RETURN | CheckerStatus::MEET_THROW | CheckerStatus::MEET_BREAK |
                 CheckerStatus::MEET_CONTINUE);

    if (!exitStates_.empty()) {
        auto it = exitStates_.begin();

        while (it != exitStates_.end()) {
            if (it->first != loopStatement) {
                ++it;
            } else {
                CombineSmartCasts(it->second.facts);
                it = exitStates_.erase(it);
            }
        }
    }

    // The caller installed the normal exit cover before this join. Breaks bypass
    // the test's false edge, so never intersect their snapshots with that fact.
    // Recurrent headers are still conservative: assigned bindings start at their
    // declared types rather than an inferred loop fixed point.
}

checker::Type *CheckerContext::GetSmartCast(varbinder::Variable const *variable) const noexcept
{
    auto const it = smartCasts_.find(variable);
    return it == smartCasts_.end() ? nullptr : it->second;
}

void CheckerContext::OnBreakStatement(ir::BreakStatement const *breakStatement)
{
    if (breakStatement->Target() == nullptr) {
        ES2PANDA_ASSERT(parent_->IsAnyError());
        return;
    }

    ir::Statement const *targetStatement = breakStatement->Target()->AsStatement();
    ES2PANDA_ASSERT(targetStatement != nullptr);
    // A labelled exit belongs to the label statement. Its body can still
    // refer to the original loop while lowering checks the replacement body.

    auto const inInnerScope = [targetStatement](varbinder::Scope const *scope, ir::AstNode const *parent) -> bool {
        do {
            parent = parent->Parent();
            if (parent->IsScopeBearer() && parent->Scope() == scope) {
                return true;
            }
        } while (parent != targetStatement);
        return false;
    };

    status_ |= CheckerStatus::MEET_BREAK;

    // The VM executes crossed finalizers before completing this jump. A snapshot
    // taken here cannot retain facts for their writes. Stop at the actual jump
    // target; a loop nested inside a try does not exit that try. A jump already
    // inside a finalizer does not execute that same finalizer a second time.
    AssignedVariables finalizerWrites;
    auto *child = static_cast<ir::AstNode const *>(breakStatement);
    for (; child != nullptr && child != targetStatement;) {
        auto *ancestor = child->Parent();
        if (ancestor == nullptr) {
            child = nullptr;
            break;
        }
        if (ancestor->IsTryStatement()) {
            auto *tryStatement = ancestor->AsTryStatement();
            if (tryStatement->HasFinalizer() && child != tryStatement->FinallyBlock()) {
                CollectAssignments(tryStatement->FinallyBlock(), finalizerWrites);
            }
        }
        child = ancestor;
    }
    if (child != targetStatement) {
        // Invalid cross-function labels have already been diagnosed. Valid
        // generated nodes must have their jump targets rebound with their scope.
        ES2PANDA_ASSERT(parent_->IsAnyError());
        return;
    }

    SmartCastArray smartCasts {};
    smartCasts.reserve(smartCasts_.size());

    for (auto const [variable, type] : smartCasts_) {
        if (finalizerWrites.count(variable) == 0 &&
            !inInnerScope(variable->AsLocalVariable()->GetScope(), breakStatement)) {
            smartCasts.emplace_back(variable, type);
        }
    }

    AddExitState(targetStatement, std::move(smartCasts), breakStatement);

    ClearSmartCasts();
}

void CheckerContext::AddExitState(ir::Statement const *targetStatement, SmartCastArray &&smartCasts,
                                  ir::BreakStatement const *jump)
{
    exitStates_.emplace(targetStatement, ExitState {std::move(smartCasts), jump});
}

void CheckerContext::RecordReturn(ir::ReturnStatement *statement)
{
    if (std::find(returnStatements_.begin(), returnStatements_.end(), statement) == returnStatements_.end()) {
        returnStatements_.push_back(statement);
    }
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

void CheckerContext::DiscardBreaksOverriddenByFinally(ir::TryStatement const *tryStatement)
{
    // An abrupt finalizer replaces every break leaving its protected body or
    // catches. Breaks from the finalizer itself still reach their own targets.
    auto leavesProtectedBody = [&](auto const &entry) {
        auto *child = static_cast<ir::AstNode const *>(entry.second.jump);
        for (; child != nullptr && child != entry.first; child = child->Parent()) {
            if (child->Parent() == tryStatement) {
                return child != tryStatement->FinallyBlock();
            }
        }
        return false;
    };
    for (auto it = exitStates_.begin(); it != exitStates_.end();) {
        if (leavesProtectedBody(*it)) {
            it = exitStates_.erase(it);
        } else {
            ++it;
        }
    }
}

bool CheckerContext::MergeExitStates(ir::Statement const *targetStatement)
{
    ES2PANDA_ASSERT((targetStatement->IsSwitchStatement() && targetStatement->AsSwitchStatement()->Cases().empty()) ||
                    smartCasts_.empty());

    bool firstCase = true;
    if (!exitStates_.empty()) {
        auto it = exitStates_.begin();

        while (it != exitStates_.end()) {
            if (it->first != targetStatement) {
                ++it;
                continue;
            }

            if (firstCase) {
                firstCase = false;
                RestoreSmartCasts(it->second.facts);
            } else {
                CombineSmartCasts(it->second.facts);
            }

            it = exitStates_.erase(it);
        }
    }
    return !firstCase;
}
}  // namespace ark::es2panda::checker
