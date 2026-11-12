/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

#include "assembler-interop.h"

#include <algorithm>
#include <limits>
#include <unordered_map>

#include "assembly-program.h"
#include "assembly-function.h"
#include "assembly-record.h"
#include "assembly-field.h"
#include "assembly-literals.h"
#include "assembly-ins.h"
#include "assembly-emitter.h"
#include "assembly-type.h"
#include "lexer.h"
#include "libarkfile/file_writer.h"
#include "libarkfile/file_items.h"
#include "libarkfile/modifiers.h"

using ark::pandasm::Function;
using ark::pandasm::Ins;
using ark::pandasm::Opcode;
using ark::pandasm::Program;
using ark::pandasm::Record;
using ark::pandasm::Field;
using ark::pandasm::LiteralArray;
using ark::ACC_PUBLIC;
using ark::ACC_STATIC;

struct ProgramBuilderState {
    std::string lastError;
    std::vector<uint8_t> output;
    Program program;
    Record *currentRecord {nullptr};
    Function *currentFunction {nullptr};
    Ins *currentIns {nullptr};
    LiteralArray *currentLiteralArray {nullptr};
    // Highest register index referenced by the current function's instructions.
    // pandasm lays the frame out as [locals][params], so this is used to derive
    // the local-vreg count at emit time (params are registers after the locals).
    uint32_t maxRegUsed {0};
};

// Map an opcode name ("ldai", "return", ...) to its enum, reusing the pandasm
// lexer's own name table (OPERATIONS) and the TokenToOpcode arithmetic. The
// name→opcode mapping is cached: emit-heavy callers repeat the same handful of
// opcode names per instruction, so re-tokenizing each addIns() is pure waste.
static Opcode OpcodeFromName(const std::string &name)
{
    static std::unordered_map<std::string, Opcode> cache;
    auto cached = cache.find(name);
    if (cached != cache.end()) {
        return cached->second;
    }

    Opcode opcode = static_cast<Opcode>(0xFFFF);  // invalid
    ark::pandasm::Lexer lexer;
    auto tokens = lexer.TokenizeString(name);
    if (!tokens.first.empty()) {
        auto type = tokens.first[0].type;
        using Utype = std::underlying_type_t<ark::pandasm::Token::Type>;
        if (type > ark::pandasm::Token::Type::OPERATION && type < ark::pandasm::Token::Type::KEYWORD) {
            opcode = static_cast<Opcode>(static_cast<Utype>(type) -
                                         static_cast<Utype>(ark::pandasm::Token::Type::OPERATION) - 1);
        }
    }
    cache.emplace(name, opcode);
    return opcode;
}

static void deleteProgramBuilder(ProgramBuilderState *state)
{
    delete state;
}
KNativePointer impl_ProgramBuilder_GetFinalizer()
{
    return fnPtr<ProgramBuilderState>(&deleteProgramBuilder);
}
KOALA_INTEROP_DIRECT_0(ProgramBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_ProgramBuilder_Create()
{
    auto *state = new ProgramBuilderState();
    state->program.lang = ark::panda_file::SourceLang::ETS;
    return reinterpret_cast<KNativePointer>(state);
}
KOALA_INTEROP_DIRECT_0(ProgramBuilder_Create, KNativePointer)

void impl_ProgramBuilder_AddRecord(KNativePointer self, const KStringPtr &name)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr) {
        return;
    }
    std::string recordName = kStringPtrToString(name);
    state->program.AddToRecordTable(Record(recordName, ark::panda_file::SourceLang::ETS));
    auto iter = state->program.recordTable.find(recordName);
    state->currentRecord = (iter != state->program.recordTable.end()) ? &iter->second : nullptr;
}
KOALA_INTEROP_V2(ProgramBuilder_AddRecord, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddField(KNativePointer self, const KStringPtr &name, const KStringPtr &type, KBoolean isStatic)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentRecord == nullptr) {
        return;
    }
    Field field(ark::panda_file::SourceLang::ETS);
    field.name = kStringPtrToString(name);
    field.type = ark::pandasm::Type(kStringPtrToString(type), 0);
    field.metadata->SetAccessFlags(ACC_PUBLIC | (isStatic ? ACC_STATIC : 0));
    state->currentRecord->fieldList.push_back(std::move(field));
}
KOALA_INTEROP_V4(ProgramBuilder_AddField, KNativePointer, KStringPtr, KStringPtr, KBoolean)

