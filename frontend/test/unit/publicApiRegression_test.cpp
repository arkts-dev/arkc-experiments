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
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/statements/variableDeclarator.h"
#include "parser/program/program.h"
#include "public/es2panda_lib.h"
#include "public/public.h"
#include "test/utils/panda_executable_path_getter.h"
#include "util/diagnosticEngine.h"
#include "util/plugin.h"

#include <algorithm>
#include <array>
#include <filesystem>
#include <vector>

namespace ark::es2panda::checker::test {

class PublicApiRegressionTest : public testing::Test {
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
        context_ = api_->ProceedToState(context_, ES2PANDA_STATE_CHECKED);
        ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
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

TEST_F(PublicApiRegressionTest, ProgramRecheckDoesNotRepeatSourceLint)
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

    source->SetProgramModified(true);
    api_->AstNodeRecheck(context_, api_->ProgramAst(context_, api_->ContextProgram(context_)));

    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
    EXPECT_EQ(redundantCasts(), 1);
}

TEST_F(PublicApiRegressionTest, FailedProgramRecheckPreventsAssembly)
{
    auto *context = reinterpret_cast<public_lib::Context *>(context_);
    auto *source = SourceProgram();
    ASSERT_NE(source, nullptr);
    auto *declaration = source->Ast()->FindChild([](ir::AstNode *node) {
        return node->IsVariableDeclarator();
    });
    ASSERT_NE(declaration, nullptr);
    auto *invalid = context->allocator->New<ir::StringLiteral>(util::StringView {"not an int"});
    invalid->SetParent(declaration);
    declaration->AsVariableDeclarator()->SetInit(invalid);
    source->SetProgramModified(true);

    api_->AstNodeRecheck(context_, api_->ProgramAst(context_, api_->ContextProgram(context_)));
    EXPECT_TRUE(context->diagnosticEngine->IsAnyError());
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(context->output.empty());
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

TEST_F(PublicApiRegressionTest, RebindClassCall)
{
    auto *source = SourceProgram();
    ASSERT_NE(source, nullptr);
    source->SetProgramModified(true);

    api_->AstNodeRecheck(context_, api_->ProgramAst(context_, api_->ContextProgram(context_)));
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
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
        replacement = api_->AstNodeClone(context_, second, returnStatement);
        ASSERT_NE(replacement, nullptr);
    }

    es2panda_AstNode *body = nullptr;
    es2panda_AstNode *returnStatement = nullptr;
    es2panda_AstNode *replacement = nullptr;
};

TEST_F(ReturnEditTest, CheckedReturnCanBeEditedAndRechecked)
{
    api_->ReturnStatementSetArgument(context_, returnStatement, replacement);
    ASSERT_EQ(api_->ReturnStatementArgument(context_, returnStatement), replacement);
    api_->AstNodeRecheck(context_, replacement);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_CHECKED);
    ASSERT_FALSE(HasErrorDiagnostic());
    EXPECT_STREQ(api_->AstNodeDumpEtsSrcConst(context_, returnStatement), "return second;");
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ASM_GENERATED);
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

TEST_F(PublicApiRegressionTest, LoweredSubtreeRejectsRecheck)
{
    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_LOWERED);
    ASSERT_EQ(api_->ContextState(context_), ES2PANDA_STATE_LOWERED);
    auto *body = PickBody();
    ASSERT_NE(body, nullptr);
    size_t count = 0;
    auto **statements = api_->BlockStatementStatements(context_, body, &count);
    ASSERT_EQ(count, 2U);
    auto *returnStatement = statements[1];
    auto *argument = api_->ReturnStatementArgument(context_, returnStatement);
    ASSERT_NE(argument, nullptr);
    ASSERT_FALSE(HasErrorDiagnostic());

    api_->AstNodeRecheck(context_, argument);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(HasErrorDiagnostic());
    EXPECT_EQ(api_->ReturnStatementArgument(context_, returnStatement), argument);
    EXPECT_STREQ(api_->AstNodeDumpEtsSrcConst(context_, returnStatement), "return first;");

    context_ = api_->ProceedToState(context_, ES2PANDA_STATE_ASM_GENERATED);
    EXPECT_EQ(api_->ContextState(context_), ES2PANDA_STATE_ERROR);
    EXPECT_TRUE(reinterpret_cast<public_lib::Context *>(context_)->output.empty());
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

TEST_F(PublicApiRegressionTest, BlockStatementArrayRoundTripsInOrder)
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
}

}  // namespace ark::es2panda::checker::test
