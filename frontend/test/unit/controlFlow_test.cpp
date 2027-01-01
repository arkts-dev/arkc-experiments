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
#include "checker/flowState.h"
#include "checker/flowTypes.h"
#include "checker/semanticAnalyzer.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/tryStatement.h"
#include "parser/program/program.h"
#include "test/utils/checker_test.h"
#include "util/helpers.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <cstddef>
#include <gtest/gtest.h>
#include <set>
#include <unordered_map>
#include <utility>
#include <vector>

using ControlFlowTest = test::utils::CheckerTest;

namespace ark::es2panda {

TEST_F(ControlFlowTest, CapturedStoreEvidenceDoesNotPublishARefinement)
{
    bool visited = false;
    InitializeChecker("captured_store_evidence.ets", R"(
        function stores(input: Object): void {
            let captured: Object | undefined;
            let converted: long | undefined;
            let write = (): void => {
                captured = input;
                converted = 1;
            };
            write();
        }
        function genericStore<T>(input: T): void {
            let captured: T | undefined;
            let write = (): void => { captured = input; };
            write();
        }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
        std::size_t assignments = 0;
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (!node->IsAssignmentExpression()) {
                return;
            }
            auto *assignment = node->AsAssignmentExpression();
            ASSERT_TRUE(assignment->Left()->IsIdentifier());
            auto *binding = assignment->Left()->AsIdentifier()->Variable();
            ASSERT_NE(binding, nullptr);
            EXPECT_TRUE(binding->HasFlag(varbinder::VariableFlags::CAPTURED_MODIFIED));
            EXPECT_FALSE(checker::CanRefineVariable(binding));

            checker::ControlFlowGraph checked(checker, assignment);
            std::size_t writes = 0;
            for (auto const &point : checked.Nodes()) {
                if (point.WrittenVariable() != binding) {
                    continue;
                }
                ++writes;
                ASSERT_NE(point.storedType, nullptr);
                auto *right = assignment->Right();
                auto *expected = right->IsIdentifier() ? right->AsIdentifier()->Variable()->TsType()
                                                       : checker->GlobalLongBuiltinType();
                EXPECT_TRUE(checker->Relation()->IsIdenticalTo(point.storedType, expected));
                EXPECT_TRUE(checker->Relation()->IsSubtypeOf(point.storedType, binding->TsType()));
                auto &state = checker->Analyzer().State();
                EXPECT_EQ(state.GetSmartCast(binding), nullptr);
                state.SetSmartCast(binding, expected);
                EXPECT_EQ(state.GetSmartCast(binding), nullptr);
            }
            EXPECT_EQ(writes, 1U);
            checker::ControlFlowGraph bound(assignment);
            for (auto const &point : bound.Nodes()) {
                EXPECT_EQ(point.storedType, nullptr);
            }
            ++assignments;
        });
        EXPECT_EQ(assignments, 3U);
        visited = true;
    });
    EXPECT_TRUE(visited);
}

TEST_F(ControlFlowTest, AccessorAssignmentDoesNotDescribeAVariableStore)
{
    bool visited = false;
    InitializeChecker("accessor_store_evidence.ets", R"(
        let stored: int = 0;
        get current(): int { return stored; }
        set current(value: int) { stored = value + 10; }
        function write(): void { current = 1; }
    )", [&](public_lib::Context *context) {
        auto *checker = context->GetChecker();
        ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
        std::size_t assignments = 0;
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (!node->IsAssignmentExpression()) {
                return;
            }
            auto *assignment = node->AsAssignmentExpression();
            auto *left = assignment->Left();
            if (!left->IsIdentifier() || left->AsIdentifier()->Name() != "current") {
                return;
            }
            auto *binding = left->AsIdentifier()->Variable();
            ASSERT_NE(binding, nullptr);
            EXPECT_TRUE(checker->Relation()->IsIdenticalTo(assignment->TsType(), checker->GlobalIntBuiltinType()));
            EXPECT_FALSE(checker::CanRefineVariable(binding));
            checker::ControlFlowGraph graph(checker, assignment);
            std::size_t writes = 0;
            for (auto const &point : graph.Nodes()) {
                if (point.WrittenVariable() == binding) {
                    EXPECT_EQ(point.storedType, nullptr);
                    ++writes;
                }
            }
            EXPECT_EQ(writes, 1U);
            ++assignments;
        });
        EXPECT_EQ(assignments, 1U);
        visited = true;
    });
    EXPECT_TRUE(visited);
}
TEST_F(ControlFlowTest, SuspensionTransfersItsArgumentsOnceBeforeResuming)
{
    bool visited = false;
    InitializeChecker(
        "suspension_argument_order.ets", R"(
        function consume(value: Object | undefined, other: Object | undefined): Promise<int> {
            return Promise.resolve(0);
        }
        async function transfer(value: Object | undefined, other: Object | undefined): Promise<void> {
            await consume(value = other, other = undefined);
        }
    )",
        [&](public_lib::Context *context) {
            auto *checker = context->GetChecker();
            ASSERT_FALSE(checker->IsAnyError()) << GetAnyError().Message();
            std::size_t awaits = 0;
            context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
                if (!node->IsAwaitExpression()) {
                    return;
                }
                varbinder::Variable const *value = nullptr;
                varbinder::Variable const *other = nullptr;
                node->IterateRecursively([&](ir::AstNode *child) {
                    if (!child->IsIdentifier()) {
                        return;
                    }
                    auto *identifier = child->AsIdentifier();
                    if (identifier->Name() == "value") {
                        value = identifier->Variable();
                    } else if (identifier->Name() == "other") {
                        other = identifier->Variable();
                    }
                });
                ASSERT_NE(value, nullptr);
                ASSERT_NE(other, nullptr);
                checker::ControlFlowGraph graph(checker, node);
                EXPECT_EQ(graph.Function(), util::Helpers::GetContainingFunction(node));
                std::size_t suspensions = 0;
                for (auto const &point : graph.Nodes()) {
                    suspensions += point.operation == checker::FlowOperation::SUSPEND;
                }
                EXPECT_EQ(suspensions, 1U);

                // Replaying from the argument's post-state would copy undefined
                // into value. The operation must instead use its incoming facts.
                checker::FlowFacts input;
                input.types = {{value, checker->GlobalUndefinedType()}, {other, checker->GlobalObjectType()}};
                auto output = checker::FlowTypes::Transfer(checker, graph, graph.Entry(), *node, {graph.NormalExit()},
                                                           std::move(input));
                EXPECT_TRUE(output.reachable);
                EXPECT_TRUE(
                    checker->Relation()->IsIdenticalTo(output.GetType(checker, value), checker->GlobalObjectType()));
                EXPECT_TRUE(
                    checker->Relation()->IsIdenticalTo(output.GetType(checker, other), checker->GlobalUndefinedType()));
                ++awaits;
            });
            EXPECT_EQ(awaits, 1U);
            visited = true;
        });
    EXPECT_TRUE(visited);
}