void impl_ProgramBuilder_SetBase(KNativePointer self, const KStringPtr &baseName)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentRecord == nullptr) {
        return;
    }
    // RecordMetadata::SetBase is a no-op stub without the eTS plugin, so the
    // extends relationship is carried as a raw attribute instead.
    state->currentRecord->metadata->SetAttributeValue("extends", kStringPtrToString(baseName));
}
KOALA_INTEROP_V2(ProgramBuilder_SetBase, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddInterface(KNativePointer self, const KStringPtr &ifaceName)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentRecord == nullptr) {
        return;
    }
    state->currentRecord->metadata->AddInterface(kStringPtrToString(ifaceName));
}
KOALA_INTEROP_V2(ProgramBuilder_AddInterface, KNativePointer, KStringPtr)

void impl_ProgramBuilder_BeginFunction(KNativePointer self, const KStringPtr &returnType,
                                       const KStringPtr &name, KBoolean isStatic)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr) {
        return;
    }
    Function function(kStringPtrToString(name), ark::panda_file::SourceLang::ETS);
    function.returnType = ark::pandasm::Type(kStringPtrToString(returnType), 0);
    uint32_t flags = ACC_PUBLIC;
    if (isStatic) {
        flags |= ACC_STATIC;
    }
    function.metadata->SetAccessFlags(flags);

    auto &table = isStatic ? state->program.functionStaticTable : state->program.functionInstanceTable;
    auto [iter, inserted] = table.emplace(kStringPtrToString(name), std::move(function));
    state->currentFunction = &iter->second;
    state->currentFunction->valueOfFirstParam = isStatic ? 0 : 1;
    state->currentIns = nullptr;
    state->maxRegUsed = 0;
}
KOALA_INTEROP_V4(ProgramBuilder_BeginFunction, KNativePointer, KStringPtr, KStringPtr, KBoolean)

void impl_ProgramBuilder_AddParam(KNativePointer self, const KStringPtr &type)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->params.emplace_back(ark::pandasm::Type(kStringPtrToString(type), 0),
                                                ark::panda_file::SourceLang::ETS);
}
KOALA_INTEROP_V2(ProgramBuilder_AddParam, KNativePointer, KStringPtr)

void impl_ProgramBuilder_SetCtor(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->metadata->SetAttribute("ctor");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetCtor, KNativePointer)

void impl_ProgramBuilder_SetCctor(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->metadata->SetAttribute("cctor");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetCctor, KNativePointer)

void impl_ProgramBuilder_SetNative(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->metadata->SetAttribute("native");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetNative, KNativePointer)

void impl_ProgramBuilder_SetAbstract(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->metadata->SetAttribute("noimpl");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetAbstract, KNativePointer)

void impl_ProgramBuilder_SetVarargs(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    state->currentFunction->metadata->SetAttribute("varargs");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetVarargs, KNativePointer)

void impl_ProgramBuilder_SetFinal(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentRecord == nullptr) {
        return;
    }
    state->currentRecord->metadata->SetAttribute("final");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetFinal, KNativePointer)

void impl_ProgramBuilder_SetExternal(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentRecord == nullptr) {
        return;
    }
    state->currentRecord->metadata->SetAttribute("external");
}
KOALA_INTEROP_DIRECT_V1(ProgramBuilder_SetExternal, KNativePointer)

