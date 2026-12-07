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

#include <unordered_set>

namespace ark::es2panda::checker {

// Optional unreachable-code diagnostics retain source statement granularity.
// Dead parent statements suppress descendant statement warnings; nested function
// contracts are scheduled separately and always have independent entries.
static void DiagnoseStatements(Checker *checker, ControlFlowGraphs *graphs, ir::AstNode const *node,
                               ControlFlowGraph const &graph)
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
            DiagnoseStatements(checker, graphs, clause->Test(), graph);
        }
        for (auto *statement : clause->Consequent()) {
            DiagnoseStatements(checker, graphs, statement, graph);
        }
        return;
    }
    if (node->IsStatement() && !node->IsVariableDeclarator() && !graph.IsReachable(node, FlowOperation::STATEMENT)) {
        checker->LogDiagnostic(diagnostic::UNREACHABLE_STMT, node->Start());
        return;
    }
    if (node->IsIfStatement()) {
        auto *statement = node->AsIfStatement();
        DiagnoseStatements(checker, graphs, statement->Test(), graph);
        auto known = TryResolveConditionalTestValue(checker, statement->Test());
        auto visit = [&](ir::Statement const *arm, bool truth) {
            if (arm == nullptr) {
                return;
            }
            // The checker visits the unselected arm for source diagnostics.
            // Check reachability inside that arm from its own entry.
            auto const &component = known.has_value() && *known != truth ? graphs->For(arm) : graph;
            DiagnoseStatements(checker, graphs, arm, component);
        };
        visit(statement->Consequent(), true);
        visit(statement->Alternate(), false);
        return;
    }
    if (node->IsForOfStatement()) {
        // An iteration binding is not a standalone source statement. Its store
        // executes after iterator advancement; diagnostics belong to the body.
        auto *loop = node->AsForOfStatement();
        DiagnoseStatements(checker, graphs, loop->Right(), graph);
        DiagnoseStatements(checker, graphs, loop->Body(), graph);
        return;
    }
    if (node->IsTryStatement()) {
        auto *statement = node->AsTryStatement();
        DiagnoseStatements(checker, graphs, statement->Block(), graph);
        for (auto *clause : statement->CatchClauses()) {
            auto *body = clause->Body();
            // Preserve internal checking without introducing optional warnings
            // at a handler entry merely because its try has no throwing edge.
            auto const &component = graph.IsReachable(body, FlowOperation::STATEMENT) ? graph : graphs->For(body);
            DiagnoseStatements(checker, graphs, body, component);
        }
        if (auto *finally = statement->FinallyBlock(); finally != nullptr) {
            auto const &component = graphs->For(finally);
            if (!component.IsReachable(component.NormalExit())) {
                checker->LogDiagnostic(diagnostic::FINALLY_CANT_COMPLETE, finally->Start());
            }
            auto const &diagnostics = graph.IsReachable(finally, FlowOperation::STATEMENT) ? graph : component;
            DiagnoseStatements(checker, graphs, finally, diagnostics);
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
            if (!cases[i]->Consequent().empty() && graph.IsReachable(cases[i], FlowOperation::CASE_END)) {
                checker->LogDiagnostic(diagnostic::MAYBE_FALLTHROUGH, cases[i]->Start());
            }
        }
    }
    node->Iterate([&](auto *child) { DiagnoseStatements(checker, graphs, child, graph); });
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
        auto *method = parent->Parent()->AsMethodDefinition();
        ES2PANDA_ASSERT(method->TsType() != nullptr && method->TsType()->IsMethodType());
    }
    auto const &errorPosition =
        parent != nullptr && parent->IsArrowFunctionExpression() ? parent->Start() : function->Start();
    auto const &graph = graphs->For(function->Body());
    DiagnoseStatements(checker, graphs, function->Body(), graph);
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
        checker->LogError(diagnostic::NONRETURNING_PATHS, {}, errorPosition);
    } else if (function->Parent() != nullptr && function->Parent()->IsArrowFunctionExpression()) {
        checker->LogError(diagnostic::LAMBDA_MISSING_RETURN_STMT, {}, function->Parent()->Start());
    } else {
        checker->LogError(diagnostic::MISSING_RETURN_STMT, {}, errorPosition);
    }
}

void CheckReachability(Checker *checker, ControlFlowGraphs *graphs, ir::AstNode const *node)
{
    std::unordered_set<ir::ScriptFunction const *> visited;
    auto schedule = [&](auto &&self, ir::AstNode const *source) -> void {
        if (source->IsTryStatement()) {
            auto *statement = source->AsTryStatement();
            if (statement->FinallyBlock() != nullptr) {
                auto const &graph = graphs->For(statement->FinallyBlock());
                const_cast<ir::TryStatement *>(statement)->SetFinallyCanCompleteNormally(
                    graph.IsReachable(graph.NormalExit()));
            }
        }
        if (source->IsScriptFunction() && visited.insert(source->AsScriptFunction()).second) {
            CheckFunction(checker, graphs, source->AsScriptFunction());
        }
        source->Iterate([&](auto *child) { self(self, child); });
    };
    schedule(schedule, node);
}
}  // namespace ark::es2panda::checker
