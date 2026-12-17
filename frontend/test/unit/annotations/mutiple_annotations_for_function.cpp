/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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
#include "assembly-program.h"
#include "test/unit/annotations/annotations_emit_test.h"

namespace ark::es2panda::compiler::test {

class MutipleAnnotationsforFunction : public AnnotationEmitTest {
public:
    MutipleAnnotationsforFunction() = default;

    ~MutipleAnnotationsforFunction() override = default;

    void RunAnnotationEmitTest(const std::string_view text)
    {
        auto program = GetCurrentProgram(text);
        ASSERT_NE(program, nullptr);

        CheckAnnotations(program.get());
        CheckFunctionAnnotations(program.get());
        CheckLiteralArrayTable(program.get());
    }

    void CheckAnnotations(pandasm::Program *program)
    {
        const std::string annoName0 = "dummy.Anno1";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotation0 = {
            {
                {"param", "1"},
            },
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName0, expectedAnnotation0);

        const std::string annoName1 = "dummy.Anno2";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotation1 = {
            {
                {"param", "dummy%%annotation-Anno2-param-2"},
            },
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName1, expectedAnnotation1);

        const std::string annoName2 = "dummy.Anno3";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotation2 = {
            {
                {"param", "dummy%%annotation-Anno3-param-3"},
            },
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName2, expectedAnnotation2);
    }

    void CheckFunctionAnnotations(pandasm::Program *program)
    {
        const std::string functionName1 = "dummy.foo:void;";
        const std::string functionName2 = "dummy.foo1:void;";
        const AnnotationMap expectedFuncAnnotations1 = {
            {"dummy.Anno1",
             {
                 {"value", "2"},
             }},
            {"dummy.Anno2",
             {
                 {"value", "dummy.foo:void;%%annotation-Anno2-value-0"},
             }},
            {"dummy.Anno3",
             {
                 {"param", "dummy.foo:void;%%annotation-Anno3-param-1"},
             }}};
        const AnnotationMap expectedFuncAnnotations2 = {{"dummy.Anno1",
                                                         {
                                                             {"value", "2"},
                                                         }}};
        AnnotationEmitTest::CheckFunctionAnnotations(program, functionName1, true, expectedFuncAnnotations1);
        AnnotationEmitTest::CheckFunctionAnnotations(program, functionName2, true, expectedFuncAnnotations2);
    }

    void CheckLiteralArrayTable(pandasm::Program *program)
    {
        ExpectedLiteralArrayTable expectedLiteralArrayTable = {
            {"dummy%%annotation-Anno2-param-2", {1U, 2U, 3U, 4U}},
            {"dummy%%annotation-Anno3-param-3", {1U, 2U}},
            {"dummy.foo:void;%%annotation-Anno2-value-0", {4U, 5U, 6U, 7U}},
            {"dummy.foo:void;%%annotation-Anno3-param-1", {1U, 2U}},
        };
        AnnotationEmitTest::CheckLiteralArrayTable(program, expectedLiteralArrayTable);
    }

private:
    NO_COPY_SEMANTIC(MutipleAnnotationsforFunction);
    NO_MOVE_SEMANTIC(MutipleAnnotationsforFunction);
};

TEST_F(MutipleAnnotationsforFunction, multiple_annotations_for_function)
{
    std::string_view text = R"(
        @interface Anno1 {
            param: int = 1
        }

        @interface Anno2 {
            param: int[] = [1, 2, 3, 4]
        }

        @interface Anno3 {
            param: int[] = [1, 2]
        }

        @Anno1(2)
        @Anno2([4, 5, 6, 7])
        @Anno3
        function foo() {}
        @Anno1(2)
        native function foo1(): void
    )";

    RunAnnotationEmitTest(text);
}

}  // namespace ark::es2panda::compiler::test