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

#include "cv-interop.h"
#include <cstdint>
#include <new>
#include <vector>

// Per-session frame-op state. The flood-fill work buffer holds packed linear
// pixel indices (at most one push per pixel — the mask byte is zeroed on
// push — so pixelCount entries always suffice, 4 bytes/pixel). It is a plain
// instance member: owned by the session, reused across calls, and freed by
// the session finalizer. A per-frame pipeline creates one session and keeps
// it; no static or thread-local storage is involved. Not thread-safe: use one
// session per worker thread.
struct FrameOpsSessionState {
    std::vector<int32_t> scratch;
};

static void deleteSession(FrameOpsSessionState* s) {
    delete s;
}

KNativePointer impl_FrameOpsSession_GetFinalizer() {
    return fnPtr<FrameOpsSessionState>(&deleteSession);
}
KOALA_INTEROP_DIRECT_0(FrameOpsSession_GetFinalizer, KNativePointer)

KNativePointer impl_FrameOpsSession_Create() {
    return reinterpret_cast<KNativePointer>(new FrameOpsSessionState());
}
KOALA_INTEROP_DIRECT_0(FrameOpsSession_Create, KNativePointer)

// Connected-component labeling (4-connectivity) over a binary mask. Consumes
// the mask in place. Writes up to maxBlobs int32 records
// (x, y, area, minX, minY, maxX, maxY) into outBlobs and returns the number
// written.
KInt impl_FrameOpsSession_ConnectedComponents(KNativePointer self, KNativePointer maskData,
                                              KInt width, KInt height, KInt maxBlobs,
                                              KNativePointer outBlobs) {
    auto* s = reinterpret_cast<FrameOpsSessionState*>(self);
    uint8_t* mask = reinterpret_cast<uint8_t*>(maskData);
    int32_t* out = reinterpret_cast<int32_t*>(outBlobs);
    if (!s || !mask || !out || width <= 0 || height <= 0 || maxBlobs <= 0) return 0;
    // outBlobs receives direct int32 writes; reject misaligned buffers.
    if (reinterpret_cast<uintptr_t>(out) & 3) return 0;

    const size_t pixelCount = static_cast<size_t>(width) * static_cast<size_t>(height);
    // Cap the work buffer at a mobile-sane 64 MiB: 2^24 pixels (16.7M) still
    // covers 4K masks. Larger inputs return 0 rather than attempting the
    // allocation.
    if (pixelCount > (1u << 24)) return 0;
    std::vector<int32_t>& scratch = s->scratch;
    if (scratch.size() < pixelCount) {
        try {
            scratch.resize(pixelCount);
        } catch (const std::bad_alloc&) {
            return 0;
        }
    } else if (scratch.size() > pixelCount * 8) {
        // Grossly oversized after a transient large frame; release the tail
        // so one still capture cannot pin memory for the session's lifetime.
        try {
            scratch = std::vector<int32_t>(pixelCount);
        } catch (const std::bad_alloc&) {
            return 0;
        }
    }
    int32_t* stack = scratch.data();
    int count = 0;
    for (int y = 0; y < height && count < maxBlobs; y++) {
        for (int x = 0; x < width && count < maxBlobs; x++) {
            const size_t seed = static_cast<size_t>(y) * width + x;
            if (mask[seed] == 0) continue;
            int area = 0;
            long long sx = 0;
            long long sy = 0;
            int minX = width, maxX = -1, minY = height, maxY = -1;
            int top = 0;
            stack[top++] = static_cast<int32_t>(seed);
            mask[seed] = 0;
            while (top > 0) {
                const size_t c = static_cast<size_t>(stack[--top]);
                const int cx = static_cast<int>(c % static_cast<size_t>(width));
                const int cy = static_cast<int>(c / static_cast<size_t>(width));
                area++;
                sx += cx;
                sy += cy;
                if (cx < minX) minX = cx;
                if (cx > maxX) maxX = cx;
                if (cy < minY) minY = cy;
                if (cy > maxY) maxY = cy;
                if (cx > 0 && mask[c - 1]) { mask[c - 1] = 0; stack[top++] = static_cast<int32_t>(c - 1); }
                if (cx < width - 1 && mask[c + 1]) { mask[c + 1] = 0; stack[top++] = static_cast<int32_t>(c + 1); }
                if (cy > 0 && mask[c - width]) { mask[c - width] = 0; stack[top++] = static_cast<int32_t>(c - width); }
                if (cy < height - 1 && mask[c + width]) { mask[c + width] = 0; stack[top++] = static_cast<int32_t>(c + width); }
            }
            // One record = 7 int32 fields (x, y, area, minX, minY, maxX, maxY);
            // keep the stride in sync with FrameOpsSession.BLOB_RECORD_BYTES
            // (lib/frame-ops.ets) and the IDL contract above.
            out[static_cast<size_t>(count) * 7 + 0] = static_cast<int32_t>(sx / area);
            out[static_cast<size_t>(count) * 7 + 1] = static_cast<int32_t>(sy / area);
            out[static_cast<size_t>(count) * 7 + 2] = area;
            out[static_cast<size_t>(count) * 7 + 3] = minX;
            out[static_cast<size_t>(count) * 7 + 4] = minY;
            out[static_cast<size_t>(count) * 7 + 5] = maxX;
            out[static_cast<size_t>(count) * 7 + 6] = maxY;
            count++;
        }
    }
    return count;
}
KOALA_INTEROP_DIRECT_6(FrameOpsSession_ConnectedComponents, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt, KNativePointer)

// Release the flood-fill work buffer now (it can reach 64 MiB after a 4K
// frame) instead of waiting for the finalizer. The session state itself stays
// alive — the finalizer frees it — so double close is safe and the session
// remains usable: the buffer simply regrows on the next call.
void impl_FrameOpsSession_Close(KNativePointer self) {
    auto* s = reinterpret_cast<FrameOpsSessionState*>(self);
    if (!s) return;
    s->scratch = std::vector<int32_t>();
}
KOALA_INTEROP_DIRECT_V1(FrameOpsSession_Close, KNativePointer)
