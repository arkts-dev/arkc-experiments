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

#ifndef BYTECODE_EMITTER_H
#define BYTECODE_EMITTER_H

#include "libarkfile/bytecode_instruction.h"

#include <cstdint>
#include <limits>
#include <vector>

namespace ark {

class BytecodeEmitter;

// An index into the creating emitter's table. Distinct labels may bind to the same instruction.
class Label {
private:
    explicit Label(size_t index) : index_(index) {}

    size_t index_;
    friend class BytecodeEmitter;
};

class BytecodeEmitter {
public:
    enum class ErrorCode {
        SUCCESS,
        /* Opcode is unsupported. It means there is no functionality yet or some bug. */
        INTERNAL_ERROR,
        /* There are branches to the labels for which Bind haven't been called. */
        UNBOUND_LABELS,
    };

    enum class BitImmSize {
        BITSIZE_4,
        BITSIZE_8,
        BITSIZE_16,
        BITSIZE_32,
    };

public:
    BytecodeEmitter() = default;

    ~BytecodeEmitter() = default;

    NO_COPY_SEMANTIC(BytecodeEmitter);
    NO_MOVE_SEMANTIC(BytecodeEmitter);

    Label CreateLabel()
    {
        labels_.emplace_back();
        return Label(labels_.size() - 1);
    }

    PANDA_PUBLIC_API void Bind(const Label &label);

    /// Resolve jump widths and write the final bytecode without changing the source offsets.
    PANDA_PUBLIC_API ErrorCode Build(std::vector<uint8_t> *output);

#include <libarkfile/include/bytecode_emitter_def_gen.h>

private:
    void LayoutBranches(std::vector<uint32_t> &shifts);
    ErrorCode EmitBranches(const std::vector<uint32_t> &shifts, std::vector<uint8_t> *output) const;

    static size_t GetSizeByOpcode(BytecodeInstruction::Opcode opcode);
    static BytecodeInstruction::Opcode RevertConditionCode(BytecodeInstruction::Opcode opcode);
    static void UpdateBranchOffs(uint8_t *insn, int32_t offs);
    static BitImmSize GetBitImmSizeByOpcode(BytecodeInstruction::Opcode opcode);
    static BytecodeInstruction::Opcode GetLongestJump(BytecodeInstruction::Opcode opcode);
    BytecodeInstruction::Opcode GetSuitableJump(BytecodeInstruction::Opcode opcode, BytecodeEmitter::BitImmSize width);

    static constexpr size_t UNBOUND = std::numeric_limits<size_t>::max();

    struct Target {
        uint32_t pc {};
        size_t precedingBranches {UNBOUND};
    };

    struct Branch {
        uint32_t pc;
        Label label;
        BytecodeInstruction::Opcode original;
        BytecodeInstruction::Opcode encoding;
    };

    uint32_t pc_ {0};
    std::vector<Branch> branches_;
    std::vector<Target> labels_;
    std::vector<uint8_t> bytecode_;
};
}  // namespace ark

#endif  // BYTECODE_EMITTER_H
