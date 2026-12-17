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

#include <iomanip>
#include <iterator>
#include <string>

#include <gtest/gtest.h>
#include <gmock/gmock.h>

#include "assembly-function.h"
#include "assembly-program.h"

#include "test/utils/asm_test.h"

namespace ark::pandasm {

// The value printer for expects.
std::ostream &operator<<(std::ostream &s, const Function &arg)
{
    return s << std::quoted(arg.name);
}

}  // namespace ark::pandasm

namespace ark::es2panda::compiler::test {

class AnyObjectAsmTest : public ::test::utils::AsmTest {
public:
    AnyObjectAsmTest() = default;

    ~AnyObjectAsmTest() override = default;

    void CheckInsInFunction(std::string_view functionName, std::string_view insString, bool result = true)
    {
        ASSERT_NE(program_.get(), nullptr);
        pandasm::Function *fn = GetFunction(functionName, program_->functionStaticTable);
        ASSERT_NE(fn, nullptr) << "Function '" << functionName << "' not found";
        bool found = false;
        for (const auto &i : fn->ins) {
            std::string iStr = i.ToString("", true);
            if (iStr.find(insString) != std::string::npos) {
                found = true;
            }
        }
        EXPECT_EQ(found, result) << "Instruction '" << insString << "' in function '" << functionName
                                 << "' not met expectations";
    }

private:
    NO_COPY_SEMANTIC(AnyObjectAsmTest);
    NO_MOVE_SEMANTIC(AnyObjectAsmTest);
};

TEST_F(AnyObjectAsmTest, AnyInstanceOfObject)
{
    SetCurrentProgram(R"(
        function f(a: Any) {
            return a instanceof object
        }
    )");

    CheckInsInFunction("dummy.f:Y;u1;", "isinstance std.core.Object", true);
}

TEST_F(AnyObjectAsmTest, ObjectNullInstanceOfObject)
{
    SetCurrentProgram(R"(
        function f(a: object | null) {
            return a instanceof object
        }
    )");

    CheckInsInFunction("dummy.f:{Ustd.core.Null,std.core.Object};u1;", "isinstance std.core.Object", true);
}

TEST_F(AnyObjectAsmTest, ObjectUndefinedInstanceOfObject)
{
    SetCurrentProgram(R"(
        function f(a: object | undefined) {
            return a instanceof object
        }
    )");

    CheckInsInFunction("dummy.f:std.core.Object;u1;", "isinstance std.core.Object", true);
}

TEST_F(AnyObjectAsmTest, AnyInstanceOfObjectUndefined)
{
    SetCurrentProgram(R"(
        function f(a: Any) {
            return a instanceof object | undefined
        }
    )");

    CheckInsInFunction("dummy.f:Y;u1;", "isinstance std.core.Object", true);
}

}  // namespace ark::es2panda::compiler::test
