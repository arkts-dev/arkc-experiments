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

#include "SkData.h"

#include "graphics-interop.h"

#ifndef KOALA_WINDOWS
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

static void deleteData(SkData* data) {
    graphics_unregister_ptr(data);
    data->unref();
}

KNativePointer impl_Data_GetFinalizer() {
    return fnPtr<SkData>(&deleteData);
}
KOALA_INTEROP_DIRECT_0(Data_GetFinalizer, KNativePointer)

KUInt impl_Data_GetSize(KNativePointer dataPtr) {
    return graphics_ptr<SkData>(dataPtr)->size();
}
KOALA_INTEROP_DIRECT_1(Data_GetSize, KUInt, KNativePointer)

KInteropBuffer impl_Data_Bytes(KNativePointer dataPtr, KUInt offset, KUInt length) {
    auto memory = new KByte[length];
    memcpy(memory, reinterpret_cast<const KByte*>(graphics_ptr<SkData>(dataPtr)->bytes() + offset), length);
    return KInteropBuffer(length, reinterpret_cast<KNativePointer>(memory), 0, [](KInt resourceId){});
}
KOALA_INTEROP_3(Data_Bytes, KInteropBuffer, KNativePointer, KUInt, KUInt)

KBoolean impl_Data_CopyBytes(KNativePointer dataPtr, KInteropBuffer srcBytes, KUInt offset) {
    auto* instance = graphics_ptr<SkData>(dataPtr);
    auto length = srcBytes.length;
    int copySize = length;
    bool result = true;
    if (offset + length > (long int) instance->size()) {
      copySize = instance->size() - offset;
      result = false;
    }
    memcpy(reinterpret_cast<KByte*>(instance->writable_data()) + offset, srcBytes.data, copySize);
    return result;
}
KOALA_INTEROP_3(Data_CopyBytes, KBoolean, KNativePointer, KInteropBuffer, KUInt)

KBoolean impl_Data_Equals(KNativePointer dataPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkData>(dataPtr)->equals(graphics_ptr<SkData>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Data_Equals, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_Data_MakeFromBytes(KInteropBuffer bytesArray, KUInt offset, KUInt length) {
    auto* bytes = reinterpret_cast<KByte*>(malloc(length));
    if (!bytes) return nullptr;
    memcpy(bytes, reinterpret_cast<KByte*>(bytesArray.data) + offset, length);
    return graphics_register_refptr(SkData::MakeFromMalloc(bytes, length).release());
}
KOALA_INTEROP_3(Data_MakeFromBytes, KNativePointer, KInteropBuffer, KUInt, KUInt)

KNativePointer impl_Data_MakeFromString(const KStringPtr& str) {
    auto* bytes = reinterpret_cast<KByte*>(malloc(str.length()));
    if (!bytes) return nullptr;
    memcpy(bytes, reinterpret_cast<KByte*>(str.data()), str.length());
    return graphics_register_refptr(SkData::MakeFromMalloc(bytes, str.length()).release());
}
KOALA_INTEROP_1(Data_MakeFromString, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeWithoutCopy(KNativePointer memoryAddr, KUInt length) {
    return graphics_register_refptr(SkData::MakeWithoutCopy(reinterpret_cast<void*>(memoryAddr), length).release());
}
KOALA_INTEROP_DIRECT_2(Data_MakeWithoutCopy, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromMalloc(KNativePointer memoryAddr, KUInt length) {
    return graphics_register_refptr(SkData::MakeFromMalloc(reinterpret_cast<void*>(memoryAddr), length).release());
}
KOALA_INTEROP_DIRECT_2(Data_MakeFromMalloc, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromFileName(const KStringPtr& path) {
    return graphics_register_refptr(SkData::MakeFromFileName(path.c_str()).release());
}
KOALA_INTEROP_1(Data_MakeFromFileName, KNativePointer, KStringPtr)

#ifndef KOALA_WINDOWS
namespace {
    struct MappedFileContext {
        void* address;
        size_t length;
    };

    void unmapMappedFile(const void* ptr, void* context) {
        auto* mapped = static_cast<MappedFileContext*>(context);
        if (mapped->address != nullptr) {
            munmap(mapped->address, mapped->length);
        }
        delete mapped;
    }
}
#endif

KNativePointer impl_Data_MakeFromMappedFile(const KStringPtr& path) {
#ifndef KOALA_WINDOWS
    const int fd = open(path.c_str(), O_RDONLY);
    if (fd < 0) {
        return nullptr;
    }
    struct stat fileStat;
    if (fstat(fd, &fileStat) != 0 || fileStat.st_size <= 0) {
        close(fd);
        return nullptr;
    }
    const size_t size = static_cast<size_t>(fileStat.st_size);
    void* address = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (address == MAP_FAILED) {
        return nullptr;
    }
    auto* context = new MappedFileContext{address, size};
    return graphics_register_refptr(SkData::MakeWithProc(address, size, unmapMappedFile, context).release());
#else
    return nullptr;
#endif
}
KOALA_INTEROP_1(Data_MakeFromMappedFile, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeSubset(KNativePointer dataPtr, KUInt offset, KUInt length) {
    auto* instance = graphics_ptr<SkData>(dataPtr);
    return graphics_register_refptr(SkData::MakeSubset(instance, offset, length).release());
}
KOALA_INTEROP_DIRECT_3(Data_MakeSubset, KNativePointer, KNativePointer, KUInt, KUInt)

KNativePointer impl_Data_MakeEmpty() {
    return graphics_register_refptr(SkData::MakeEmpty().release());
}
KOALA_INTEROP_DIRECT_0(Data_MakeEmpty, KNativePointer)

KNativePointer impl_Data_MakeUninitialized(KInt length) {
    return graphics_register_refptr(SkData::MakeUninitialized(length).release());
}
KOALA_INTEROP_DIRECT_1(Data_MakeUninitialized, KNativePointer, KInt)

KNativePointer impl_Data_MakeZeroInitialized(KUInt length) {
    return graphics_register_refptr(SkData::MakeZeroInitialized(length).release());
}
KOALA_INTEROP_DIRECT_1(Data_MakeZeroInitialized, KNativePointer, KUInt)

KNativePointer impl_Data_WritableData(KNativePointer dataPtr) {
    return reinterpret_cast<KNativePointer>(graphics_ptr<SkData>(dataPtr)->writable_data());
}
KOALA_INTEROP_DIRECT_1(Data_WritableData, KNativePointer, KNativePointer)
