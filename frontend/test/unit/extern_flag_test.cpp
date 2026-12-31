/**
 * Copyright (c) 2025 - 2026 Huawei Device Co., Ltd.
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

#include "assembler/assembly-program.h"
#include "test/utils/asm_test.h"

#include <array>
#include <filesystem>
#include <fstream>
#include <gmock/gmock.h>
#include <gtest/gtest.h>
#include <iterator>
#include <string>
#include <string_view>

namespace ark::es2panda::compiler::test {

MATCHER_P(ExternAttribute, flag, "")  // NOLINT (misc-non-private-member-variables-in-classes)
{
    bool value = arg.metadata->GetAttribute("external");
    *result_listener << "'external' attribute is " << value;
    return value == flag;
}

class DeclareTest : public ::test::utils::AsmTest {
protected:
    void CompileDeclaration(std::string_view src)
    {
        std::array args {ES2PANDA_BIN_PATH};
        program_ = GetProgram({args.data(), args.size()}, "api.d.ets", src);
    }

    void CheckFunctionExternalFlag(std::string functionName, bool isStatic = false)
    {
        ASSERT_NE(program_, nullptr);
        using ::testing::Contains, ::testing::Pair;
        auto const matcher = Contains(Pair(std::move(functionName), ExternAttribute(true)));
        if (isStatic) {
            EXPECT_THAT(program_->functionStaticTable, matcher);
        } else {
            EXPECT_THAT(program_->functionInstanceTable, matcher);
        }
    }

    void CheckRecordNotExists(std::string name)
    {
        ASSERT_NE(program_, nullptr);
        using ::testing::Contains, ::testing::Pair, ::testing::Not, ::testing::Key;
        EXPECT_THAT(program_->recordTable, Not(Contains(Key(std::move(name)))));
    }
};

// === Function ===
TEST_F(DeclareTest, function_without_overloads_0)
{
    CompileDeclaration(R"(
        function foo(tmp: double): string
    )");
    CheckFunctionExternalFlag("api.foo:f64;std.core.String;", true);
}

TEST_F(DeclareTest, function_with_overloads_0)
{
    CompileDeclaration(R"(
        function foo(tmp?: double): string
    )");
    CheckFunctionExternalFlag("api.foo:std.core.Double;std.core.String;", true);
}

TEST_F(DeclareTest, ImportedMembersAreExternal)
{
    const auto file = (std::filesystem::path(__FILE__).parent_path() / "extern_consumer.ets").string();
    std::ifstream source(file);
    ASSERT_TRUE(source.good());
    std::string text {std::istreambuf_iterator<char>(source), std::istreambuf_iterator<char>()};
    std::array args {ES2PANDA_BIN_PATH, "--gen-stdlib=false"};
    program_ = GetProgram({args.data(), args.size()}, file, text);
    CheckFunctionExternalFlag("extern_api.MyClass.foo:std.core.Int;std.core.String;");
    CheckFunctionExternalFlag("extern_api.MyInterface.foo:std.core.Int;void;");
    CheckFunctionExternalFlag("extern_api.WithStaticField.<ctor>:void;");
    CheckFunctionExternalFlag("extern_api.Explicit.<ctor>:void;");
    CheckFunctionExternalFlag("extern_api.WithParameter.<ctor>:std.core.String;void;");
    EXPECT_EQ(program_->functionInstanceTable.count("extern_api.MyClass.<ctor>:void;"), 0U);
    using ::testing::Contains, ::testing::Pair;
    EXPECT_THAT(program_->functionInstanceTable,
                Contains(Pair("extern_consumer.%%literal-extern_api%2EOptions.<ctor>:void;", ExternAttribute(false))));
    CheckRecordNotExists("extern_api.extern_api$Options$ObjectLiteral");
    CheckRecordNotExists("extern_api.%%literal-extern_api%2EOptions");
}

TEST_F(DeclareTest, namespace_0)
{
    CompileDeclaration(R"(
        namespace A {
        }
    )");
    CheckRecordNotExists("api.A");
}

}  // namespace ark::es2panda::compiler::test
