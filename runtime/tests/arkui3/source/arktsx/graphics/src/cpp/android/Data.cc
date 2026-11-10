/*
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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <cstring>
#include <cstdlib>
#include <cstdint>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define LOG_TAG "GraphicsAndroidData"

// Android Data structure - mimics SkData for Android platform
struct AndroidData {
    void* data;          // Pointer to the data (may be owned or not)
    KUInt length;        // Length of the data
    jboolean ownsData;   // Whether we own the data and should free it
    // Optional release callback for non-malloc-backed buffers (e.g. mmap'd files).
    // When set, it runs instead of free(); context is passed through unchanged.
    void (*releaseProc)(const void* ptr, void* context);
    void* releaseContext;

    AndroidData()
        : data(nullptr), length(0), ownsData(false),
          releaseProc(nullptr), releaseContext(nullptr) {}
};

// Finalizer for AndroidData
namespace {
    void dataFinalizer(AndroidData* data) {
        if (data->data != nullptr) {
            if (data->releaseProc != nullptr) {
                data->releaseProc(data->data, data->releaseContext);
            } else if (data->ownsData) {
                free(data->data);
            }
        }
        delete data;
    }
}

KNativePointer impl_Data_GetFinalizer() {
    return fnPtr<AndroidData>(dataFinalizer);
}
KOALA_INTEROP_DIRECT_0(Data_GetFinalizer, KNativePointer)

KUInt impl_Data_Size(KNativePointer dataPtr) {
    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    return data ? data->length : 0;
}
KOALA_INTEROP_1(Data_Size, KUInt, KNativePointer)

KNativePointer impl_Data_Data(KNativePointer dataPtr) {
    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    return data ? reinterpret_cast<KNativePointer>(data->data) : nullptr;
}
KOALA_INTEROP_1(Data_Data, KNativePointer, KNativePointer)

KBoolean impl_Data_IsEmpty(KNativePointer dataPtr) {
    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    return data ? (data->length == 0) : true;
}
KOALA_INTEROP_1(Data_IsEmpty, KBoolean, KNativePointer)

KNativePointer impl_Data_WritableData(KNativePointer dataPtr) {
    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    return data ? reinterpret_cast<KNativePointer>(data->data) : nullptr;
}
KOALA_INTEROP_DIRECT_1(Data_WritableData, KNativePointer, KNativePointer)

KBoolean impl_Data_Equals(KNativePointer dataPtr, KNativePointer otherPtr) {
    if (dataPtr == otherPtr) return true;
    if (!dataPtr || !otherPtr) return false;

    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    AndroidData* other = reinterpret_cast<AndroidData*>(otherPtr);

    if (data->length != other->length) return false;
    return memcmp(data->data, other->data, data->length) == 0;
}
KOALA_INTEROP_DIRECT_2(Data_Equals, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_Data_MakeFromBytes(KInteropBuffer bytesArray, KUInt offset, KUInt length) {
    // Copy the data (owned)
    void* data = malloc(length);
    if (!data) return nullptr;

    memcpy(data, reinterpret_cast<KByte*>(bytesArray.data) + offset, length);

    AndroidData* wrapper = new AndroidData();
    wrapper->data = data;
    wrapper->length = length;
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_3(Data_MakeFromBytes, KNativePointer, KInteropBuffer, KUInt, KUInt)

KNativePointer impl_Data_MakeFromString(const KStringPtr& str) {
    // Copy the string data (owned)
    KUInt length = str.length();
    void* data = malloc(length);
    if (!data) return nullptr;

    memcpy(data, reinterpret_cast<const KByte*>(str.data()), length);

    AndroidData* wrapper = new AndroidData();
    wrapper->data = data;
    wrapper->length = length;
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_1(Data_MakeFromString, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeWithoutCopy(KNativePointer memoryAddr, KUInt length) {
    // Wrap the data without copying (not owned)
    AndroidData* wrapper = new AndroidData();
    wrapper->data = reinterpret_cast<void*>(memoryAddr);
    wrapper->length = length;
    wrapper->ownsData = false;  // Don't own the data - caller manages it

    __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
        "MakeWithoutCopy: Wrapped data at %p with length %u (not owned)",
        wrapper->data, length);

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_2(Data_MakeWithoutCopy, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromMalloc(KNativePointer memoryAddr, KUInt length) {
    // Take ownership of the malloc'd data (freed by the finalizer via free())
    AndroidData* wrapper = new AndroidData();
    wrapper->data = reinterpret_cast<void*>(memoryAddr);
    wrapper->length = length;
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_2(Data_MakeFromMalloc, KNativePointer, KNativePointer, KUInt)

KNativePointer impl_Data_MakeFromFileName(const KStringPtr& path) {
    // Android doesn't support this directly - return nullptr
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
        "MakeFromFileName: Not supported on Android");
    return nullptr;
}
KOALA_INTEROP_1(Data_MakeFromFileName, KNativePointer, KStringPtr)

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

KNativePointer impl_Data_MakeFromMappedFile(const KStringPtr& path) {
    const int fd = open(path.c_str(), O_RDONLY);
    if (fd < 0) {
        return nullptr;
    }
    struct stat fileStat;
    if (fstat(fd, &fileStat) != 0 || fileStat.st_size <= 0 ||
        fileStat.st_size > static_cast<off_t>(UINT32_MAX)) {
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
    AndroidData* wrapper = new AndroidData();
    wrapper->data = address;
    wrapper->length = static_cast<KUInt>(size);
    wrapper->releaseProc = unmapMappedFile;
    wrapper->releaseContext = context;
    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_1(Data_MakeFromMappedFile, KNativePointer, KStringPtr)

KNativePointer impl_Data_MakeSubset(KNativePointer dataPtr, KUInt offset, KUInt length) {
    AndroidData* original = reinterpret_cast<AndroidData*>(dataPtr);
    if (!original || offset + length > original->length) {
        return nullptr;
    }

    // Copy the subset (owned)
    void* data = malloc(length);
    if (!data) return nullptr;

    memcpy(data, reinterpret_cast<KByte*>(original->data) + offset, length);

    AndroidData* wrapper = new AndroidData();
    wrapper->data = data;
    wrapper->length = length;
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_3(Data_MakeSubset, KNativePointer, KNativePointer, KUInt, KUInt)

KNativePointer impl_Data_MakeEmpty() {
    AndroidData* wrapper = new AndroidData();
    wrapper->data = nullptr;
    wrapper->length = 0;
    wrapper->ownsData = false;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_0(Data_MakeEmpty, KNativePointer)

KNativePointer impl_Data_MakeUninitialized(KInt length) {
    void* data = malloc(length);
    if (!data) return nullptr;

    AndroidData* wrapper = new AndroidData();
    wrapper->data = data;
    wrapper->length = static_cast<KUInt>(length);
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_1(Data_MakeUninitialized, KNativePointer, KInt)

KNativePointer impl_Data_MakeZeroInitialized(KUInt length) {
    void* data = calloc(length, 1);
    if (!data) return nullptr;

    AndroidData* wrapper = new AndroidData();
    wrapper->data = data;
    wrapper->length = length;
    wrapper->ownsData = true;

    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_DIRECT_1(Data_MakeZeroInitialized, KNativePointer, KUInt)

KBoolean impl_Data_CopyBytes(KNativePointer dataPtr, KInteropBuffer bytesArray, KUInt offset, KUInt length) {
    AndroidData* data = reinterpret_cast<AndroidData*>(dataPtr);
    if (!data) return false;

    KUInt copySize = (length < data->length) ? length : data->length;
    memcpy(reinterpret_cast<KByte*>(bytesArray.data) + offset, data->data, copySize);

    return true;
}
KOALA_INTEROP_V4(Data_CopyBytes, KNativePointer, KInteropBuffer, KUInt, KUInt)
