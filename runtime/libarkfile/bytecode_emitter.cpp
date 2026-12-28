/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "libarkfile/bytecode_emitter.h"
#include "libarkfile/bytecode_instruction-inl.h"

#include <algorithm>
#include <libarkbase/macros.h>
#include <libarkbase/utils/bit_utils.h>
#include <libarkbase/utils/span.h>

namespace ark {

using Opcode = BytecodeInstruction::Opcode;
using Format = BytecodeInstruction::Format;
using BitImmSize = BytecodeEmitter::BitImmSize;

static inline constexpr BitImmSize GetBitLengthUnsigned(uint32_t val)
{
    constexpr size_t BIT_4 = 4;
    constexpr size_t BIT_8 = 8;

    auto bitlen = MinimumBitsToStore(val);
    if (bitlen <= BIT_4) {
        return BitImmSize::BITSIZE_4;
    }
    if (bitlen <= BIT_8) {
        return BitImmSize::BITSIZE_8;
    }
    return BitImmSize::BITSIZE_16;
}

static inline constexpr BitImmSize GetBitLengthSigned(int32_t val)
{
    constexpr int32_t INT4T_MIN = -8;
    constexpr int32_t INT4T_MAX = 7;
    constexpr int32_t INT8T_MIN = std::numeric_limits<int8_t>::min();
    constexpr int32_t INT8T_MAX = std::numeric_limits<int8_t>::max();
    constexpr int32_t INT16T_MIN = std::numeric_limits<int16_t>::min();
    constexpr int32_t INT16T_MAX = std::numeric_limits<int16_t>::max();
    if (INT4T_MIN <= val && val <= INT4T_MAX) {
        return BitImmSize::BITSIZE_4;
    }
    if (INT8T_MIN <= val && val <= INT8T_MAX) {
        return BitImmSize::BITSIZE_8;
    }
    if (INT16T_MIN <= val && val <= INT16T_MAX) {
        return BitImmSize::BITSIZE_16;
    }
    return BitImmSize::BITSIZE_32;
}

static inline void EmitImpl([[maybe_unused]] Span<uint8_t> buf, [[maybe_unused]] Span<const uint8_t> offsets) {}

template <typename Type, typename... Types>
static void EmitImpl(Span<uint8_t> buf, Span<const uint8_t> offsets, Type arg, Types... args)
{
    static constexpr uint8_t BYTEMASK = 0xFF;
    static constexpr uint8_t BITMASK_4 = 0xF;
    static constexpr size_t BIT_4 = 4;
    static constexpr size_t BIT_8 = 8;
    static constexpr size_t BIT_16 = 16;
    static constexpr size_t BIT_32 = 32;
    static constexpr size_t BIT_64 = 64;

    uint8_t offset = offsets[0];
    size_t bitlen = offsets[1] - offsets[0];
    size_t byteOffset = offset / BIT_8;
    size_t bitOffset = offset % BIT_8;
    switch (bitlen) {
        case BIT_4: {
            auto val = static_cast<uint8_t>(arg);
            buf[byteOffset] |= static_cast<uint8_t>(static_cast<uint8_t>(val & BITMASK_4) << bitOffset);
            break;
        }
        case BIT_8: {
            auto val = static_cast<uint8_t>(arg);
            buf[byteOffset] = val;
            break;
        }
        case BIT_16: {
            auto val = static_cast<uint16_t>(arg);
            buf[byteOffset] = val & BYTEMASK;
            buf[byteOffset + 1] = val >> BIT_8;
            break;
        }
        case BIT_32: {
            auto val = static_cast<uint32_t>(arg);
            for (size_t i = 0; i < sizeof(uint32_t); i++) {
                buf[byteOffset + i] = (val >> (i * BIT_8)) & BYTEMASK;
            }
            break;
        }
        case BIT_64: {
            auto val = static_cast<uint64_t>(arg);
            for (size_t i = 0; i < sizeof(uint64_t); i++) {
                buf[byteOffset + i] = (val >> (i * BIT_8)) & BYTEMASK;
            }
            break;
        }
        default: {
            UNREACHABLE();
            break;
        }
    }
    EmitImpl(buf, offsets.SubSpan(1), args...);
}

template <Format FORMAT, typename It, typename... Types>
static size_t Emit(It out, Types... args);

void BytecodeEmitter::Bind(const Label &label)
{
    // A label moves by the total growth of the branches strictly before it.
    labels_[label.index_] = {pc_, branches_.size()};
}

BytecodeEmitter::ErrorCode BytecodeEmitter::Build(std::vector<uint8_t> *output)
{
    if (branches_.empty()) {
        *output = bytecode_;
        return ErrorCode::SUCCESS;
    }

    // Preserve the conservative forward distances used to select the initial encodings.
    std::vector<uint32_t> shifts(branches_.size() + 1);
    for (size_t i = 0; i < branches_.size(); ++i) {
        auto &branch = branches_[i];
        if (labels_[branch.label.index_].precedingBranches == UNBOUND) {
            return ErrorCode::UNBOUND_LABELS;
        }
        branch.encoding = branch.original;
        auto longest = GetLongestJump(branch.original);
        shifts[i + 1] = shifts[i] + GetSizeByOpcode(longest) - GetSizeByOpcode(branch.original);
    }
    LayoutBranches(shifts);
    return EmitBranches(shifts, output);
}

void BytecodeEmitter::LayoutBranches(std::vector<uint32_t> &shifts)
{
    // A far conditional expands into two instructions and may force another jump to widen.
    bool widened;
    do {
        widened = false;
        uint32_t growth = 0;
        for (size_t i = 0; i < branches_.size(); ++i) {
            auto &branch = branches_[i];
            const auto &target = labels_[branch.label.index_];
            // Use one layout for both ends. Backward targets already use this pass's shifts.
            auto from = branch.pc + (target.pc > branch.pc ? shifts[i] : growth);
            shifts[i] = growth;
            auto to = target.pc + shifts[target.precedingBranches];
            auto width = GetBitLengthSigned(static_cast<int32_t>(to - from));
            if (branch.encoding != Opcode::LAST && width > GetBitImmSizeByOpcode(branch.encoding)) {
                branch.encoding = GetSuitableJump(branch.original, width);
                widened = true;
            }
            growth += branch.encoding == Opcode::LAST
                          ? GetSizeByOpcode(Opcode::JMP_IMM32)
                          : GetSizeByOpcode(branch.encoding) - GetSizeByOpcode(branch.original);
        }
        shifts.back() = growth;
    } while (widened);
}

BytecodeEmitter::ErrorCode BytecodeEmitter::EmitBranches(const std::vector<uint32_t> &shifts,
                                                        std::vector<uint8_t> *output) const
{
    output->resize(bytecode_.size() + shifts.back());
    size_t copied = 0;
    for (size_t i = 0; i < branches_.size(); ++i) {
        const auto &branch = branches_[i];
        const auto &target = labels_[branch.label.index_];
        auto size = GetSizeByOpcode(branch.original);
        auto end = branch.pc + size;
        // Copy the original operands, including any register, before patching the branch.
        std::copy(bytecode_.data() + copied, bytecode_.data() + end, output->data() + copied + shifts[i]);
        copied = end;
        auto pc = branch.pc + shifts[i];
        auto offset = static_cast<int32_t>(target.pc + shifts[target.precedingBranches] - pc);
        auto *insn = output->data() + pc;
        auto opcode = branch.encoding;
        if (opcode == Opcode::LAST) {
            // Invert the condition and skip over an unconditional long jump.
            opcode = RevertConditionCode(branch.original);
            if (opcode == Opcode::LAST) {
                UNREACHABLE();
                return ErrorCode::INTERNAL_ERROR;
            }
            Emit<Format::IMM32>(insn + size, Opcode::JMP_IMM32, offset - static_cast<int32_t>(size));
            offset = static_cast<int32_t>(size + GetSizeByOpcode(Opcode::JMP_IMM32));
        }
        if (BytecodeInstruction(insn).IsPrefixed()) {
            Emit<Format::PREF_NONE>(insn, opcode);
        } else {
            Emit<Format::NONE>(insn, opcode);
        }
        UpdateBranchOffs(insn, offset);
    }
    std::copy(bytecode_.data() + copied, bytecode_.data() + bytecode_.size(), output->data() + copied + shifts.back());
    return ErrorCode::SUCCESS;
}

#include <libarkfile/include/bytecode_emitter_gen.h>

}  // namespace ark
