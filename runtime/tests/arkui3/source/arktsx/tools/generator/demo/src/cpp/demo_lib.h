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

/**
 * demo_lib.h — utility helpers for the demo native library.
 *
 * Provides:
 *  - read_T/write_T typed accessors for raw byte buffers (KNativePointer)
 *  - alloc_object / make_pointer_return helpers
 *  - noop_finalizer
 *
 * These helpers are used by demo_existing_c_api.cc (the C API adapter) and
 * demo_native_overrides.cc (the [NativeCustom] escape-hatch implementations).
 */

#pragma once

#include "demo-interop.h"
#include "generated/dataclass-layout.gen.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <vector>

// ─────────────────────────────────────────────────────────────────────────────
// Finalizer helpers
// ─────────────────────────────────────────────────────────────────────────────

inline void noop_finalizer(void*) {}

// ─────────────────────────────────────────────────────────────────────────────
// Sequence / array helpers
// ─────────────────────────────────────────────────────────────────────────────

/**
 * Wraps a vector of KNativePointer into a KReturnArray with a length prefix.
 * The returned array is heap-allocated and freed by the delete[] deleter.
 */
inline KReturnArray<KNativePointer> make_pointer_return(const std::vector<KNativePointer>& payload)
{
    auto* data = new KNativePointer[payload.size()];
    std::copy(payload.begin(), payload.end(), data);
    return { data, payload.size(), [](KNativePointer* ptr) { delete[] ptr; } };
}

/**
 * Allocate a native buffer of the given byte size.
 * If zeroInit is true, the buffer is zero-initialised.
 */
inline KNativePointer alloc_object(size_t size, bool zeroInit = false)
{
    auto* raw = std::malloc(size);
    if (raw == nullptr) return nullptr;
    if (zeroInit) {
        std::memset(raw, 0, size);
    }
    return reinterpret_cast<KNativePointer>(raw);
}
