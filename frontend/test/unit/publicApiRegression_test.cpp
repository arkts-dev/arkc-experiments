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

#include "generated/diagnostic.h"
#include "gtest/gtest.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "parser/program/program.h"
#include "public/es2panda_lib.h"
#include "public/include/arkts/plugin.h"
#include "public/public.h"
#include "test/utils/panda_executable_path_getter.h"
#include "util/diagnosticEngine.h"
#include "util/plugin.h"

#include <algorithm>
#include <array>
#include <filesystem>
#include <vector>

namespace ark::es2panda::checker::test {

class ParsedApiTest : public testing::Test {
protected:
    void SetUp() override
    {
        api_ = es2panda_GetImpl(ES2PANDA_LIB_VERSION);
        ASSERT_NE(api_, nullptr);
        auto const *compiler = ::test::utils::PandaExecutablePathGetter::Get()[0];
        auto const sourcePath = (std::filesystem::path(__FILE__).parent_path() / "public_api_input.ets").string();
        std::array args {compiler, "--simultaneous", "--ets-semantic-lint=true", sourcePath.c_str()};
        config_ = api_->CreateConfig(args.size(), args.data());
        ASSERT_NE(config_, nullptr);
        auto const *source = sourcePath.c_str();
        context_ = api_->CreateContextSimultaneousMode(config_, 1, &source);
        ASSERT_NE(context_, nullptr);
        ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_NEW);
        context_ = api_->ProceedToState(context_, ES2PANDA_STATE_PARSED);
        ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_PARSED);
    }

    void TearDown() override
    {
        if (context_ != nullptr) {
            api_->DestroyContext(context_);
        }
        if (config_ != nullptr) {
            api_->DestroyConfig(config_);
        }
    }

    parser::Program *SourceProgram() const
    {
        auto *context = reinterpret_cast<public_lib::Context *>(context_);
        for (auto const &[path, dependency] : context->parserProgram->GetExternalDecls()->Direct()) {
            if (std::filesystem::path(path).filename() == "public_api_input.ets") {
                return dependency;
            }
        }
        return nullptr;
    }

    es2panda_AstNode *PickBody() const
    {
        auto *source = SourceProgram();
        if (source == nullptr) {
            return nullptr;
        }
        auto *function = source->Ast()->FindChild([](ir::AstNode *node) {
            if (!node->IsScriptFunction()) {
                return false;
            }
            auto *id = node->AsScriptFunction()->Id();
            return id != nullptr && id->Name() == "pick";
        });
        return function == nullptr
                   ? nullptr
                   : api_->ScriptFunctionBody(context_, reinterpret_cast<es2panda_AstNode *>(function));
    }

    bool HasErrorDiagnostic() const
    {
        return reinterpret_cast<public_lib::Context *>(context_)->diagnosticEngine->IsAnyError();
    }

    const es2panda_Impl *api_ = nullptr;
    es2panda_Context *context_ = nullptr;

private:
    es2panda_Config *config_ = nullptr;
};

TEST_F(ParsedApiTest, CallableRegistrationEndsBeforeBinding)
{
    static constexpr plugin::CallableKind KIND {"test", 1U, [](plugin::QualifiedName) { return false; }};
    static constexpr auto DUPLICATE = KIND;
    EXPECT_TRUE(plugin::RegisterCallableKind(context_, KIND));
    EXPECT_FALSE(plugin::RegisterCallableKind(context_, DUPLICATE));
    EXPECT_FALSE(plugin::RegisterTransforms(context_, [](plugin::Transforms &) {
        ADD_FAILURE() << "Transforms must see checked declarations";
        return true;
    }));
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_CHECKED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
    static constexpr plugin::CallableKind LATE {"late", 1U, KIND.matches};
    EXPECT_FALSE(plugin::RegisterCallableKind(context_, LATE));
    EXPECT_FALSE(plugin::ImportNames(context_, [](std::string_view) { return true; }, "unused", {"name"}));
    EXPECT_TRUE(plugin::RegisterTransforms(context_, [](plugin::Transforms &plan) {
        EXPECT_FALSE(plan.SetImplicitParameters(LATE, {plan.types.Int()}));
        EXPECT_FALSE(plan.SetImplicitParameters(KIND, {}));
        EXPECT_FALSE(plan.SetImplicitParameters(KIND, {plugin::Type {}}));
        EXPECT_TRUE(plan.SetImplicitParameters(KIND, {plan.types.Int()}));
        EXPECT_FALSE(plan.SetImplicitParameters(KIND, {plan.types.Int()}));
        return true;
    }));
    EXPECT_FALSE(plugin::RegisterTransforms(context_, [](plugin::Transforms &) { return true; }));
}

