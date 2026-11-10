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

#include "rosen-interop.h"

#include <cstdlib>
#include <cstring>
#include <fstream>

static void deleteRosenData(RosenData* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_Data_GetFinalizer() {
    return fnPtr<RosenData>(&deleteRosenData);
}
KOALA_INTEROP_DIRECT_0(Data_GetFinalizer, KNativePointer)

KUInt impl_Data_GetSize(KNativePointer dataPtr) {
    return static_cast<KUInt>(graphics_ptr<RosenData>(dataPtr)->getSize());
}
KOALA_INTEROP_DIRECT_1(Data_GetSize, KUInt, KNativePointer)

KInteropBuffer impl_Data_Bytes(KNativePointer dataPtr, KUInt offset, KUInt length) {
    auto memory = new KByte[length];
    memcpy(memory, reinterpret_cast<const KByte*>(graphics_ptr<RosenData>(dataPtr)->bytes()) + offset, length);
    return KInteropBuffer(length, reinterpret_cast<KNativePointer>(memory), 0, [](KInt resourceId){});
}
KOALA_INTEROP_3(Data_Bytes, KInteropBuffer, KNativePointer, KUInt, KUInt)

KBoolean impl_Data_CopyBytes(KNativePointer dataPtr, KInteropBuffer srcBytes, KUInt offset) {
    auto* instance = graphics_ptr<RosenData>(dataPtr);
    auto length = srcBytes.length;
    int copySize = length;
    bool result = true;
    if (offset + length > instance->size) {
        copySize = instance->size - offset;
        result = false;
    }
    memcpy(reinterpret_cast<KByte*>(instance->writable_data()) + offset, srcBytes.data, copySize);
    return result;
}
KOALA_INTEROP_3(Data_CopyBytes, KBoolean, KNativePointer, KInteropBuffer, KUInt)

KBoolean impl_Data_Equals(KNativePointer dataPtr, KNativePointer otherPtr) {
    return graphics_ptr<RosenData>(dataPtr)->equals(graphics_ptr<RosenData>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Data_Equals, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_Data_MakeFromBytes(KInteropBuffer bytesArray, KUInt offset, KUInt length) {
    auto* bytes = reinterpret_cast<KByte*>(malloc(length));
    if (!bytes) return nullptr;
    memcpy(bytes, reinterpret_cast<KByte*>(bytesArray.data) + offset, length);
    auto* data = new RosenData(bytes, length, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_3(Data_MakeFromBytes, KNativePointer, KInteropBuffer, KUInt, KUInt)

KNativePointer impl_Data_MakeWithoutCopy(KNativePointer memoryAddr, KUInt length) {
    auto* data = new RosenData(reinterpret_cast<void*>(memoryAddr), length, false);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_2(Data_MakeWithoutCopy, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromMalloc(KNativePointer memoryAddr, KUInt length) {
    auto* data = new RosenData(reinterpret_cast<void*>(memoryAddr), length, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_2(Data_MakeFromMalloc, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromFileName(const KStringPtr& path) {
    // Read file contents into memory
    std::ifstream file(path.c_str(), std::ios::binary | std::ios::ate);
    if (!file.is_open()) {
        // Return an empty data object for missing files (matches SkData behavior)
        auto* data = new RosenData(nullptr, 0, false);
        return graphics_register_ptr(data);
    }
    std::streamsize size = file.tellg();
    file.seekg(0, std::ios::beg);
    auto* buffer = malloc(size);
    if (!buffer) {
        auto* data = new RosenData(nullptr, 0, false);
        return graphics_register_ptr(data);
    }
    if (!file.read(reinterpret_cast<char*>(buffer), size)) {
        free(buffer);
        auto* data = new RosenData(nullptr, 0, false);
        return graphics_register_ptr(data);
    }
    auto* data = new RosenData(buffer, size, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_1(Data_MakeFromFileName, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeFromMappedFile(const KStringPtr& path) {
    // Rosen has no mmap-backed Data type with a release proc, so read into an
    // owned buffer. Returns nullptr on failure (missing/unreadable/empty file).
    std::ifstream file(path.c_str(), std::ios::binary | std::ios::ate);
    if (!file.is_open()) {
        return nullptr;
    }
    std::streamsize size = file.tellg();
    file.seekg(0, std::ios::beg);
    if (size <= 0) {
        return nullptr;
    }
    auto* buffer = malloc(size);
    if (!buffer) {
        return nullptr;
    }
    if (!file.read(reinterpret_cast<char*>(buffer), size)) {
        free(buffer);
        return nullptr;
    }
    auto* data = new RosenData(buffer, size, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_1(Data_MakeFromMappedFile, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeSubset(KNativePointer dataPtr, KUInt offset, KUInt length) {
    auto* instance = graphics_ptr<RosenData>(dataPtr);
    auto* bytes = reinterpret_cast<KByte*>(malloc(length));
    if (!bytes) return nullptr;
    memcpy(bytes, reinterpret_cast<const KByte*>(instance->bytes()) + offset, length);
    auto* data = new RosenData(bytes, length, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_3(Data_MakeSubset, KNativePointer, KNativePointer, KUInt, KUInt)

KNativePointer impl_Data_MakeEmpty() {
    auto* data = new RosenData(nullptr, 0, false);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_0(Data_MakeEmpty, KNativePointer)

KNativePointer impl_Data_MakeUninitialized(KInt length) {
    auto* bytes = malloc(length);
    if (!bytes) return nullptr;
    auto* data = new RosenData(bytes, length, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_1(Data_MakeUninitialized, KNativePointer, KInt)

KNativePointer impl_Data_MakeZeroInitialized(KUInt length) {
    auto* bytes = calloc(1, length);
    if (!bytes) return nullptr;
    auto* data = new RosenData(bytes, length, true);
    return graphics_register_ptr(data);
}
KOALA_INTEROP_DIRECT_1(Data_MakeZeroInitialized, KNativePointer, KUInt)

KNativePointer impl_Data_WritableData(KNativePointer dataPtr) {
    return reinterpret_cast<KNativePointer>(graphics_ptr<RosenData>(dataPtr)->writable_data());
}
KOALA_INTEROP_DIRECT_1(Data_WritableData, KNativePointer, KNativePointer)
