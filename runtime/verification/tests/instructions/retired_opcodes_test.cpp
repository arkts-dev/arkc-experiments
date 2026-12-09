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

#include "libarkfile/bytecode_instruction-inl.h"
#include "libarkfile/file_item_container.h"
#include "libarkfile/file_writer.h"
#include "opcode_test.h"

namespace ark::verifier::test {

TEST_F(VerifyOpcodeTest, RejectRetiredEncodings)
{
    panda_file::ItemContainer items;
    auto *klass = items.GetOrCreateGlobalClassItem();
    auto *proto = items.GetOrCreateProtoItem(items.GetOrCreatePrimitiveTypeItem(panda_file::Type::TypeId::VOID), {});
    constexpr auto NOP = static_cast<uint8_t>(BytecodeInstruction::Opcode::NOP);
    constexpr auto RETURN = static_cast<uint8_t>(BytecodeInstruction::Opcode::RETURN_VOID);
    auto addMethod = [&](const std::string &name, std::vector<uint8_t> code) {
        auto *method = klass->AddMethod(items.GetOrCreateStringItem(name), proto, ACC_STATIC | ACC_PUBLIC,
                                       std::vector<panda_file::MethodParamItem> {});
        method->SetCode(items.CreateItem<panda_file::CodeItem>(0, 0, std::move(code)));
    };
    addMethod("control", {NOP, RETURN});
#ifdef PANDA_WITH_ETS
    constexpr auto MOV_NULL = static_cast<uint8_t>(BytecodeInstruction::Opcode::MOV_NULL_V8);
    // Use the original encoding rather than the generated opcode value.
    auto *etsControl = klass->AddMethod(items.GetOrCreateStringItem("ets_control"), proto, ACC_STATIC | ACC_PUBLIC,
                                       std::vector<panda_file::MethodParamItem> {});
    etsControl->SetCode(items.CreateItem<panda_file::CodeItem>(
        1, 0, std::vector<uint8_t> {MOV_NULL, 0, 0xff, 0x0f, 0, RETURN}));
#endif
    std::vector<std::string> retired;
    auto addRetired = [&](uint8_t prefix, uint8_t secondary) {
        auto &name = retired.emplace_back("retired_" + std::to_string(prefix) + "_" + std::to_string(secondary));
        addMethod(name, {prefix, secondary, RETURN});
        auto &afterNop = retired.emplace_back("after_nop_" + std::to_string(prefix) + "_" + std::to_string(secondary));
        addMethod(afterNop, {NOP, prefix, secondary, RETURN});
    };
    // NOLINTBEGIN(readability-magic-numbers)
    for (uint8_t secondary = 0; secondary <= 0x11; ++secondary) {
        addRetired(0xeb, secondary);
    }
#ifdef PANDA_WITH_ETS
    for (uint8_t secondary = 0; secondary <= 0x08; ++secondary) {
        addRetired(0xff, secondary);
    }
#endif
    // NOLINTEND(readability-magic-numbers)

    panda_file::MemoryWriter writer;
    ASSERT_TRUE(items.Write(&writer));
    const auto &data = writer.GetData();
    auto file = panda_file::OpenPandaFileFromMemory(data.data(), data.size());
    ASSERT_NE(file, nullptr);
    auto *ext = GetLinkerExtention(std::move(file));
    auto *control = GetDirectMethodFromClass(ext, "_GLOBAL", "control");
    ASSERT_NE(control, nullptr);
    EXPECT_TRUE(control->Verify());
#ifdef PANDA_WITH_ETS
    auto *etsControlMethod = GetDirectMethodFromClass(ext, "_GLOBAL", "ets_control");
    ASSERT_NE(etsControlMethod, nullptr);
    EXPECT_TRUE(etsControlMethod->Verify());
#endif
    for (const auto &name : retired) {
        SCOPED_TRACE(name);
        auto *method = GetDirectMethodFromClass(ext, "_GLOBAL", name);
        ASSERT_NE(method, nullptr);
        EXPECT_FALSE(method->Verify());
    }
}

}  // namespace ark::verifier::test