TEST_F(ParsedApiTest, ParsedReturnEditIsBoundAndEmitted)
{
    auto *body = PickBody();
    ASSERT_NE(body, nullptr);
    size_t count = 0;
    auto **statements = api_->BlockStatementStatements(context_, body, &count);
    ASSERT_EQ(count, 2U);
    auto *original = api_->ReturnStatementArgument(context_, statements[1]);
    char name[] = "saved";
    auto *replacement = api_->CreateIdentifier2(context_, name, nullptr);
    ASSERT_NE(replacement, nullptr);
    api_->ReturnStatementSetArgument(context_, statements[1], replacement);
    EXPECT_EQ(api_->AstNodeParent(context_, original), nullptr);
    EXPECT_EQ(api_->AstNodeParent(context_, replacement), statements[1]);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
}

TEST_F(ParsedApiTest, SharedStatementFailsBeforeBinding)
{
    auto *body = PickBody();
    ASSERT_NE(body, nullptr);
    size_t count = 0;
    auto **statements = api_->BlockStatementStatements(context_, body, &count);
    ASSERT_EQ(count, 2U);
    api_->BlockStatementAddStatement(context_, body, statements[1]);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_BOUND);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
}

TEST_F(ParsedApiTest, BindingClosesSyntaxConstruction)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_BOUND);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_BOUND);
    EXPECT_EQ(api_->CreateBlockStatement(context_, nullptr, 0U), nullptr);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
}

class PublicApiRegressionTest : public ParsedApiTest {
protected:
    void SetUp() override
    {
        ASSERT_NO_FATAL_FAILURE(ParsedApiTest::SetUp());
        context_ = api_->ProceedToState(context_, ES2PANDA_STATE_CHECKED);
        ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
    }
};

TEST_F(PublicApiRegressionTest, TypedBodyRegistrationIsAtomicAndDeferred)
{
    bool emitted = false;
    auto transform = [&](plugin::Body const &body) {
        EXPECT_FALSE(emitted);
        emitted = true;
        EXPECT_EQ(body.ParameterCount(), 2U);
        EXPECT_EQ(body.InputCount(), 1U);
        EXPECT_EQ(body.Input(0).GetType(), body.ParameterAt(0).GetType());
        EXPECT_FALSE(body.Input(1));
        EXPECT_FALSE(body.AddInt32(body.Int32(1), {}));
        EXPECT_FALSE(body.Bind({}));
        bool ok = body.EmitSource({}, [&](plugin::Value result) {
            EXPECT_FALSE(body.EmitSource());
            EXPECT_FALSE(body.Bind(body.Int32(1)));
            return result;
        });
        EXPECT_FALSE(body.EmitSource());
        return ok;
    };
    auto install = [&](plugin::Transforms &plan) {
        plugin::Function pick;
        auto find = [&](plugin::Function fn) {
            if (fn.ParameterAt(0).Name() == "first" && fn.ParameterAt(1).Name() == "second") {
                pick = fn;
            }
        };
        for (auto module : plan.Modules()) {
            module.Visit(find, [](plugin::Call) {});
        }
        if (!pick) {
            return false;
        }
        EXPECT_FALSE(plan.TransformBody(pick, transform, {plugin::Local {}}));
        bool ok = plan.TransformBody(pick, transform, {pick.ParameterAt(0).Storage()});
        EXPECT_FALSE(plan.TransformBody(pick, transform));
        return ok;
    };
    EXPECT_FALSE(plugin::RegisterTransforms(context_, [&](plugin::Transforms &plan) {
        EXPECT_TRUE(install(plan));
        return false;
    }));
    ASSERT_TRUE(plugin::RegisterTransforms(context_, install));
    EXPECT_FALSE(emitted);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_TRUE(emitted);
}

