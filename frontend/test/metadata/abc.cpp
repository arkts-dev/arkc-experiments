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

#include "abc2program/abc2program_driver.h"
#include "test/utils/metadata_test.h"

#include <filesystem>
#include <string>

namespace ark::es2panda::compiler::test {

using MetadataTestAbc = ::test::utils::MetadataTest;

TEST_F(MetadataTestAbc, PublicApiLivesOnlyInTheInterface)
{
    const auto abc = workingDir + "app.abc";
    const auto api = abc + ".etsd";
    ASSERT_NO_FATAL_FAILURE(Compile(std::string(TEST_DATA_PATH) + "abc/common.ets", abc, api));

    abc2program::Abc2ProgramDriver driver;
    ASSERT_TRUE(driver.Compile(abc));
    EXPECT_TRUE(driver.GetProgram().metadata.empty());

    std::string text;
    ASSERT_NO_FATAL_FAILURE(::test::utils::ReadSingleModule(api, &text));
    EXPECT_NE(text.find("export class MyClass {"), std::string::npos);
    EXPECT_NE(text.find("constructor(p1: number, p2: string, p3: string);"), std::string::npos);
}

TEST_F(MetadataTestAbc, BytecodeAloneCarriesNoInterface)
{
    const auto abc = workingDir + "app.abc";
    ASSERT_NO_FATAL_FAILURE(Compile(std::string(TEST_DATA_PATH) + "abc/common.ets", abc));
    EXPECT_FALSE(std::filesystem::exists(abc + ".etsd"));
    abc2program::Abc2ProgramDriver driver;
    ASSERT_TRUE(driver.Compile(abc));
    EXPECT_TRUE(driver.GetProgram().metadata.empty());
}

}  // namespace ark::es2panda::compiler::test
