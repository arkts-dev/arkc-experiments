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
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "parser/program/program.h"
#include "public/include/arkts/plugin.h"
#include "public/public.h"
#include "test/utils/asm_test.h"

#include <algorithm>
#include <array>
#include <filesystem>

namespace ark::es2panda::checker::test {

class PublicApiRegressionTest : public ::test::utils::AsmTest {
protected:
    static void Compile(util::Plugin plugin)
    {
        const auto path = (std::filesystem::path(__FILE__).parent_path() / "public_api_input.ets").string();
        std::array args {ES2PANDA_BIN_PATH, "--thread=0", "--simultaneous", "--ets-semantic-lint=true", path.c_str()};
        std::vector<util::Plugin> plugins;
        plugins.emplace_back(std::move(plugin));
        ASSERT_NE(GetProgram({args.data(), args.size()}, path, {}, std::move(plugins)), nullptr);
    }
};

TEST_F(PublicApiRegressionTest, CallableRegistrationEndsBeforeBinding)
{
    static constexpr plugin::CallableKind KIND {"test", 1U, [](plugin::QualifiedName) { return false; }};
    static constexpr auto DUPLICATE = KIND;
    static constexpr plugin::CallableKind LATE {"late", 1U, KIND.matches};
    util::Plugin hooks;
    hooks.afterParse = [](plugin::Context *context) {
        EXPECT_TRUE(plugin::RegisterCallableKind(context, KIND));
        EXPECT_FALSE(plugin::RegisterCallableKind(context, DUPLICATE));
        EXPECT_FALSE(plugin::RegisterTransforms(context, [](plugin::Transforms &) {
            ADD_FAILURE() << "Transforms must see checked declarations";
            return true;
        }));
    };
    bool registered = false;
    hooks.afterCheck = [&](plugin::Context *context) {
        EXPECT_FALSE(plugin::RegisterCallableKind(context, LATE));
        EXPECT_FALSE(plugin::RequireModule(context, [](std::string_view) { return true; }, "unused"));
        EXPECT_FALSE(plugin::ImportNames(context, [](std::string_view) { return true; }, "unused", {"name"}));
        registered = plugin::RegisterTransforms(context, [](plugin::Transforms &plan) {
            EXPECT_FALSE(plan.RequiredModule("unused"));
            EXPECT_FALSE(plan.SetImplicitParameters(LATE, {plan.types.Int()}));
            EXPECT_FALSE(plan.SetImplicitParameters(KIND, {}));
            EXPECT_FALSE(plan.SetImplicitParameters(KIND, {plugin::Type {}}));
            EXPECT_TRUE(plan.SetImplicitParameters(KIND, {plan.types.Int()}));
            EXPECT_FALSE(plan.SetImplicitParameters(KIND, {plan.types.Int()}));
            return true;
        });
        EXPECT_FALSE(plugin::RegisterTransforms(context, [](plugin::Transforms &) { return true; }));
    };
    Compile(std::move(hooks));
    EXPECT_TRUE(registered);
}

TEST_F(PublicApiRegressionTest, FailedHookStopsCompilation)
{
    std::array args {ES2PANDA_BIN_PATH, "--thread=0", "--extension=ets"};
    bool parsed = false;
    std::vector<util::Plugin> plugins(1);
    plugins.front().afterParse = [&](plugin::Context *context) {
        parsed = true;
        plugin::Fail(context, "Rejected by test plugin");
    };
    plugins.front().afterCheck = [](plugin::Context *) { ADD_FAILURE() << "Compilation continued after failure"; };
    EXPECT_EQ(GetProgram({args.data(), args.size()}, "failed.ets", "function main() {}", std::move(plugins)), nullptr);
    EXPECT_TRUE(parsed);
}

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
    util::Plugin hooks;
    hooks.afterCheck = [&](plugin::Context *context) {
        EXPECT_FALSE(plugin::RegisterTransforms(context, [&](plugin::Transforms &plan) {
            EXPECT_TRUE(install(plan));
            return false;
        }));
        ASSERT_TRUE(plugin::RegisterTransforms(context, install));
        EXPECT_FALSE(emitted);
    };
    Compile(std::move(hooks));
    EXPECT_TRUE(emitted);
}

TEST_F(PublicApiRegressionTest, CheckedHookPreservesSourceArgumentsAndRunsOnce)
{
    size_t visits = 0;
    util::Plugin hooks;
    hooks.afterCheck = [&](public_lib::Context *ctx) {
        ++visits;
        const auto &warnings = ctx->diagnosticEngine->GetDiagnosticStorage(util::DiagnosticType::WARNING);
        EXPECT_EQ(std::count_if(warnings.begin(), warnings.end(), [](const auto &warning) {
            return warning->GetId() == diagnostic::LINT_REDUNDANT_CAST.Id();
        }), 1);

        const auto &inputs = ctx->parserProgram->GetExternalDecls()->Direct();
        ASSERT_EQ(inputs.size(), 1U);
        auto *root = inputs.begin()->second->Ast();
        EXPECT_TRUE(root->IsAnyChild([](auto *node) { return node->IsChainExpression(); }));
        auto *call = root->FindChild([](auto *node) {
            return node->IsCallExpression() && node->AsCallExpression()->TrailingLambda() != nullptr;
        });
        ASSERT_NE(call, nullptr);
        EXPECT_EQ(call->AsCallExpression()->TrailingLambda()->Parent(), call);
        EXPECT_EQ(call->AsCallExpression()->Arguments().size(), 1U);
    };
    Compile(std::move(hooks));
    EXPECT_EQ(visits, 1U);
}

}  // namespace ark::es2panda::checker::test