TEST_F(PublicApiRegressionTest, RepeatedCheckRequestDoesNotRepeatSourceLint)
{
    auto *context = reinterpret_cast<public_lib::Context *>(context_);
    auto *source = SourceProgram();
    ASSERT_NE(source, nullptr);
    const auto &warnings = context->diagnosticEngine->GetDiagnosticStorage(util::DiagnosticType::WARNING);
    auto redundantCasts = [&warnings]() {
        return std::count_if(warnings.begin(), warnings.end(), [](const auto &warning) {
            return warning->GetId() == diagnostic::LINT_REDUNDANT_CAST.Id();
        });
    };
    ASSERT_EQ(redundantCasts(), 1);

    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_CHECKED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
    EXPECT_EQ(redundantCasts(), 1);
}

TEST_F(PublicApiRegressionTest, CheckedOptionalSelectors)
{
    auto *source = SourceProgram();
    ASSERT_NE(source, nullptr);
    auto *root = source->Ast();
    EXPECT_FALSE(root->IsAnyChild([](auto *node) { return node->IsChainExpression(); }));
    EXPECT_FALSE(root->IsAnyChild([](auto *node) {
        return node->IsIdentifier() && node->AsIdentifier()->Name() == "absentMember";
    }));
    EXPECT_TRUE(root->IsAnyChild([](auto *node) {
        return node->IsIdentifier() && node->AsIdentifier()->Name() == "length";
    }));
}

TEST_F(PublicApiRegressionTest, MaterializedClosureKeepsItsCallAsParent)
{
    auto *source = SourceProgram();
    ASSERT_NE(source, nullptr);
    auto *call = source->Ast()->FindChild([](ir::AstNode *node) {
        if (!node->IsCallExpression()) {
            return false;
        }
        const auto &args = node->AsCallExpression()->Arguments();
        return !args.empty() && args.back()->IsArrowFunctionExpression();
    });
    ASSERT_NE(call, nullptr);
    EXPECT_EQ(call->AsCallExpression()->TrailingLambda(), nullptr);
    EXPECT_EQ(call->AsCallExpression()->Arguments().back()->Parent(), call);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
}

TEST_F(PublicApiRegressionTest, CheckedClassCallReachesAssembly)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
}

class ReturnEditTest : public PublicApiRegressionTest {
protected:
    void SetUp() override
    {
        ASSERT_NO_FATAL_FAILURE(PublicApiRegressionTest::SetUp());
        body = PickBody();
        ASSERT_NE(body, nullptr);
        size_t count = 0;
        auto **statements = api_->BlockStatementStatements(context_, body, &count);
        ASSERT_EQ(count, 2U);
        returnStatement = statements[1];
        auto **declarators = api_->VariableDeclarationDeclarators(context_, statements[0], &count);
        ASSERT_EQ(count, 1U);
        auto *second = api_->VariableDeclaratorInit(context_, declarators[0]);
        replacement = second;
        ASSERT_NE(replacement, nullptr);
    }

    es2panda_AstNode *body = nullptr;
    es2panda_AstNode *returnStatement = nullptr;
    es2panda_AstNode *replacement = nullptr;
};

TEST_F(ReturnEditTest, CheckedReturnRejectsEditingBeforeAssembly)
{
    auto *original = api_->ReturnStatementArgument(context_, returnStatement);
    ASSERT_NE(original, replacement);
    api_->ReturnStatementSetArgument(context_, returnStatement, replacement);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
    EXPECT_EQ(api_->ReturnStatementArgument(context_, returnStatement), original);
    EXPECT_STREQ(api_->AstNodeDumpEtsSrcConst(context_, returnStatement), "return first;");
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(reinterpret_cast<public_lib::Context *>(context_)->output.empty());
}

