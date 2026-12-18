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
#include <iomanip>
#include <ostream>

#include <gtest/gtest.h>
#include <gmock/gmock.h>

#include "assembler/assembly-program.h"
#include "assembly-function.h"
#include "es2panda.h"
#include "test/utils/asm_test.h"

namespace ark::es2panda::compiler::test {
class EmitterTest : public ::test::utils::AsmTest {};

TEST_F(EmitterTest, integer_immediates_and_register_operands)
{
    using ::testing::Contains, ::testing::Field, ::testing::Not;
    using pandasm::Opcode;
    SetCurrentProgram(R"(
        function calc(x: int, y: int): int { return (x + 127) * (y - 1) - (x + 128); }
    )");
    ASSERT_NE(program_, nullptr);
    auto *fn = GetFunction("dummy.calc:i32;i32;i32;", program_->functionStaticTable);
    ASSERT_NE(fn, nullptr);
    EXPECT_THAT(fn->ins, Contains(Field(&pandasm::Ins::opcode, Opcode::ADDI)));
    EXPECT_THAT(fn->ins, Contains(Field(&pandasm::Ins::opcode, Opcode::SUBI)));
    EXPECT_THAT(fn->ins, Contains(Field(&pandasm::Ins::opcode, Opcode::ADD2)));
    EXPECT_THAT(fn->ins, Not(Contains(Field(&pandasm::Ins::opcode, Opcode::MOV))));
}

TEST_F(EmitterTest, field_read_uses_this_directly)
{
    using ::testing::Contains, ::testing::Field, ::testing::Not;
    SetCurrentProgram(R"(
        class Cell {
            value: int = 0;
            read(): int { return this.value; }
        }
    )");
    ASSERT_NE(program_, nullptr);
    auto *fn = GetFunction("dummy.Cell.read:i32;", program_->functionInstanceTable);
    ASSERT_NE(fn, nullptr);
    EXPECT_THAT(fn->ins, Contains(Field(&pandasm::Ins::opcode, pandasm::Opcode::LDOBJ)));
    EXPECT_THAT(fn->ins, Not(Contains(Field(&pandasm::Ins::opcode, pandasm::Opcode::STA_OBJ))));
}

TEST_F(EmitterTest, arrow_call_checks_the_erased_result_only)
{
    using ::testing::Contains, ::testing::Field, ::testing::Not;
    SetCurrentProgram(R"(
        function call(f: () => string): string { return f(); }
    )");
    ASSERT_NE(program_, nullptr);
    auto *fn = GetFunction("dummy.call:arkruntime.Function0;std.core.String;", program_->functionStaticTable);
    ASSERT_NE(fn, nullptr);
    EXPECT_THAT(fn->ins, Not(Contains(Field(&pandasm::Ins::opcode, pandasm::Opcode::CHECKCAST))));
    EXPECT_THAT(fn->ins, Contains(Field(&pandasm::Ins::opcode, pandasm::Opcode::CHECKCAST_NONNULL)));
}

TEST_F(EmitterTest, unrelated_optimized_code_keeps_only_runtime_optimizer_dependencies)
{
    using ::testing::Contains, ::testing::Key, ::testing::Eq, ::testing::Not;

    std::string_view programSource = R"(
        function main() {
            return 0;
        }
    )";

    for (auto opt : {"--opt-level=0", "--opt-level=1", "--opt-level=2"}) {
        std::array args = {ES2PANDA_BIN_PATH, opt};
        auto program = GetCurrentProgramWithArgs({args.data(), args.size()}, programSource);
        ASSERT_NE(program, nullptr);
        for (auto name : {"std.core.StringBuilder", "std.core.Object[]"}) {
            if (std::string_view(opt) == "--opt-level=0") {
                EXPECT_THAT(program->recordTable, Not(Contains(Key(Eq(name)))));
            } else {
                EXPECT_THAT(program->recordTable, Contains(Key(Eq(name))));
            }
        }
        for (auto name : {"std.core.String", "std.core.String[]"}) {
            EXPECT_THAT(program->recordTable, Not(Contains(Key(Eq(name)))));
        }
        EXPECT_THAT(program->functionInstanceTable,
                    Not(Contains(Key(Eq("std.core.StringBuilder.%%get-stringLength:i32;")))));
        EXPECT_THAT(program->functionInstanceTable,
                    Not(Contains(Key(Eq("std.core.StringBuilder.append:std.core.String;std.core.StringBuilder;")))));
    }
}

TEST_F(EmitterTest, string_builder_optimizer_dependencies)
{
    using ::testing::Contains, ::testing::Key, ::testing::Eq, ::testing::Not;
    std::string_view programSource = R"(
        function buildString(): string {
            return new StringBuilder("text").toString();
        }

        function main(): void {
            buildString();
        }
    )";
    for (auto opt : {"--opt-level=0", "--opt-level=1", "--opt-level=2"}) {
        std::array args = {ES2PANDA_BIN_PATH, opt};
        auto program = GetCurrentProgramWithArgs({args.data(), args.size()}, programSource);
        ASSERT_NE(program, nullptr);
        EXPECT_THAT(program->recordTable, Contains(Key(Eq("std.core.StringBuilder"))));
        if (std::string_view(opt) == "--opt-level=0") {
            EXPECT_THAT(program->recordTable, Not(Contains(Key(Eq("std.core.Object[]")))));
        } else {
            EXPECT_THAT(program->recordTable, Contains(Key(Eq("std.core.Object[]"))));
        }
        constexpr auto getter = "std.core.StringBuilder.%%get-stringLength:i32;";
        constexpr auto append = "std.core.StringBuilder.append:std.core.String;std.core.StringBuilder;";
        if (std::string_view(opt) == "--opt-level=2") {
            EXPECT_THAT(program->functionInstanceTable, Contains(Key(Eq(getter))));
            EXPECT_THAT(program->functionInstanceTable, Contains(Key(Eq(append))));
        } else {
            EXPECT_THAT(program->functionInstanceTable, Not(Contains(Key(Eq(getter)))));
            EXPECT_THAT(program->functionInstanceTable, Not(Contains(Key(Eq(append)))));
        }
    }
}

TEST_F(EmitterTest, variadic_string_concat_keeps_runtime_optimizer_dependencies)
{
    using ::testing::Contains, ::testing::Key, ::testing::Eq;
    std::string_view programSource = R"(
        function concat(args: string[]): string {
            return "".concat(...args);
        }
    )";
    std::array args = {ES2PANDA_BIN_PATH, "--opt-level=2"};
    auto program = GetCurrentProgramWithArgs({args.data(), args.size()}, programSource);
    ASSERT_NE(program, nullptr);
    EXPECT_THAT(program->functionInstanceTable,
                Contains(Key(Eq("std.core.String.concat:std.core.Array;std.core.String;"))));
    EXPECT_THAT(program->recordTable, Contains(Key(Eq("std.core.StringBuilder"))));
    EXPECT_THAT(program->recordTable, Contains(Key(Eq("std.core.Object[]"))));
}

}  // namespace ark::es2panda::compiler::test
