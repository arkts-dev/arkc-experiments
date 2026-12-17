/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include <gtest/gtest.h>
#include <string>
#include <utility>
#include <vector>
#include "assembly-literals.h"
#include "assembly-program.h"
#include "test/unit/annotations/annotations_emit_test.h"
#include "test/utils/asm_test.h"

namespace ark::es2panda::compiler::test {

namespace {

using namespace ::test::utils::literals;  // NOLINT
// In case of an error, the test will display the actual initialization list,
// which you need to copy and paste to update the variable value.
// NOLINTNEXTLINE (cert-err58-cpp)
pandasm::Program::LiteralArrayTableT const EXPECTED_LITERAL_ARRAY = {
    {"dummy%%annotation-ClassAuthor-color-5",
     LA({{0x0_LT, 2_U8}, {0x2_LT, 0_U32}, {0x0_LT, 2_U8}, {0x2_LT, 1_U32}})},
    {"dummy%%annotation-ClassAuthor-wide-9", LA({{0x0_LT, 6_U8}, {0x6_LT, 4294967297_U64}})},
    {"dummy%%annotation-ClassAuthor-reviewers-6",
     LA({{0x0_LT, 5_U8}, {0x5_LT, "Bob"}, {0x0_LT, 5_U8}, {0x5_LT, "Jim"}, {0x0_LT, 5_U8}, {0x5_LT, "Tom"}})},
    {"dummy%%annotation-ClassAuthor-reviewersAge-7", LA({{0x0_LT, 4_U8},
                                                              {0x4_LT, 18.000000},
                                                              {0x0_LT, 4_U8},
                                                              {0x4_LT, 21.000000},
                                                              {0x0_LT, 4_U8},
                                                              {0x4_LT, 32.000000}})},
    {"dummy%%annotation-ClassAuthor-testBools-8",
     LA({{0x0_LT, 1_U8}, {0x1_LT, false}, {0x0_LT, 1_U8}, {0x1_LT, true}, {0x0_LT, 1_U8}, {0x1_LT, false}})},
    {"dummy.MyClass%%annotation-ClassAuthor-color-10",
     LA({{0x0_LT, 2_U8}, {0x2_LT, 0_U32}, {0x0_LT, 2_U8}, {0x2_LT, 1_U32}})},
    {"dummy.MyClass%%annotation-ClassAuthor-wide-14", LA({{0x0_LT, 6_U8}, {0x6_LT, 4294967297_U64}})},
    {"dummy.MyClass%%annotation-ClassAuthor-reviewers-11",
     LA({{0x0_LT, 5_U8}, {0x5_LT, "Bob"}, {0x0_LT, 5_U8}, {0x5_LT, "Jim"}, {0x0_LT, 5_U8}, {0x5_LT, "Tom"}})},
    {"dummy.MyClass%%annotation-ClassAuthor-reviewersAge-12", LA({{0x0_LT, 4_U8},
                                                            {0x4_LT, 18.000000},
                                                            {0x0_LT, 4_U8},
                                                            {0x4_LT, 21.000000},
                                                            {0x0_LT, 4_U8},
                                                            {0x4_LT, 32.000000}})},
    {"dummy.MyClass%%annotation-ClassAuthor-testBools-13",
     LA({{0x0_LT, 1_U8}, {0x1_LT, false}, {0x0_LT, 1_U8}, {0x1_LT, true}, {0x0_LT, 1_U8}, {0x1_LT, false}})},
    {"dummy.MyClass.foo:void;%%annotation-ClassAuthor-color-0",
     LA({{0x0_LT, 2_U8}, {0x2_LT, 0_U32}, {0x0_LT, 2_U8}, {0x2_LT, 1_U32}})},
    {"dummy.MyClass.foo:void;%%annotation-ClassAuthor-wide-4", LA({{0x0_LT, 6_U8}, {0x6_LT, 4294967297_U64}})},
    {"dummy.MyClass.foo:void;%%annotation-ClassAuthor-reviewers-1",
     LA({{0x0_LT, 5_U8}, {0x5_LT, "Bob"}, {0x0_LT, 5_U8}, {0x5_LT, "Jim"}, {0x0_LT, 5_U8}, {0x5_LT, "Tom"}})},
    {"dummy.MyClass.foo:void;%%annotation-ClassAuthor-reviewersAge-2", LA({{0x0_LT, 4_U8},
                                                                     {0x4_LT, 18.000000},
                                                                     {0x0_LT, 4_U8},
                                                                     {0x4_LT, 21.000000},
                                                                     {0x0_LT, 4_U8},
                                                                     {0x4_LT, 32.000000}})},
    {"dummy.MyClass.foo:void;%%annotation-ClassAuthor-testBools-3",
     LA({{0x0_LT, 1_U8}, {0x1_LT, false}, {0x0_LT, 1_U8}, {0x1_LT, true}, {0x0_LT, 1_U8}, {0x1_LT, false}})},
};

}  // namespace

class StandardEmitTest : public AnnotationEmitTest {
public:
    StandardEmitTest() = default;

