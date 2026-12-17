/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

class MutipleAnnotationsforClass : public AnnotationEmitTest {
public:
    MutipleAnnotationsforClass() = default;

    ~MutipleAnnotationsforClass() override = default;

    void RunAnnotationEmitTest(const std::string_view text)
    {
        auto program = GetCurrentProgram(text);
        ASSERT_NE(program, nullptr);

        CheckAnnotations(program.get());
        CheckClassAnnotations(program.get());
        CheckLiteralArrayTable(program.get());
    }

    void CheckAnnotations(pandasm::Program *program)
    {
        const std::string annoName = "dummy.Anno2";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotations = {
            {
                {"favorColor", "1"},
                {"color", "dummy%%annotation-Anno2-color-0"},
                {"reviewers", "dummy%%annotation-Anno2-reviewers-1"},
            },
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName, expectedAnnotations);
    }

    void CheckClassAnnotations(pandasm::Program *program)
    {
        const std::string recordName = "dummy.A";
        const AnnotationMap expectedClassAnnotations = {
            {"dummy.Anno1",
             {
                 {"authorName", "Mike"},
                 {"authorAge", "18.000000"},
                 {"testBool", "1"},
             }},
            {"dummy.Anno2",
             {
                 {"favorColor", "1"},
                 {"color", "dummy.A%%annotation-Anno2-color-2"},
                 {"reviewers", "dummy.A%%annotation-Anno2-reviewers-3"},
             }},
            {"dummy.Anno3",
             {
                 {"reviewersAge", "dummy.A%%annotation-Anno3-reviewersAge-4"},
                 {"testBools", "dummy.A%%annotation-Anno3-testBools-5"},
                 {"values", "dummy.A%%annotation-Anno3-values-6"},
             }},
        };
        AnnotationEmitTest::CheckRecordAnnotations(program, recordName, expectedClassAnnotations);
    }

    void CheckLiteralArrayTable(pandasm::Program *program)
    {
        ExpectedLiteralArrayTable const expectedLiteralArrayTable = {
            {"dummy%%annotation-Anno2-color-0", {COLOR_0, COLOR_1}},
            {"dummy%%annotation-Anno2-reviewers-1", {"Bob", "Jim", "Tom"}},
            {"dummy.A%%annotation-Anno2-color-2", {COLOR_0, COLOR_1}},
            {"dummy.A%%annotation-Anno2-reviewers-3", {"Bob", "Jim", "Tom"}},
            {"dummy.A%%annotation-Anno3-reviewersAge-4", {REVIEWER_AGE_19, REVIEWER_AGE_20, REVIEWER_AGE_24}},
            {"dummy.A%%annotation-Anno3-testBools-5", {true, true, true}},
            {"dummy.A%%annotation-Anno3-values-6", {VALUE_9, VALUE_8, VALUE_7}},
        };
        AnnotationEmitTest::CheckLiteralArrayTable(program, expectedLiteralArrayTable);
    }

private:
    NO_COPY_SEMANTIC(MutipleAnnotationsforClass);
    NO_MOVE_SEMANTIC(MutipleAnnotationsforClass);
};

TEST_F(MutipleAnnotationsforClass, mutiple_annotations_for_class)
{
    std::string_view text = R"(
        enum Color{RED, BLUE, GREEN}

        @interface Anno1 {
            authorName: string
            authorAge: number
            testBool: boolean
        }

        @interface Anno2 {
            favorColor: Color = Color.BLUE
            color: Color[] = [Color.RED, Color.BLUE]
            reviewers: string[] = ["Bob", "Jim", "Tom"]
        }

        @interface Anno3 {
            reviewersAge: number[]
            testBools: boolean[]
            values: number[]
        }

        @Anno1({
            authorName: "Mike",
            authorAge: 18,
            testBool: true
        })
        @Anno2
        @Anno3({
            reviewersAge: [19, 20, 24],
            testBools: [true, true, true],
            values: [9, 8, 7]
        })
        class A {}
    )";

    RunAnnotationEmitTest(text);
}

}  // namespace ark::es2panda::compiler::test