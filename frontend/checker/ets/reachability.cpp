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
#include "checker/ets/reachability.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeNarrowing.h"
#include "ir/astNode.h"
#include "ir/base/catchClause.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "ir/statements/tryStatement.h"
#include "public/public.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>

namespace ark::es2panda::checker {

static bool Reaches(ControlFlowGraph const &graph, std::unordered_set<FlowPoint> const *within,
                    ir::AstNode const *source, FlowOperation operation)
{
    if (within == nullptr) {
        return graph.IsReachable(source, operation);
    }
    auto const &points = graph.PointsFor(source);
    return std::any_of(points.begin(), points.end(), [&](FlowPoint point) {
        return graph.Nodes()[point].operation == operation && within->count(point) != 0;
    });
}

// Optional unreachable-code diagnostics retain source statement granularity.
// Dead parent statements suppress descendant statement warnings; nested function
// contracts are scheduled separately and always have independent entries.
static void DiagnoseStatements(Checker *checker, ir::AstNode const *node, ControlFlowGraph const &graph,
                               std::unordered_set<FlowPoint> const *within = nullptr)
{
    if ((node->IsExpression() && node->AsExpression()->IsTypeNode()) || node->IsTSTypeParameterInstantiation() ||
        node->IsTSTypeParameterDeclaration() || node->IsAnnotationUsage() || node->IsParameterExpression()) {
        return;
    }
    if (node->IsScriptFunction() || node->IsMethodDefinition() || node->IsArrowFunctionExpression() ||
        node->IsClassDeclaration() || node->IsClassDefinition() || node->IsStructDeclaration()) {
        return;
    }
    if (node->IsSwitchCaseStatement()) {
        auto *clause = node->AsSwitchCaseStatement();
        if (clause->Test() != nullptr) {
            DiagnoseStatements(checker, clause->Test(), graph, within);
        }
        for (auto *statement : clause->Consequent()) {
            DiagnoseStatements(checker, statement, graph, within);
        }
        return;
    }
    if (node->IsStatement() && !node->IsVariableDeclarator() &&
        !Reaches(graph, within, node, FlowOperation::STATEMENT)) {
        // A plugin can append an implicit return to an authored body. It has no
        // authored return to diagnose, even if the body cannot fall through.
        const auto *origin = node->OriginalNode();
        bool implicitReturn = node->IsReturnStatement() && origin != nullptr && origin->IsBlockStatement() &&
                              node->Start().index == 0 && node->End().index == 0;
        if (!implicitReturn) {
            checker->LogDiagnostic(diagnostic::UNREACHABLE_STATEMENT, node->Start());
        }
        return;
    }
    if (node->IsIfStatement()) {
        auto *statement = node->AsIfStatement();
        DiagnoseStatements(checker, statement->Test(), graph, within);
        auto known = TryResolveConditionalTestValue(checker, statement->Test());
        auto visit = [&](ir::Statement const *arm, bool truth) {
            if (arm == nullptr) {
                return;
            }
            // The checker visits the unselected arm for source diagnostics.
            // Check reachability inside that arm from its own entry.
            if (known.has_value() && *known != truth) {
                auto component = graph.ReachableWithin(arm, FlowOperation::STATEMENT);
                DiagnoseStatements(checker, arm, graph, &component);
            } else {
                DiagnoseStatements(checker, arm, graph, within);
            }
        };
        visit(statement->Consequent(), true);
        visit(statement->Alternate(), false);
        return;
    }
    if (node->IsForOfStatement()) {
        // An iteration binding is not a standalone source statement. Its store
        // executes after iterator advancement; diagnostics belong to the body.
        auto *loop = node->AsForOfStatement();
        DiagnoseStatements(checker, loop->Right(), graph, within);
        DiagnoseStatements(checker, loop->Body(), graph, within);
        return;
    }
    if (node->IsTryStatement()) {
        auto *statement = node->AsTryStatement();
        DiagnoseStatements(checker, statement->Block(), graph, within);
        for (auto *clause : statement->CatchClauses()) {
            auto *body = clause->Body();
            // Preserve internal checking without introducing optional warnings
            // at a handler entry merely because its try has no throwing edge.
            if (Reaches(graph, within, body, FlowOperation::STATEMENT)) {
                DiagnoseStatements(checker, body, graph, within);
            } else {
                auto component = graph.ReachableWithin(body, FlowOperation::STATEMENT);
                DiagnoseStatements(checker, body, graph, &component);
            }
        }
        if (auto *finally = statement->FinallyBlock(); finally != nullptr) {
            auto component = graph.ReachableWithin(finally, FlowOperation::FINALLY_ENTRY);
            if (!Reaches(graph, &component, finally, FlowOperation::FINALLY_EXIT)) {
                checker->LogDiagnostic(diagnostic::FINALLY_CANNOT_COMPLETE, finally->Start());
            }
            auto const *diagnostics = Reaches(graph, within, finally, FlowOperation::STATEMENT) ? within : &component;
            DiagnoseStatements(checker, finally, graph, diagnostics);
        }
        return;
    }
    if (node->IsSwitchStatement()) {
        auto *statement = node->AsSwitchStatement();
        auto *domain = statement->Discriminant()->TsType();
        if (!statement->IsExhaustive() && HasFiniteSwitchDomain(checker, const_cast<Type *>(domain))) {
            checker->LogDiagnostic(diagnostic::NON_EXHAUSTIVE_SWITCH, {domain}, statement->Start());
        }
        auto const &cases = statement->Cases();
        for (size_t i = 0; i + 1 < cases.size(); ++i) {
            if (!cases[i]->Consequent().empty() && Reaches(graph, within, cases[i], FlowOperation::CASE_END)) {
                checker->LogDiagnostic(diagnostic::POSSIBLE_SWITCH_FALLTHROUGH, cases[i]->Start());
            }
        }
    }
    node->Iterate([&](auto *child) { DiagnoseStatements(checker, child, graph, within); });
}

void RecordReachability(public_lib::Context *context, ControlFlowGraph const &graph, ir::AstNode const *body)
{
    auto record = [](auto &set, auto *node, bool condition) {
        if (condition) {
            set.insert(node);
        } else {
            set.erase(node);
        }
    };
    record(context->unreachableExits, body, !graph.IsReachable(graph.NormalExit()));
    std::unordered_map<ir::AstNode const *, bool> resumes;
    for (FlowPoint index = 0; index < graph.Nodes().size(); ++index) {
        auto const &point = graph.Nodes()[index];
        if (point.operation == FlowOperation::FINALLY_EXIT) {
            resumes[point.source] |= graph.IsReachable(index);
            continue;
        }
        if (point.operation != FlowOperation::STATEMENT) {
            continue;
        }
        bool const entered = graph.IsReachable(index) || graph.IsReachable(point.source, FlowOperation::STATEMENT);
        record(context->unreachableStatements, point.source, !entered);
        if (point.source->IsReturnStatement()) {
            record(context->unreachableExits, point.source,
                   entered && !graph.IsReachable(point.source, FlowOperation::RETURN_EXIT));
        }
    }
    for (auto const &[finalizer, reachable] : resumes) {
        record(context->unreachableExits, finalizer, !reachable);
    }
}

static void CheckFunction(Checker *checker, ControlFlowGraphs *graphs, ir::ScriptFunction const *function)
{
    ES2PANDA_ASSERT(function != nullptr);
    if (function->Body() == nullptr || function->IsProxy()) {
        return;
    }
    ES2PANDA_ASSERT(function->Signature() != nullptr);
    auto *parent = function->Parent();
    if (parent != nullptr && parent->IsArrowFunctionExpression() &&
        parent->AsArrowFunctionExpression()->TsType() != nullptr) {
        ES2PANDA_ASSERT(parent->AsArrowFunctionExpression()->TsType()->IsArrowType());
    } else if (parent != nullptr && parent->IsFunctionExpression() && parent->Parent() != nullptr &&
               parent->Parent()->IsMethodDefinition()) {
        [[maybe_unused]] auto *method = parent->Parent()->AsMethodDefinition();
        ES2PANDA_ASSERT(method->TsType() != nullptr && method->TsType()->IsMethodType());
    }
    auto const &errorPosition =
        parent != nullptr && parent->IsArrowFunctionExpression() ? parent->Start() : function->Start();
    auto const &graph = graphs->For(function->Body());
    RecordReachability(checker->Binder()->GetContext(), graph, function->Body());
    DiagnoseStatements(checker, function->Body(), graph);
    auto *result = function->Signature()->ReturnType();
    bool acceptsUndefined = checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), result);
    if (!acceptsUndefined && function->IsAsyncFunc() && checker->IsPromiseType(result)) {
        acceptsUndefined =
            checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), checker->UnwrapPromiseType(result));
    }
    if (!graph.IsReachable(graph.NormalExit()) || acceptsUndefined) {
        return;
    }
    if (function->HasReturnStatement()) {
        checker->LogError(diagnostic::MISSING_RETURN_ON_SOME_PATHS, {}, errorPosition);
    } else if (function->Parent() != nullptr && function->Parent()->IsArrowFunctionExpression()) {
        checker->LogError(diagnostic::LAMBDA_MISSING_RETURN, {}, function->Parent()->Start());
    } else {
        checker->LogError(diagnostic::MISSING_RETURN_STATEMENT, {}, errorPosition);
    }
}

void CheckReachability(Checker *checker, ControlFlowGraphs *graphs, ir::AstNode const *node)
{
    std::unordered_set<ir::ScriptFunction const *> visited;
    auto schedule = [&](auto &&self, ir::AstNode const *source) -> void {
        if (source->IsScriptFunction() && visited.insert(source->AsScriptFunction()).second) {
            CheckFunction(checker, graphs, source->AsScriptFunction());
        }
        source->Iterate([&](auto *child) { self(self, child); });
    };
    schedule(schedule, node);
}
}  // namespace ark::es2panda::checker