    ~StandardEmitTest() override = default;

    void RunAnnotationEmitTest(const std::string_view text)
    {
        auto program = GetCurrentProgram(text);
        ASSERT_NE(program, nullptr);

        CheckAnnotations(program.get());
        CheckClassAnnotations(program.get());
        CheckFunctionAnnotations(program.get());
        CheckLiteralArrayTable(program.get());
    }

    void CheckAnnotations(pandasm::Program *program)
    {
        ASSERT_NE(program, nullptr);
        const std::string annoName = "dummy.ClassAuthor";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotations = {
            {"authorName", "Jim"},
            {"authorAge", "35.000000"},
            {"testBool", "0"},
            {"favorColor", "1"},
            {"color", "dummy%%annotation-ClassAuthor-color-5"},
            {"reviewers", "dummy%%annotation-ClassAuthor-reviewers-6"},
            {"reviewersAge", "dummy%%annotation-ClassAuthor-reviewersAge-7"},
            {"testBools", "dummy%%annotation-ClassAuthor-testBools-8"},
            {"wide", "dummy%%annotation-ClassAuthor-wide-9"},
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName, expectedAnnotations);
    }

    void CheckClassAnnotations(pandasm::Program *program)
    {
        ASSERT_NE(program, nullptr);
        const std::string recordName = "dummy.MyClass";
        const AnnotationMap expectedClassAnnotations = {
            {"dummy.ClassAuthor",
             {
                 {"authorName", "Jim"},
                 {"authorAge", "35.000000"},
                 {"testBool", "0"},
                 {"favorColor", "1"},
                 {"color", "dummy.MyClass%%annotation-ClassAuthor-color-10"},
                 {"reviewers", "dummy.MyClass%%annotation-ClassAuthor-reviewers-11"},
                 {"reviewersAge", "dummy.MyClass%%annotation-ClassAuthor-reviewersAge-12"},
                 {"testBools", "dummy.MyClass%%annotation-ClassAuthor-testBools-13"},
                 {"wide", "dummy.MyClass%%annotation-ClassAuthor-wide-14"},
             }},
        };
        AnnotationEmitTest::CheckRecordAnnotations(program, recordName, expectedClassAnnotations);
    }

    void CheckFunctionAnnotations(pandasm::Program *program)
    {
        ASSERT_NE(program, nullptr);
        const std::string functionName = "dummy.MyClass.foo:void;";
        const AnnotationMap expectedFuncAnnotations = {
            {"dummy.ClassAuthor",
             {
                 {"wide", "dummy.MyClass.foo:void;%%annotation-ClassAuthor-wide-4"},
                 {"color", "dummy.MyClass.foo:void;%%annotation-ClassAuthor-color-0"},
                 {"testBools", "dummy.MyClass.foo:void;%%annotation-ClassAuthor-testBools-3"},
                 {"reviewers", "dummy.MyClass.foo:void;%%annotation-ClassAuthor-reviewers-1"},
                 {"favorColor", "1"},
                 {"testBool", "0"},
                 {"reviewersAge", "dummy.MyClass.foo:void;%%annotation-ClassAuthor-reviewersAge-2"},
                 {"authorAge", "35.000000"},
                 {"authorName", "Jim"},
             }},
        };
        AnnotationEmitTest::CheckFunctionAnnotations(program, functionName, false, expectedFuncAnnotations);
    }

    void CheckLiteralArrayTable(pandasm::Program *program)
    {
        ASSERT_NE(program, nullptr);
        ExpectLiteralArrayTable(program, EXPECTED_LITERAL_ARRAY);
    }

private:
    NO_COPY_SEMANTIC(StandardEmitTest);
    NO_MOVE_SEMANTIC(StandardEmitTest);
};

TEST_F(StandardEmitTest, standard_test)
{
    std::string_view text = R"(
        enum Color{RED, BLUE, GREEN}

        @interface ClassAuthor {
        authorName: string = "Jim"
        authorAge: number = 35
        testBool: boolean = false
        favorColor: Color = Color.BLUE
        color: Color[] = [Color.RED, Color.BLUE]
        reviewers: string[] = ["Bob", "Jim", "Tom"]
        reviewersAge: number[] = [18, 21, 32]
        testBools: boolean[] = [false, true, false]
        wide: long[] = [4294967297]
    }
    @ClassAuthor()
    class MyClass {
        @ClassAuthor()
        foo() {}
    })";

    RunAnnotationEmitTest(text);
}

}  // namespace ark::es2panda::compiler::test
