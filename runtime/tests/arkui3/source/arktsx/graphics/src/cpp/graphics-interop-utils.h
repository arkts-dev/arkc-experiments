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

#ifndef GRAPHICS_INTEROP_UTILS_H
#define GRAPHICS_INTEROP_UTILS_H

#include "common-interop.h"
#include "type-registry.h"

// Graphics pointer wrapper (replacement for ptr<T>())
template<typename T>
T* graphics_ptr(KNativePointer ptr) {
    if (ptr == nullptr) return nullptr;
    if (ptr == (KNativePointer)-1) {
        fprintf(stderr, "Invalid pointer for type %s\n", nativeTypeToString(static_cast<int>(nativeTypeFor<T>())));
        abort();
    }
#if DEBUG_TYPE_VALIDATION
    auto expected = nativeTypeFor<T>();
    if (isTypeUnknown(expected)) {
        fprintf(stderr, "Unknown type used in graphics_ptr (type not registered in type registry)\n");
        abort();
    }
    VALIDATE_POINTER(ptr, expected);
#endif
    return reinterpret_cast<T*>(ptr);
}

// Graphics reference wrapper (replacement for ref<T>())
template<typename T>
T& graphics_ref(KNativePointer ptr) {
    auto* p = graphics_ptr<T>(ptr);
    if (!p) {
        fprintf(stderr, "FATAL: null pointer dereference in graphics_ref<%s>\n",
            nativeTypeToString(static_cast<int>(nativeTypeFor<T>())));
        abort();
    }
    return *p;
}

// Helper for registering newly created objects
template<typename T>
KNativePointer graphics_register_ptr(T* obj) {
    if (obj == nullptr) return nullptr;
    KNativePointer ptr = nativePtr(obj);
    REGISTER_POINTER(ptr, nativeTypeFor<T>(), true);  // unmanaged objects are reusable
    return ptr;
}

// Rebuild the 64-bit color space pointer of an ImageInfo passed as KInt[6]
// (halves at [2] and [3]). The halves travel as signed 32-bit ints, so they
// must be masked: sign-extending the low half would sink the whole address to
// 0xffffffffXXXXXXXX the moment its bit 31 is set, and the ref count would be
// taken on that garbage. Half the heap addresses are like that, which is why
// the crash comes and goes with ASLR.
inline KNativePointer graphics_colorSpacePtrFromImageInfo(const KInt* imageInfoData) {
    return reinterpret_cast<KNativePointer>(
        (static_cast<std::uintptr_t>(imageInfoData[2]) & 0xFFFFFFFF) |
        ((static_cast<std::uintptr_t>(imageInfoData[3]) & 0xFFFFFFFF) << 0x20));
}

// Helper for reference-counted types (SkRefCnt)
template<typename T>
KNativePointer graphics_register_refptr(T* obj) {
    if (obj == nullptr) return nullptr;
    obj->ref();  // Take ownership
    KNativePointer ptr = nativePtr(obj);
    REGISTER_POINTER(ptr, nativeTypeFor<T>(), false);  // managed objects are not reusable
    return ptr;
}

// Helper for already-owned reference-counted types (SkRefCnt)
// Use when you already have ownership (e.g., from release() call)
template<typename T>
KNativePointer graphics_register_existing_refptr(T* obj) {
    if (obj == nullptr) return nullptr;
    KNativePointer ptr = nativePtr(obj);
    REGISTER_POINTER(ptr, nativeTypeFor<T>(), false);  // managed objects are not reusable
    return ptr;
}

// Helper for unregistering objects (use in finalizers)
template<typename T>
void graphics_unregister_ptr(T* obj) {
    if (obj == nullptr) return;
    UNREGISTER_POINTER(nativePtr(obj));
}

#endif // GRAPHICS_INTEROP_UTILS_H
