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
#include "checker/controlFlow.h"
#include "checker/flowTypes.h"
#include "checker/loopFlow.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/statements/loopStatement.h"
#include "varbinder/variable.h"

namespace ark::es2panda::checker {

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

LoopFlow::LoopFlow(Checker *checker, ir::LoopStatement const &loop)
    : checker_(checker), loop_(loop), operations_(checker, loop)
{
    if (operations_.entry_.types.empty()) {
        return;
    }
    ControlFlowGraph graph(&loop);
    AssignedVariables variables;
    for (auto const &[variable, type] : operations_.entry_.types) {
        (void)type;
        variables.insert(variable);
    }
    auto covers = operations_.Prepare(graph, FindLoopHeader(graph, loop), operations_.entry_, variables);
    auto &state = checker_->Analyzer().State();
    for (auto const &[variable, type] : covers) {
        if (checker_->Relation()->IsIdenticalTo(type, variable->TsType())) {
            state.RemoveSmartCast(variable);
        } else {
            state.SetSmartCast(variable, type);
        }
    }
}

void LoopFlow::RefineExit() const
{
    auto &state = checker_->Analyzer().State();
    if (!state.HasNormalContinuation()) {
        return;
    }
    ControlFlowGraph graph(checker_, &loop_);
    FlowTypes values(checker_, graph, FindLoopHeader(graph, loop_), operations_.entry_);
    if (!values.IsReachable(graph.NormalExit())) {
        return;
    }
    AssignedVariables bindings;
    for (auto const &[variable, type] : operations_.entry_.types) {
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
