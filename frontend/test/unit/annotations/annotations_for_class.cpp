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
#include "assembly-program.h"
#include "test/unit/annotations/annotations_emit_test.h"

namespace ark::es2panda::compiler::test {

class AnnotationsforClass : public AnnotationEmitTest {
public:
    AnnotationsforClass() = default;

    ~AnnotationsforClass() override = default;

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
        const std::string annoName = "dummy.Anno";
        const std::vector<std::pair<std::string, std::string>> expectedAnnotations = {
            {{"authorName", ""},
             {"authorAge", "0"},
             {"testBool", "0"},
             {"annoStrArr", "dummy%%annotation-Anno-annoStrArr-1"}},
        };
        AnnotationEmitTest::CheckAnnoDecl(program, annoName, expectedAnnotations);
    }

    void CheckClassAnnotations(pandasm::Program *program)
    {
        const std::string recordName = "dummy.A";
        const AnnotationMap expectedClassAnnotations = {
            {"dummy.Anno",
             {
                 {"authorName", "Mike"},
                 {"authorAge", "18"},
                 {"testBool", "1"},
                 {"annoStrArr", "dummy.A%%annotation-Anno-annoStrArr-3"},
             }},
        };
        AnnotationEmitTest::CheckRecordAnnotations(program, recordName, expectedClassAnnotations);
    }

    void CheckFunctionAnnotations(pandasm::Program *program)
    {
        const std::string funcName = "dummy.A.foo:void;";
        const AnnotationMap expectedFuncAnnotations = {
            {"dummy.Anno",
             {
                 {"authorName", "John"},
                 {"authorAge", "23"},
                 {"testBool", "0"},
                 {"annoStrArr", "dummy.A.foo:void;%%annotation-Anno-annoStrArr-0"},
             }},
        };
        AnnotationEmitTest::CheckFunctionAnnotations(program, funcName, false, expectedFuncAnnotations);
    }

    void CheckClassPropertyAnnotations(pandasm::Program *program)
    {
        const std::string record = "dummy.A";
        const std::string fieldName = "x";
        const AnnotationMap expectedFuncAnnotations = {
            {"dummy.Anno",
             {
                 {"authorName", ""},
                 {"authorAge", "0"},
                 {"testBool", "0"},
                 {"annoStrArr", "x%%annotation-Anno-annoStrArr-2"},
             }},
        };
        AnnotationEmitTest::CheckClassFieldAnnotations(program, record, fieldName, expectedFuncAnnotations);
    }

    void CheckLiteralArrayTable(pandasm::Program *program)
    {
        ExpectedLiteralArrayTable const expectedLiteralArrayTable = {
            {"dummy.A.foo:void;%%annotation-Anno-annoStrArr-0", {"Anno-foo"}},
            {"dummy%%annotation-Anno-annoStrArr-1", {"Anno"}},
            {"x%%annotation-Anno-annoStrArr-2", {"Anno"}},
            {"dummy.A%%annotation-Anno-annoStrArr-3", {"Anno-Klass"}},
        };
        AnnotationEmitTest::CheckLiteralArrayTable(program, expectedLiteralArrayTable);
    }

private:
    NO_COPY_SEMANTIC(AnnotationsforClass);
    NO_MOVE_SEMANTIC(AnnotationsforClass);
};

TEST_F(AnnotationsforClass, annotations_for_class)
{
    std::string_view text = R"(
    @interface Anno {
        authorName: string = ""
        authorAge: int = 0
        testBool: boolean = false
        annoStrArr: string[] = ['Anno']
    }

    @Anno({
        authorName: "Mike",
        authorAge: 18,
        testBool: true,
        annoStrArr: ['Anno' + '-Klass']
    })
    class A {
        @Anno
        x:int = 1

        @Anno({
            authorName: "John",
            authorAge: 23,
            testBool: false,
            annoStrArr: ['Anno' + '-foo']
        })
        foo() {}
    })";

    RunAnnotationEmitTest(text);
}

TEST_F(AnnotationsforClass, EnumPayloadWidth)
{
    auto program = GetCurrentProgram(R"(
        enum Large: long { LIMIT = 4294967296 + 1 }
        enum Fraction: double { HALF = 1.0 / 2.0 }
        @interface Mark {
            limit: Large = Large.LIMIT
            ratio: Fraction = Fraction.HALF
        }
        @Mark
        class Defaults {}
        @Mark({limit: Large.LIMIT, ratio: Fraction.HALF})
        class Explicit {}
    )");
    ASSERT_NE(program, nullptr);
    auto record = program->recordTable.find("dummy.Mark");
    ASSERT_NE(record, program->recordTable.end());
    const auto &fields = record->second.fieldList;
    ASSERT_EQ(fields.size(), 2U);
    auto limit = fields[0].metadata->GetValue();
    auto ratio = fields[1].metadata->GetValue();
    ASSERT_TRUE(limit && ratio);
    ASSERT_EQ(limit->GetType(), pandasm::Value::Type::I64);
    ASSERT_EQ(ratio->GetType(), pandasm::Value::Type::F64);
    EXPECT_EQ(limit->GetValue<int64_t>(), 4294967297L);
    EXPECT_EQ(ratio->GetValue<double>(), 0.5);

    const AnnotationMap expected = {{"dummy.Mark", {{"limit", "4294967297"}, {"ratio", "0.500000"}}}};
    CheckRecordAnnotations(program.get(), "dummy.Defaults", expected);
    CheckRecordAnnotations(program.get(), "dummy.Explicit", expected);
}

}  // namespace ark::es2panda::compiler::test
