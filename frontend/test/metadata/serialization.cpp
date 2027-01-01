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

#include "test/utils/metadata_test.h"

#include <initializer_list>
#include <string>
#include <string_view>

namespace ark::es2panda::compiler::test {

class MetadataTestSerialization : public ::test::utils::MetadataTest {
protected:
    void SetUp() override
    {
        ASSERT_NO_FATAL_FAILURE(MetadataTest::SetUp());
        const auto *test = testing::UnitTest::GetInstance()->current_test_info();
        auto source = std::string(TEST_DATA_PATH) + "serialization/" + test->name() + ".ets";
        auto api = workingDir + "lib.etsd";
        ASSERT_NO_FATAL_FAILURE(Compile(source, workingDir + "lib.abc", api));
        ASSERT_NO_FATAL_FAILURE(::test::utils::ReadSingleModule(api, &text_));
        EXPECT_NE(text_.find("export class MyClass {"), std::string::npos);
    }

    void ExpectDeclarations(std::initializer_list<std::string_view> declarations) const
    {
        for (auto declaration : declarations) {
            EXPECT_NE(text_.find(declaration), std::string::npos) << declaration << " missing in " << text_;
        }
    }

    std::string text_;
};

TEST_F(MetadataTestSerialization, basic)
{
    ExpectDeclarations({"public x: number;", "constructor();", "constructor(x: number);",
                        "constructor(p1: number, p2: string, p3: string);"});
}

TEST_F(MetadataTestSerialization, method)
{
    ExpectDeclarations({"hehehe(): void;"});
}

TEST_F(MetadataTestSerialization, several_methods)
{
    ExpectDeclarations({"hehehe(): void;", "hohoho(): void;", "hahaha(): void;"});
}

TEST_F(MetadataTestSerialization, method_return_type_builtin)
{
    ExpectDeclarations({"hehehe(): void;", "hohoho(): null;", "hahaha(): undefined;", "foo(): Any;",
                        "fee(error: string): never;", "faa(): string;", "lol(): bigint;", "lel(): Object;"});
}

TEST_F(MetadataTestSerialization, method_return_type_primitive)
{
    ExpectDeclarations({"hehehe(): int;", "hohoho(): long;", "hahaha(): double;", "foo(): boolean;",
                        "fee(): byte;", "faa(): short;", "lol(): char;", "lel(): float;"});
}

TEST_F(MetadataTestSerialization, method_return_type_string)
{
    ExpectDeclarations({"getString(): string;"});
}

TEST_F(MetadataTestSerialization, several_methods_return_type_string)
{
    ExpectDeclarations({"getFirst(): string;", "getSecond(): string;", "getNumber(): number;"});
}

TEST_F(MetadataTestSerialization, method_type_params)
{
    ExpectDeclarations({"hehehe<T, K>(): void;"});
}

TEST_F(MetadataTestSerialization, annotation)
{
    EXPECT_EQ(text_, "'use static'\n\nexport @interface MyAnnotation {}\nexport @interface DefaultAnnotation {}\n"
                     "export @interface ThirdAnnotation {}\nexport class MyClass {\n  public x: number;\n"
                     "  constructor();\n}\n");
}

TEST_F(MetadataTestSerialization, annotation_not_exported)
{
    EXPECT_EQ(text_.find("@interface"), std::string::npos);
}

TEST_F(MetadataTestSerialization, enums)
{
    ExpectDeclarations({"export enum MyEnum {\n  FIRST = 0,\n  SECOND = 1,\n  THIRD = 2\n}"});
}

}  // namespace ark::es2panda::compiler::test
