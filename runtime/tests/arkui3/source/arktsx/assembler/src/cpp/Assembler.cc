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

#include "assembly-parser.h"
#include "assembly-program.h"
#include "assembly-emitter.h"
#include "libarkfile/file_writer.h"

static void deleteAssembler(AssemblerState *state)
{
    delete state;
}
KNativePointer impl_Assembler_GetFinalizer()
{
    return fnPtr<AssemblerState>(&deleteAssembler);
}
KOALA_INTEROP_DIRECT_0(Assembler_GetFinalizer, KNativePointer)

KNativePointer impl_Assembler_Create()
{
    return reinterpret_cast<KNativePointer>(new AssemblerState());
}
KOALA_INTEROP_DIRECT_0(Assembler_Create, KNativePointer)

KInt impl_Assembler_Assemble(KNativePointer self, const KStringPtr &paSource)
{
    auto *state = reinterpret_cast<AssemblerState *>(self);
    if (state == nullptr) {
        return -1;
    }

    ark::pandasm::Parser parser;
    auto result = parser.Parse(kStringPtrToString(paSource), "memory.pa");
    if (!result) {
        state->lastError = result.Error().message;
        state->output.clear();
        return -1;
    }

    ark::pandasm::Program &program = result.Value();
    ark::panda_file::MemoryWriter writer;
    if (!ark::pandasm::AsmEmitter::Emit(&writer, program)) {
        state->lastError = ark::pandasm::AsmEmitter::GetLastError();
        state->output.clear();
        return -1;
    }

    state->output = writer.GetData();
    state->lastError.clear();
    return static_cast<KInt>(state->output.size());
}
KOALA_INTEROP_2(Assembler_Assemble, KInt, KNativePointer, KStringPtr)

KInt impl_Assembler_GetOutput(KNativePointer self, KNativePointer output, KInt capacity)
{
    auto *state = reinterpret_cast<AssemblerState *>(self);
    if (state == nullptr || output == nullptr || capacity <= 0) {
        return 0;
    }

    size_t count = std::min(state->output.size(), static_cast<size_t>(capacity));
    if (count > 0) {
        memcpy(output, state->output.data(), count);
    }
    return static_cast<KInt>(count);
}
KOALA_INTEROP_DIRECT_3(Assembler_GetOutput, KInt, KNativePointer, KNativePointer, KInt)

KStringPtr impl_Assembler_LastError(KNativePointer self)
{
    auto *state = reinterpret_cast<AssemblerState *>(self);
    if (state == nullptr) {
        return KStringPtr("");
    }
    return stringToKStringPtr(state->lastError);
}
KOALA_INTEROP_1(Assembler_LastError, KStringPtr, KNativePointer)
