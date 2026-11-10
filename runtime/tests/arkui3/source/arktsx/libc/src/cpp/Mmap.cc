/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "libc-interop.h"

#ifndef KOALA_WINDOWS
#include <sys/mman.h>
#endif

// Wrapper structure for a memory-mapped region. The destructor unmaps the region,
// so mappings are released even if the peer is garbage-collected without close().
struct MmapRegion {
    void* addr;
    size_t length;

    MmapRegion(void* addr = nullptr, size_t length = 0) : addr(addr), length(length) {}
    ~MmapRegion() {
        if (addr != nullptr) {
#ifndef KOALA_WINDOWS
            munmap(addr, length);
#endif
            addr = nullptr;
        }
    }
};

static void deleteMmapRegion(MmapRegion* region) {
    delete region;
}

KNativePointer impl_Mmap_GetFinalizer() {
    return fnPtr<MmapRegion>(&deleteMmapRegion);
}
KOALA_INTEROP_DIRECT_0(Mmap_GetFinalizer, KNativePointer)

// Mmap.map(i64 length, i32 prot, i32 flags, i32 fd, i64 offset)
KNativePointer impl_Mmap_Map(KLong length, KInt prot, KInt flags, KInt fd, KLong offset) {
    if (length <= 0) {
        return nullptr;
    }
#ifndef KOALA_WINDOWS
    void* addr = mmap(nullptr, static_cast<size_t>(length), static_cast<int>(prot),
                      static_cast<int>(flags), static_cast<int>(fd), static_cast<off_t>(offset));
    if (addr == MAP_FAILED) {
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(new MmapRegion(addr, static_cast<size_t>(length)));
#else
    return nullptr;
#endif
}
KOALA_INTEROP_DIRECT_5(Mmap_Map, KNativePointer, KLong, KInt, KInt, KInt, KLong)

// close()
KInt impl_Mmap_Close(KNativePointer self) {
    MmapRegion* region = reinterpret_cast<MmapRegion*>(self);
    if (!region || region->addr == nullptr) {
        return -1;
    }
#ifndef KOALA_WINDOWS
    int result = munmap(region->addr, region->length);
    region->addr = nullptr; // prevent double unmap in destructor
    return result == 0 ? 0 : -1;
#else
    region->addr = nullptr;
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_1(Mmap_Close, KInt, KNativePointer)

// data()
KNativePointer impl_Mmap_Data(KNativePointer self) {
    MmapRegion* region = reinterpret_cast<MmapRegion*>(self);
    if (!region) {
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(region->addr);
}
KOALA_INTEROP_DIRECT_1(Mmap_Data, KNativePointer, KNativePointer)

// length()
KLong impl_Mmap_Length(KNativePointer self) {
    MmapRegion* region = reinterpret_cast<MmapRegion*>(self);
    if (!region) {
        return 0;
    }
    return static_cast<KLong>(region->length);
}
KOALA_INTEROP_DIRECT_1(Mmap_Length, KLong, KNativePointer)