void impl_ProgramBuilder_AddIns(KNativePointer self, const KStringPtr &opcodeName)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    Opcode opcode = OpcodeFromName(kStringPtrToString(opcodeName));
    if (static_cast<std::uint16_t>(opcode) == 0xFFFF) {
        state->lastError = "Unknown opcode: " + kStringPtrToString(opcodeName);
        return;
    }
    Ins instruction;
    instruction.opcode = opcode;
    state->currentFunction->AddInstruction(std::move(instruction));
    state->currentIns = &state->currentFunction->ins.back();
}
KOALA_INTEROP_V2(ProgramBuilder_AddIns, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddReg(KNativePointer self, KInt reg)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentIns == nullptr) {
        return;
    }
    // 0xFFFF is the accumulator sentinel; register operands never use it.
    if (reg < 0 || reg > std::numeric_limits<std::uint16_t>::max() - 1) {
        state->lastError = "Register index out of range: " + std::to_string(reg);
        return;
    }
    state->maxRegUsed = std::max(state->maxRegUsed, static_cast<uint32_t>(reg));
    state->currentIns->EmplaceReg(static_cast<std::uint16_t>(reg));
}
KOALA_INTEROP_DIRECT_V2(ProgramBuilder_AddReg, KNativePointer, KInt)

void impl_ProgramBuilder_AddImm(KNativePointer self, KLong imm)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentIns == nullptr) {
        return;
    }
    state->currentIns->EmplaceImm(static_cast<int64_t>(imm));
}
KOALA_INTEROP_DIRECT_V2(ProgramBuilder_AddImm, KNativePointer, KLong)

void impl_ProgramBuilder_AddImmF64(KNativePointer self, KDouble imm)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentIns == nullptr) {
        return;
    }
    state->currentIns->EmplaceImm(static_cast<double>(imm));
}
KOALA_INTEROP_DIRECT_V2(ProgramBuilder_AddImmF64, KNativePointer, KDouble)

void impl_ProgramBuilder_AddId(KNativePointer self, const KStringPtr &id)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentIns == nullptr) {
        return;
    }
    state->currentIns->EmplaceID(kStringPtrToString(id));
}
KOALA_INTEROP_V2(ProgramBuilder_AddId, KNativePointer, KStringPtr)

void impl_ProgramBuilder_SetLabel(KNativePointer self, const KStringPtr &name)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentIns == nullptr) {
        return;
    }
    state->currentIns->SetLabel(kStringPtrToString(name));
}
KOALA_INTEROP_V2(ProgramBuilder_SetLabel, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddLiteralArray(KNativePointer self, const KStringPtr &name)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr) {
        return;
    }
    std::string arrayName = kStringPtrToString(name);
    state->program.AddToLiteralArrayTable(LiteralArray::LiteralVector {}, arrayName);
    auto iter = state->program.literalarrayTable.find(arrayName);
    state->currentLiteralArray = (iter != state->program.literalarrayTable.end()) ? &iter->second : nullptr;
}
KOALA_INTEROP_V2(ProgramBuilder_AddLiteralArray, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddLiteralInt(KNativePointer self, KLong value)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentLiteralArray == nullptr) {
        return;
    }
    LiteralArray::Literal literal;
    state->program.arrayTypes.emplace(ark::pandasm::Type("i64", 1));
    literal.tag = ark::panda_file::LiteralTag::ARRAY_I64;
    literal.value = static_cast<uint64_t>(value);
    state->currentLiteralArray->literals.push_back(std::move(literal));
}
KOALA_INTEROP_DIRECT_V2(ProgramBuilder_AddLiteralInt, KNativePointer, KLong)

void impl_ProgramBuilder_AddLiteralF64(KNativePointer self, KDouble value)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentLiteralArray == nullptr) {
        return;
    }
    LiteralArray::Literal literal;
    state->program.arrayTypes.emplace(ark::pandasm::Type("f64", 1));
    literal.tag = ark::panda_file::LiteralTag::ARRAY_F64;
    literal.value = static_cast<double>(value);
    state->currentLiteralArray->literals.push_back(std::move(literal));
}
KOALA_INTEROP_DIRECT_V2(ProgramBuilder_AddLiteralF64, KNativePointer, KDouble)