TEST_F(ControlFlowTest, NestedFinalizersReuseIdenticalContinuations)
{
    InitializeChecker("nested_finalizers.ets", R"(
        function run(stop: boolean): int {
            try {
                if (stop) { return 1; }
            } finally {
                while (true) {
                    try {
                        if (stop) { return 2; }
                    } finally {
                        while (true) {
                            try {
                                if (stop) { return 3; }
                            } finally {
                                while (true) {
                                    try {
                                        if (stop) { return 4; }
                                    } finally {}
                                    break;
                                }
                            }
                            break;
                        }
                    }
                    break;
                }
            }
            return 0;
        }
    )", [&](public_lib::Context *context) {
        ASSERT_FALSE(context->GetChecker()->IsAnyError()) << GetAnyError().Message();
        ir::AstNode const *lastFinalizer = nullptr;
        std::size_t depth = 0;
        context->parserProgram->Ast()->IterateRecursively([&](ir::AstNode *node) {
            if (node->IsTryStatement()) {
                ++depth;
                lastFinalizer = node->AsTryStatement()->FinallyBlock();
            }
        });
        ASSERT_NE(lastFinalizer, nullptr);
        auto *function = util::Helpers::GetContainingFunction(lastFinalizer);
        checker::ControlFlowGraph graph(function->Body());
        auto const &points = graph.PointsFor(lastFinalizer);
        auto entries = std::count_if(points.begin(), points.end(), [&](checker::FlowPoint point) {
            return graph.Nodes()[point].operation == checker::FlowOperation::FINALLY_ENTRY;
        });
        // Each nesting level adds at most one return and one normal
        // continuation. Every unhandled exception shares the same exit.
        EXPECT_GT(entries, 0);
        EXPECT_LE(static_cast<std::size_t>(entries), 2U * depth + 1U);

        // A return inside a finally has multiple executions but one exit.
        // Querying a return during construction must not hide later points.
        std::unordered_map<ir::AstNode const *, std::vector<checker::FlowPoint>> expected;
        for (checker::FlowPoint i = 0; i < graph.Nodes().size(); ++i) {
            if (auto *source = graph.Nodes()[i].source; source != nullptr) {
                expected[source].push_back(i);
            }
        }
        for (const auto &[source, occurrences] : expected) {
            auto actual = graph.PointsFor(source);
            EXPECT_TRUE(std::equal(actual.begin(), actual.end(), occurrences.begin(), occurrences.end()));
            if (source->IsReturnStatement()) {
                auto exits = std::count_if(actual.begin(), actual.end(), [&](checker::FlowPoint point) {
                    return graph.Nodes()[point].operation == checker::FlowOperation::RETURN_EXIT;
                });
                EXPECT_EQ(exits, 1);
            }
        }
        EXPECT_TRUE(graph.PointsFor(function).Empty());
    });
}

TEST_F(ControlFlowTest, WarnOnUnreachableIfBodyAndConditionalOperand)
{
    InitializeChecker("unreachable_branches.ets", R"(class Leaf { value(): int { return 1; } }
        function validStatement(leaf: Leaf): int {
            if (false)
                return leaf.value();
            return 7;
        }
        function validConditional(leaf: Leaf): int {
            return false
                ? leaf.value()
                : 7;
        }
        function invalidStatement(leaf: Leaf): int {
            if (false)
                return leaf.missing();
            return 7;
        }
        function invalidConditional(leaf: Leaf): int {
            return false
                ? leaf.missing()
                : 7;
        })");

    auto &engine = Checker()->DiagnosticEngine();
    engine.EnsureLocations();
    std::multiset<size_t> lines;
    for (const auto &warning : engine.GetDiagnosticStorage(util::DiagnosticType::WARNING)) {
        if (warning->GetId() == diagnostic::UNREACHABLE_STATEMENT.Id()) {
            lines.insert(warning->Line());
        }
    }
    // Only the two dead returns and the two unselected operands are unreachable.
    const std::multiset<size_t> deadLines {4, 9, 14, 19};
    EXPECT_EQ(lines, deadLines);
}
}  // namespace ark::es2panda
