/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "test/utils/asm_test.h"

#include <algorithm>
#include <gtest/gtest.h>
#include <string_view>

class NameManglingAsmTest : public ::test::utils::AsmTest {
public:
    void CheckUsingFunctionInstanceTable(std::string_view input, std::string_view expectedName)
    {
        SetCurrentProgram(input);

        auto result = GetFunction(expectedName, program_->functionInstanceTable);
        ASSERT_NE(result, nullptr);
    }

    void CheckUsingRecordTable(std::string_view input, std::string_view expectedName)
    {
        SetCurrentProgram(input);

        auto result = GetRecord(expectedName, program_);
        ASSERT_NE(result, nullptr);
    }

    void CheckPropertyUsingRecordTable(std::string_view input, std::string_view expectedRecordName,
                                       [[maybe_unused]] std::string_view expectedPropName)
    {
        SetCurrentProgram(input);

        auto result = GetRecord(expectedRecordName, program_);
        ASSERT_NE(result, nullptr);

        bool found = false;
        for (auto &it : result->fieldList) {
            std::string name = expectedRecordName.data() + std::string(".") + it.name;
            if (name == expectedPropName) {
                found = true;
                break;
            }
        }

        ASSERT_NE(found, false);
    }
};

TEST_F(NameManglingAsmTest, ModuleRecord)
{
    SetCurrentProgram(R"(
        export function render(): int { return 1; }
        export class Button {}
    )");

    auto *module = GetRecord("dummy", program_);
    ASSERT_NE(module, nullptr);
    EXPECT_NE(module->metadata->GetAccessFlags() & ark::ACC_MODULE, 0U);
    EXPECT_NE(GetRecord("dummy.Button", program_), nullptr);
    EXPECT_NE(GetFunction("dummy.render:i32;", program_->functionStaticTable), nullptr);
}

TEST_F(NameManglingAsmTest, ExplicitModuleName)
{
    SetCurrentProgram(R"(
        module my.component;
        export function render(): int { return 1; }
        export class Button {}
    )");

    auto *module = GetRecord("my.component", program_);
    ASSERT_NE(module, nullptr);
    EXPECT_NE(module->metadata->GetAccessFlags() & ark::ACC_MODULE, 0U);
    EXPECT_NE(GetRecord("my.component.Button", program_), nullptr);
    EXPECT_NE(GetFunction("my.component.render:i32;", program_->functionStaticTable), nullptr);
    EXPECT_EQ(GetRecord("dummy", program_), nullptr);
}

TEST_F(NameManglingAsmTest, asyncFunctionNameGen)
{
    std::string_view input = R"(
      async function TestFunc0() { await Promise.resolve(0); }
      async function TestFunc1(i: int | undefined) {}
      async function TestFunc2(i: int | undefined, j: number | undefined) {}
    )";

    SetCurrentProgram(input);

    auto result0 = GetFunction("dummy.TestFunc0:std.core.Promise;", program_->functionStaticTable);
    ASSERT_NE(result0, nullptr);
    EXPECT_TRUE(std::any_of(result0->ins.begin(), result0->ins.end(), [](auto const &ins) {
        return ins.opcode == ark::pandasm::Opcode::ETS_ASYNC_AWAIT;
    }));

    auto result1 =
        GetFunction("dummy.TestFunc1:std.core.Int;std.core.Promise;", program_->functionStaticTable);
    ASSERT_NE(result1, nullptr);

    auto result2 = GetFunction("dummy.TestFunc2:std.core.Int;std.core.Double;std.core.Promise;",
                               program_->functionStaticTable);
    ASSERT_NE(result2, nullptr);
}

TEST_F(NameManglingAsmTest, asyncMethodNameGen)
{
    std::string_view input = R"(
        class TestClass {
            async testMethod0() {}
            async testMethod1(i: int | undefined) {}
            async testMethod2(i: int | undefined, j: number | undefined) {}
        }
    )";

    CheckUsingFunctionInstanceTable(input, "dummy.TestClass.testMethod0:std.core.Promise;");
    CheckUsingFunctionInstanceTable(input, "dummy.TestClass.testMethod1:std.core.Int;std.core.Promise;");
    CheckUsingFunctionInstanceTable(
        input, "dummy.TestClass.testMethod2:std.core.Int;std.core.Double;std.core.Promise;");
}

TEST_F(NameManglingAsmTest, interfaceGetterNameGen)
{
    std::string_view input = R"(
        interface TestInterface {
            get testMember() : string;
        }
    )";

    std::string_view expectedGeneratedName = "dummy.TestInterface.%%get-testMember:std.core.String;";

    CheckUsingFunctionInstanceTable(input, expectedGeneratedName);
}

TEST_F(NameManglingAsmTest, classGetterNameGen)
{
    std::string_view input = R"(
        class TestClass {
            get testMember(): string {
                return "hello world";
            }
        }
    )";

    std::string_view expectedGeneratedName = "dummy.TestClass.%%get-testMember:std.core.String;";

    CheckUsingFunctionInstanceTable(input, expectedGeneratedName);
}

