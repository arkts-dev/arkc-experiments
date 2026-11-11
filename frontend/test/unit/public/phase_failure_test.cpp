/*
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

#include <vector>
#include "compiler/lowering/phase.h"
#include "ir/base/scriptFunction.h"
#include "public/public.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "test/utils/ast_verifier_test.h"
#include "util/options.h"

namespace {
namespace compiler = ark::es2panda::compiler;
namespace parser = ark::es2panda::parser;
namespace public_lib = ark::es2panda::public_lib;
using PhaseFailureTest = test::utils::AstVerifierTest;

enum class RejectAt { PRECONDITION, PERFORM, POSTCONDITION };

class RejectingProgramPhase final : public compiler::PhaseForProgramsToBeEmitted {
public:
    explicit RejectingProgramPhase(RejectAt stage) : stage_(stage) {}
    std::string_view Name() const override { return "RejectingProgramPhase"; }
    bool PreconditionForProgram(const parser::Program *) override
    {
        ++preconditionCalls;
        return stage_ != RejectAt::PRECONDITION;
    }
    bool PerformForProgram(parser::Program *) override
    {
        ++performCalls;
        return stage_ != RejectAt::PERFORM;
    }
    bool PostconditionForProgram(const parser::Program *) override
    {
        ++postconditionCalls;
        return stage_ != RejectAt::POSTCONDITION;
    }
    int preconditionCalls {0};
    int performCalls {0};
    int postconditionCalls {0};
private:
    RejectAt stage_;
};

static public_lib::Context *Internal(es2panda_Context *context)
{
    return reinterpret_cast<public_lib::Context *>(context);
}

TEST_F(PhaseFailureTest, SelectorReturnsFailureWithoutChangingSelectedOrder)
{
    CONTEXT(ES2PANDA_STATE_PARSED, "function main() {}", "selector-failure.ets")
    {
        auto *context = Internal(GetContext());
        auto *options = const_cast<ark::es2panda::util::Options *>(context->config->options);
        options->SetGenStdlib(true);
        options->DetermineCompilationMode();
        std::vector<parser::Program *> expected;
        context->parserProgram->GetExternalDecls()->Visit([&expected](auto *program) {
            if (!program->IsASTLowered()) {
                expected.push_back(program);
            }
        });
        expected.push_back(context->parserProgram);
        std::vector<parser::Program *> visited;
        EXPECT_FALSE(compiler::ProgramsToBeEmittedSelector::Apply(context, [&visited](auto *program) {
            visited.push_back(program);
            return false;
        }));
        EXPECT_EQ(visited, expected);

        visited.clear();
        EXPECT_TRUE(compiler::ProgramsToBeEmittedSelector::Apply(context, [&visited](parser::Program *program) {
            visited.push_back(program);
        }));
        EXPECT_EQ(visited, expected);
    }
}

TEST_F(PhaseFailureTest, StacklessAsyncPreconditionOnlyAppliesInStacklessMode)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "async-mode-precondition.ets")
    {
        auto *context = Internal(GetContext());
        bool markedImplementation = false;
        context->parserProgram->Ast()->IterateRecursively([&markedImplementation](auto *node) {
            if (node->IsScriptFunction()) {
                node->AsScriptFunction()->AddFlag(ark::es2panda::ir::ScriptFunctionFlags::ASYNC_IMPL);
                markedImplementation = true;
            }
        });
        ASSERT_TRUE(markedImplementation);
        auto *options = const_cast<ark::es2panda::util::Options *>(context->config->options);
        const auto phases = context->phaseManager->GetSubPhases({"AsyncMethodLoweringStackless"});
        ASSERT_EQ(phases.size(), 1U);
        auto *phase = phases.front();
        options->SetStacklessCoros(false);
        EXPECT_TRUE(phase->Apply(context));
#ifndef NDEBUG
        // The same generated implementation remains a failed invariant when this lowering is active.
        options->SetStacklessCoros(true);
        EXPECT_FALSE(phase->Apply(context));
#endif
    }
}

TEST_F(PhaseFailureTest, PerformFailureStopsPostcondition)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "phase-body-failure.ets")
    {
        auto *context = Internal(GetContext());
        const auto savedPhase = context->phaseManager->CurrentPhaseId();
        // The unregistered control phase has INVALID_PHASE_ID; do not create a new checker generation.
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(compiler::INVALID_PHASE_ID);
        RejectingProgramPhase phase(RejectAt::PERFORM);
        EXPECT_FALSE(phase.Apply(context));
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(savedPhase.minor);
        EXPECT_GT(phase.performCalls, 0);
        EXPECT_EQ(phase.postconditionCalls, 0);
    }
}

#ifndef NDEBUG
TEST_F(PhaseFailureTest, PreconditionFailureStopsBody)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "phase-precondition-failure.ets")
    {
        auto *context = Internal(GetContext());
        const auto savedPhase = context->phaseManager->CurrentPhaseId();
        // The unregistered control phase has INVALID_PHASE_ID; do not create a new checker generation.
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(compiler::INVALID_PHASE_ID);
        RejectingProgramPhase phase(RejectAt::PRECONDITION);
        EXPECT_FALSE(phase.Apply(context));
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(savedPhase.minor);
        EXPECT_GT(phase.preconditionCalls, 0);
        EXPECT_EQ(phase.performCalls, 0);
        EXPECT_EQ(phase.postconditionCalls, 0);
    }
}

TEST_F(PhaseFailureTest, PostconditionFailureIsNotSuccess)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "phase-postcondition-failure.ets")
    {
        auto *context = Internal(GetContext());
        const auto savedPhase = context->phaseManager->CurrentPhaseId();
        // The unregistered control phase has INVALID_PHASE_ID; do not create a new checker generation.
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(compiler::INVALID_PHASE_ID);
        RejectingProgramPhase phase(RejectAt::POSTCONDITION);
        EXPECT_FALSE(phase.Apply(context));
        context->phaseManager->SetCurrentPhaseIdWithoutReCheck(savedPhase.minor);
        EXPECT_GT(phase.performCalls, 0);
        EXPECT_GT(phase.postconditionCalls, 0);
    }
}
#endif

TEST_F(PhaseFailureTest, RealRecheckFailureDoesNotPublishAfterCheck)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() { let value: int = 1; }", "recheck-type-failure.ets")
    {
        auto *context = Internal(GetContext());
        auto checkedId = context->phaseManager->CurrentPhaseId();
        ark::es2panda::ir::VariableDeclarator *declaration = nullptr;
        context->parserProgram->Ast()->IterateRecursively([&declaration](auto *node) {
            if (node->IsVariableDeclarator()) {
                declaration = node->AsVariableDeclarator();
            }
        });
        ASSERT_NE(declaration, nullptr);
        auto *invalid = context->allocator->New<ark::es2panda::ir::StringLiteral>(
            ark::es2panda::util::StringView {"not an int"});
        invalid->SetParent(declaration);
        declaration->SetInit(invalid);
        context->parserProgram->SetProgramModified(true);
        auto *node = GetImpl()->ProgramAst(GetContext(), GetImpl()->ContextProgram(GetContext()));
        // Stable public void API works with both baseline and candidate headers.
        GetImpl()->AstNodeRecheck(GetContext(), node);
        EXPECT_TRUE(context->diagnosticEngine->IsAnyError());
        EXPECT_EQ(GetImpl()->ContextState(GetContext()), ES2PANDA_STATE_ERROR);
        EXPECT_NE(context->phaseManager->CurrentPhaseId().minor, checkedId.minor);
        GetImpl()->ProceedToState(GetContext(), ES2PANDA_STATE_ASM_GENERATED);
        EXPECT_TRUE(context->output.empty());
    }
}

TEST_F(PhaseFailureTest, UnboundParentScopeRecheckStopsBeforeChecking)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "detached-recheck.ets")
    {
        auto *context = Internal(GetContext());
        auto *function = context->parserProgram->Ast()->FindChild([](auto *node) {
            return node->IsScriptFunction() && node->AsScriptFunction()->HasBody();
        });
        ASSERT_NE(function, nullptr);
        auto *body = function->AsScriptFunction()->Body()->AsBlockStatement();
        auto *allocator = context->allocator;
        auto *unbound = allocator->New<ark::es2panda::ir::BlockStatement>(
            allocator, ark::es2panda::ArenaVector<ark::es2panda::ir::Statement *>(allocator->Adapter()));
        auto *detached = allocator->New<ark::es2panda::ir::StringLiteral>(
            ark::es2panda::util::StringView {"detached"});
        auto *statement = allocator->New<ark::es2panda::ir::ExpressionStatement>(detached);
        detached->SetParent(statement);
        unbound->AddStatement(statement);
        body->AddStatement(unbound);
        // Preserve the ETSModule root; only the new parent scope is not bound yet.
        ASSERT_FALSE(detached->IsProgram());
        ark::es2panda::ir::AstNode *root = detached;
        while (root->Parent() != nullptr) {
            root = root->Parent();
        }
        ASSERT_EQ(root, context->parserProgram->Ast());
        ASSERT_TRUE(root->IsETSModule());
        ASSERT_EQ(unbound->Scope(), nullptr);
        GetImpl()->AstNodeRecheck(GetContext(), reinterpret_cast<es2panda_AstNode *>(detached));
        EXPECT_EQ(GetImpl()->ContextState(GetContext()), ES2PANDA_STATE_ERROR);
        EXPECT_EQ(detached->TsType(), nullptr);
        EXPECT_TRUE(context->output.empty());
    }
}

TEST_F(PhaseFailureTest, RecheckSuccessStillPublishesCheckedState)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "recheck-success.ets")
    {
        auto *context = Internal(GetContext());
        context->parserProgram->SetProgramModified(true);
        auto *node = GetImpl()->ProgramAst(GetContext(), GetImpl()->ContextProgram(GetContext()));
        GetImpl()->AstNodeRecheck(GetContext(), node);
        EXPECT_EQ(GetImpl()->ContextState(GetContext()), ES2PANDA_STATE_CHECKED);
    }
}

TEST_F(PhaseFailureTest, ParseOnlyBindKeepsApiCompatibility)
{
    CONTEXT(ES2PANDA_STATE_PARSED, "function main() {}", "parse-only-bind.ets")
    {
        auto *context = Internal(GetContext());
        auto *options = const_cast<ark::es2panda::util::Options *>(context->config->options);
        options->SetParseOnly(true);
        GetImpl()->ProceedToState(GetContext(), ES2PANDA_STATE_BOUND);
        EXPECT_EQ(GetImpl()->ContextState(GetContext()), ES2PANDA_STATE_BOUND);
        EXPECT_FALSE(context->diagnosticEngine->IsAnyError());
        EXPECT_TRUE(context->output.empty());
    }
}

TEST_F(PhaseFailureTest, ParseOnlyRecheckKeepsApiCompatibility)
{
    CONTEXT(ES2PANDA_STATE_CHECKED, "function main() {}", "parse-only-recheck.ets")
    {
        auto *context = Internal(GetContext());
        auto *options = const_cast<ark::es2panda::util::Options *>(context->config->options);
        options->SetParseOnly(true);
        context->parserProgram->SetProgramModified(true);
        auto *node = GetImpl()->ProgramAst(GetContext(), GetImpl()->ContextProgram(GetContext()));
        GetImpl()->AstNodeRecheck(GetContext(), node);
        EXPECT_EQ(GetImpl()->ContextState(GetContext()), ES2PANDA_STATE_CHECKED);
        EXPECT_FALSE(context->diagnosticEngine->IsAnyError());
        EXPECT_TRUE(context->output.empty());
    }
}
}  // namespace
