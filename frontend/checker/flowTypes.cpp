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
#include "checker/flowTypes.h"
#include "checker/typeCreation.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "varbinder/declaration.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <utility>

namespace ark::es2panda::checker {

bool CanRefineVariable(varbinder::Variable const *variable)
{
    auto *declaration = variable == nullptr ? nullptr : variable->Declaration();
    if (declaration == nullptr ||
        (!declaration->IsParameterDecl() && !declaration->IsVarDecl() && !declaration->IsLetOrConstDecl() &&
         !declaration->IsReadonlyDecl()) ||
        variable->IsGlobalVariable() ||
        variable->HasFlag(varbinder::VariableFlags::PROPERTY | varbinder::VariableFlags::CAPTURED_MODIFIED)) {
        return false;
    }
    // Test the binding's storage, not an arbitrary number of parent scopes.
    // Nested namespace fields remain shared at any depth. Conversely, lexical
    // block locals in field initializers belong to the current evaluation even
    // when no function encloses their scope (optional chaining uses such locals).
    auto *scope = variable->GetScope();
    return scope != nullptr && !scope->IsClassScope() && !scope->IsGlobalScope() && !scope->IsModuleScope();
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
    return CanRefineVariable(target) && CanRefineVariable(source) && target->TsType() != nullptr &&
                   source->TsType() != nullptr && checker->Relation()->IsIdenticalTo(target->TsType(), source->TsType())
               ? source
               : nullptr;
}

FlowTypes::FlowTypes(Checker *checker, ControlFlowGraph const &graph, FlowPoint entry, FlowFacts const &facts,
                     std::vector<Type const *> const *stores)
    : checker_(checker), graph_(graph), entry_(entry), stores_(stores),
      entryTypes_(facts.types.begin(), facts.types.end()),
      predecessors_(graph.Nodes().size()), reachable_(graph.Nodes().size()), typeInputs_(graph.Nodes().size())
{
    // Preserve the existing stable initialization aliases at this entry. These
    // origins were established by ordinary initialization checking, not by
    // equal reaching-definition sets or by a repeated loop definition site.
    std::unordered_set<varbinder::Variable const *> aliases;
    for (auto *alias = facts.aliases; alias != nullptr; alias = alias->previous) {
        if (aliases.insert(alias->variable).second) {
            if (auto found = entryTypes_.find(alias->origin); found != entryTypes_.end()) {
                entryTypes_.emplace(alias->variable, found->second);
            }
        }
    }
    auto const &nodes = graph_.Nodes();
    for (FlowPoint point = 0; point < nodes.size(); ++point) {
        typeInputs_[point] = StoreTypeInput(checker, nodes[point]);
        for (auto next : nodes[point].successors) {
            predecessors_[next].push_back(point);
        }
    }
    std::vector<FlowPoint> work {entry_};
    reachable_[entry_] = true;
    while (!work.empty()) {
        auto point = work.back();
        work.pop_back();
        if (auto *written = nodes[point].WrittenVariable(); written != nullptr && typeInputs_[point] != written) {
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

Type *FlowTypes::EntryType(varbinder::Variable const *variable) const
{
    auto found = entryTypes_.find(variable);
    return found != entryTypes_.end() ? found->second : variable->TsType();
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
        for (auto predecessor : predecessors_[current]) {
            if (!reachable_[predecessor]) {
                continue;
            }
            auto const &node = nodes[predecessor];
            auto *stored = stores_ != nullptr ? (*stores_)[predecessor] : node.storedType;
            if (node.WrittenVariable() != binding) {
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
}  // namespace ark::es2panda::checker