void impl_ProgramBuilder_AddLiteralString(KNativePointer self, const KStringPtr &value)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentLiteralArray == nullptr) {
        return;
    }
    LiteralArray::Literal literal;
    auto stringType = ark::pandasm::Type::FromDescriptor(ark::panda_file::GetStringClassDescriptor(state->program.lang));
    state->program.arrayTypes.emplace(stringType, 1);
    literal.tag = ark::panda_file::LiteralTag::ARRAY_STRING;
    literal.value = kStringPtrToString(value);
    state->currentLiteralArray->literals.push_back(std::move(literal));
}
KOALA_INTEROP_V2(ProgramBuilder_AddLiteralString, KNativePointer, KStringPtr)

void impl_ProgramBuilder_AddCatch(KNativePointer self, const KStringPtr &exceptionRecord,
                                  const KStringPtr &tryBegin, const KStringPtr &tryEnd,
                                  const KStringPtr &catchBegin, const KStringPtr &catchEnd)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || state->currentFunction == nullptr) {
        return;
    }
    Function::CatchBlock block;
    block.exceptionRecord = kStringPtrToString(exceptionRecord);
    block.tryBeginLabel = kStringPtrToString(tryBegin);
    block.tryEndLabel = kStringPtrToString(tryEnd);
    block.catchBeginLabel = kStringPtrToString(catchBegin);
    block.catchEndLabel = kStringPtrToString(catchEnd);
    state->currentFunction->catchBlocks.push_back(std::move(block));
}
KOALA_INTEROP_V6(ProgramBuilder_AddCatch, KNativePointer, KStringPtr, KStringPtr, KStringPtr, KStringPtr, KStringPtr)

// pandasm lays the frame out as [locals: 0..regsNum-1][params: regsNum..].
// regsNum is therefore the number of *local* vregs, and each parameter is the
// register at regsNum + i. The flat builder lets callers reference any register
// directly, so derive the local count from the highest register actually used:
// params are the top `params.size()` registers, everything below them is local.
static void FinalizeRegisters(Function &function)
{
    uint32_t highest = 0;
    for (const auto &ins : function.ins) {
        for (std::size_t i = 0; i < ins.RegSize(); ++i) {
            highest = std::max(highest, static_cast<uint32_t>(ins.GetReg(i)));
        }
    }
    uint32_t params = static_cast<uint32_t>(function.params.size());
    function.regsNum = (highest + 1 >= params) ? (highest + 1 - params) : 0;
    function.valueOfFirstParam = static_cast<int64_t>(function.regsNum) - 1;
}

KInt impl_ProgramBuilder_Emit(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr) {
        return -1;
    }
    for (auto &entry : state->program.functionStaticTable) {
        FinalizeRegisters(entry.second);
    }
    for (auto &entry : state->program.functionInstanceTable) {
        FinalizeRegisters(entry.second);
    }

    ark::panda_file::MemoryWriter writer;
    if (!ark::pandasm::AsmEmitter::Emit(&writer, state->program)) {
        state->lastError = ark::pandasm::AsmEmitter::GetLastError();
        state->output.clear();
        return -1;
    }
    state->output = writer.GetData();
    state->lastError.clear();
    return static_cast<KInt>(state->output.size());
}
KOALA_INTEROP_DIRECT_1(ProgramBuilder_Emit, KInt, KNativePointer)

KInt impl_ProgramBuilder_GetOutput(KNativePointer self, KNativePointer output, KInt capacity)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr || output == nullptr || capacity <= 0) {
        return 0;
    }
    // capacity must be the actual buffer length: the caller owns the backing
    // store and this copies min(output.size(), capacity) bytes into it.
    size_t count = std::min(state->output.size(), static_cast<size_t>(capacity));
    if (count > 0) {
        memcpy(output, state->output.data(), count);
    }
    return static_cast<KInt>(count);
}
KOALA_INTEROP_DIRECT_3(ProgramBuilder_GetOutput, KInt, KNativePointer, KNativePointer, KInt)

KStringPtr impl_ProgramBuilder_LastError(KNativePointer self)
{
    auto *state = reinterpret_cast<ProgramBuilderState *>(self);
    if (state == nullptr) {
        return KStringPtr("");
    }
    return stringToKStringPtr(state->lastError);
}
KOALA_INTEROP_1(ProgramBuilder_LastError, KStringPtr, KNativePointer)