TEST_F(ReturnEditTest, LoweredReturnRejectsEditingAndRemainsReadable)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_LOWERED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_LOWERED);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_CHECKED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_LOWERED);
    ASSERT_EQ(PickBody(), body);
    ASSERT_FALSE(HasErrorDiagnostic());
    auto *original = api_->ReturnStatementArgument(context_, returnStatement);
    ASSERT_NE(original, nullptr);
    ASSERT_STREQ(api_->AstNodeDumpEtsSrcConst(context_, returnStatement), "return first;");

    api_->ReturnStatementSetArgument(context_, returnStatement, replacement);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
    EXPECT_EQ(api_->ReturnStatementArgument(context_, returnStatement), original);
    EXPECT_STREQ(api_->AstNodeDumpEtsSrcConst(context_, returnStatement), "return first;");
}

TEST_F(PublicApiRegressionTest, BorrowedContextCannotRunAssembly)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_LOWERED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_LOWERED);
    auto *context = reinterpret_cast<public_lib::Context *>(context_);
    const std::vector<util::Plugin> plugins;
    auto const *previousPlugins = context->plugins;
    context->plugins = &plugins;
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    context->plugins = previousPlugins;

    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
    EXPECT_TRUE(context->output.empty());
    EXPECT_NE(PickBody(), nullptr);
}

TEST_F(PublicApiRegressionTest, AssembledContextCanReleaseCompilerMemory)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
    auto *context = reinterpret_cast<public_lib::Context *>(context_);
    ASSERT_FALSE(context->output.empty());

    api_->FreeCompilerPartMemory(context_);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_FALSE(context->output.empty());
    EXPECT_EQ(api_->ContextProgram(context_), nullptr);
    api_->FreeCompilerPartMemory(context_);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_FALSE(HasErrorDiagnostic());
}

TEST_F(ParsedApiTest, TypeArgumentArraysAreSnapshots)
{
    auto *first = api_->CreateETSUndefinedTypeIr(context_);
    auto *second = api_->CreateETSUndefinedTypeIr(context_);
    std::array<es2panda_AstNode *, 2> inputs {first, second};
    auto *args = api_->CreateTSTypeParameterInstantiation(context_, inputs.data(), inputs.size());
    ASSERT_NE(args, nullptr);
    inputs[0] = nullptr;
    size_t count = 0;
    auto **output = api_->TSTypeParameterInstantiationParamsConst(context_, args, &count);
    ASSERT_EQ(count, 2U);
    ASSERT_NE(output, nullptr);
    EXPECT_EQ(output[0], first);
    EXPECT_EQ(output[1], second);
    EXPECT_EQ(api_->AstNodeParent(context_, first), args);
    output[1] = nullptr;
    auto **again = api_->TSTypeParameterInstantiationParamsConst(context_, args, &count);
    ASSERT_EQ(count, 2U);
    ASSERT_NE(again, nullptr);
    EXPECT_EQ(again[1], second);
}

TEST_F(ParsedApiTest, BlockStatementArrayRoundTripsInOrder)
{
    auto *first = api_->CreateBlockStatement(context_, nullptr, 0U);
    auto *second = api_->CreateBlockStatement(context_, nullptr, 0U);
    ASSERT_NE(first, nullptr);
    ASSERT_NE(second, nullptr);
    ASSERT_NE(first, second);

    std::array<es2panda_AstNode *, 2> statements {first, second};
    auto *block = api_->CreateBlockStatement(context_, statements.data(), statements.size());
    ASSERT_NE(block, nullptr);
    size_t length = 0;
    auto *output = api_->BlockStatementStatements(context_, block, &length);
    ASSERT_EQ(length, statements.size());
    ASSERT_NE(output, nullptr);
    EXPECT_EQ(output[0], first);
    EXPECT_EQ(output[1], second);
    EXPECT_EQ(api_->AstNodeParent(context_, first), block);
    EXPECT_EQ(api_->AstNodeParent(context_, second), block);

    std::swap(output[0], output[1]);
    auto *again = api_->BlockStatementStatements(context_, block, &length);
    ASSERT_EQ(length, statements.size());
    ASSERT_NE(again, nullptr);
    EXPECT_EQ(again[0], first);
    EXPECT_EQ(again[1], second);
}

}  // namespace ark::es2panda::checker::test