TEST_F(NameManglingAsmTest, propertyNameGen)
{
    std::string_view input = R"(
        interface TestInterface {
            testMember: String;
        }

        class TestClass implements TestInterface {
            testMember = "Hello world";
        }
    )";

    SetCurrentProgram(input);
    std::string_view expectedRecordName = "dummy.TestClass";
    std::string_view expectedPropName = "dummy.TestClass.testMember";
    CheckPropertyUsingRecordTable(input, expectedRecordName, expectedPropName);
}

TEST_F(NameManglingAsmTest, interfaceSetterNameGen)
{
    std::string_view input = R"(
        interface TestInterface {
            set testMember(a0: String)
        }
    )";

    std::string_view expectedGeneratedName = "dummy.TestInterface.%%set-testMember:std.core.String;void;";
    CheckUsingFunctionInstanceTable(input, expectedGeneratedName);
}

TEST_F(NameManglingAsmTest, classSetterNameGen)
{
    std::string_view input = R"(
        interface TestClass {
            set testMember(a0: String)
        }
    )";

    std::string_view expectedGeneratedName = "dummy.TestClass.%%set-testMember:std.core.String;void;";
    CheckUsingFunctionInstanceTable(input, expectedGeneratedName);
}

TEST_F(NameManglingAsmTest, lambdaNameGen)
{
    std::string_view input = R"(
        let lambdaFunc = (): void => {}
    )";

    std::string_view expectedGeneratedName = "dummy.%%lambda-lambda_invoke-0";
    CheckUsingRecordTable(input, expectedGeneratedName);
}

static bool ReferencesMember(ark::pandasm::Function const &function, std::string_view member)
{
    for (auto const &instruction : function.ins) {
        for (size_t i = 0; i < instruction.IDSize(); ++i) {
            if (instruction.GetID(i) == member) {
                return true;
            }
        }
    }
    return false;
}

TEST_F(NameManglingAsmTest, unionCallsReferenceRealDeclarations)
{
    std::string_view input = R"(
        class TestClassA {
          propMethod(): void {
            console.log("hello world");
          }
        }

        class TestClassB {
          propMethod(): void {
            console.log("hello world");
          }
        }

        function foo(a0: TestClassA | TestClassB) {
          a0.propMethod();
        }

        let myVar = new TestClassA()

        foo(myVar)
    )";

    SetCurrentProgram(input);
    ASSERT_EQ(GetRecord("dummy.%%union_prop-TestClassA|TestClassB", program_), nullptr);
    ASSERT_NE(GetFunction("dummy.TestClassA.propMethod:void;", program_->functionInstanceTable), nullptr);
    ASSERT_NE(GetFunction("dummy.TestClassB.propMethod:void;", program_->functionInstanceTable), nullptr);
    auto caller = std::find_if(program_->functionStaticTable.begin(), program_->functionStaticTable.end(),
                               [](auto const &entry) { return entry.first.find("dummy.foo:") == 0; });
    ASSERT_NE(caller, program_->functionStaticTable.end());
    EXPECT_TRUE(ReferencesMember(caller->second, "dummy.TestClassA.propMethod:void;"));
    EXPECT_TRUE(ReferencesMember(caller->second, "dummy.TestClassB.propMethod:void;"));
}

TEST_F(NameManglingAsmTest, unionPropertiesReferenceRealDeclarations)
{
    std::string_view input = R"(
        class TestClass {
          testMethod(): void {
            console.log("hello world")
          }
        }

        class TestClassA {
          prop = new TestClass()
        }

        class TestClassB {
          prop = new TestClass()
        }

        function foo(a0: TestClassA | TestClassB) {
          let tmpVar = a0.prop
          tmpVar.testMethod()
        }

        let myVar = new TestClassA()

        foo(myVar)
    )";

    CheckPropertyUsingRecordTable(input, "dummy.TestClassA", "dummy.TestClassA.prop");
    CheckPropertyUsingRecordTable(input, "dummy.TestClassB", "dummy.TestClassB.prop");
    ASSERT_EQ(GetRecord("dummy.%%union_prop-TestClassA|TestClassB", program_), nullptr);
    auto caller = std::find_if(program_->functionStaticTable.begin(), program_->functionStaticTable.end(),
                               [](auto const &entry) { return entry.first.find("dummy.foo:") == 0; });
    ASSERT_NE(caller, program_->functionStaticTable.end());
    EXPECT_TRUE(ReferencesMember(caller->second, "dummy.TestClassA.prop"));
    EXPECT_TRUE(ReferencesMember(caller->second, "dummy.TestClassB.prop"));
}


TEST_F(NameManglingAsmTest, ExportedDeclarationsEmitOrdinaryRecords)
{
    SetCurrentProgram(R"(
        export class ExportedClass {}
        export interface ExportedInterface { read(): int; }
        export function make(): ExportedInterface { return {read: () => 1}; }
    )");
    ASSERT_NE(GetRecord("dummy.ExportedClass", program_), nullptr);
    ASSERT_NE(GetRecord("dummy.ExportedInterface", program_), nullptr);
    EXPECT_EQ(GetRecord("dummy.%%partial-ExportedClass", program_), nullptr);
    EXPECT_EQ(GetRecord("dummy.%%partial-ExportedInterface", program_), nullptr);
}
