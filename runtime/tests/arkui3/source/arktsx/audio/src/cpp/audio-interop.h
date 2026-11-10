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

#ifndef AUDIO_INTEROP_H
#define AUDIO_INTEROP_H

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <vector>
#include <atomic>
#include <algorithm>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// ---------------------------------------------------------------------------
// Lock-free SPSC ring buffer (power-of-2 sized)
// Shared between AudioPlayer and AudioRecorder.
// ---------------------------------------------------------------------------
struct RingBuffer {
    std::vector<uint8_t> buf;
    size_t mask;
    alignas(64) std::atomic<size_t> readPos{0};
    alignas(64) std::atomic<size_t> writePos{0};

    explicit RingBuffer(size_t size) {
        size_t s = 1;
        while (s < size) s <<= 1;
        buf.resize(s);
        mask = s - 1;
    }

    size_t capacity() const { return mask + 1; }

    size_t availableRead() const {
        size_t r = readPos.load(std::memory_order_acquire);
        size_t w = writePos.load(std::memory_order_acquire);
        return w - r;
    }

    size_t availableWrite() const {
        return capacity() - availableRead();
    }

    size_t write(const uint8_t* data, size_t len) {
        size_t w = writePos.load(std::memory_order_relaxed);
        size_t avail = availableWrite();
        len = std::min(len, avail);
        if (len == 0) return 0;

        size_t wIdx = w & mask;
        size_t firstChunk = std::min(len, capacity() - wIdx);
        memcpy(buf.data() + wIdx, data, firstChunk);
        if (firstChunk < len) {
            memcpy(buf.data(), data + firstChunk, len - firstChunk);
        }
        writePos.store(w + len, std::memory_order_release);
        return len;
    }

    size_t read(uint8_t* data, size_t len) {
        size_t r = readPos.load(std::memory_order_relaxed);
        size_t avail = availableRead();
        len = std::min(len, avail);
        if (len == 0) return 0;

        size_t rIdx = r & mask;
        size_t firstChunk = std::min(len, capacity() - rIdx);
        memcpy(data, buf.data() + rIdx, firstChunk);
        if (firstChunk < len) {
            memcpy(data + firstChunk, buf.data(), len - firstChunk);
        }
        readPos.store(r + len, std::memory_order_release);
        return len;
    }

    void reset() {
        readPos.store(0, std::memory_order_relaxed);
        writePos.store(0, std::memory_order_relaxed);
    }
};

// Type conversions
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}

#endif // AUDIO_INTEROP_H
