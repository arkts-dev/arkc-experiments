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

#ifndef CAMERA_RING_BUFFER_H
#define CAMERA_RING_BUFFER_H

#include <atomic>
#include <cstring>
#include <vector>

// SPSC ring buffer for frame data using memcpy for bulk transfers.
// Positions are kept in [0, 2*capacity) to avoid unbounded growth on 32-bit.
struct FrameRingBuffer {
    std::vector<uint8_t> buffer;
    size_t capacity;
    size_t capacityMask;
    std::atomic<size_t> writePos{0};
    std::atomic<size_t> readPos{0};

    FrameRingBuffer(size_t cap) : capacity(cap) {
        size_t mask = 1;
        while (mask < cap) mask <<= 1;
        capacityMask = mask - 1;
        buffer.resize(mask);
    }

    void reset() {
        writePos.store(0, std::memory_order_release);
        readPos.store(0, std::memory_order_release);
    }

    size_t available() const {
        return writePos.load(std::memory_order_acquire) - readPos.load(std::memory_order_acquire);
    }

    size_t freeSpace() const {
        size_t cap = capacityMask + 1;
        size_t avail = available();
        return (avail < cap) ? (cap - avail - 1) : 0;
    }

    size_t write(const uint8_t* data, size_t len) {
        size_t free = freeSpace();
        size_t toWrite = (len < free) ? len : free;
        if (toWrite == 0) return 0;
        size_t w = writePos.load(std::memory_order_relaxed);
        size_t writeStart = w & capacityMask;
        size_t firstChunk = (capacityMask + 1) - writeStart;
        if (firstChunk > toWrite) firstChunk = toWrite;
        std::memcpy(&buffer[writeStart], data, firstChunk);
        if (firstChunk < toWrite)
            std::memcpy(&buffer[0], data + firstChunk, toWrite - firstChunk);
        writePos.store(w + toWrite, std::memory_order_release);
        return toWrite;
    }

    size_t read(uint8_t* out, size_t maxLen) {
        size_t avail = available();
        size_t toRead = (maxLen < avail) ? maxLen : avail;
        if (toRead == 0) return 0;
        size_t r = readPos.load(std::memory_order_relaxed);
        size_t readStart = r & capacityMask;
        size_t firstChunk = (capacityMask + 1) - readStart;
        if (firstChunk > toRead) firstChunk = toRead;
        std::memcpy(out, &buffer[readStart], firstChunk);
        if (firstChunk < toRead)
            std::memcpy(out + firstChunk, &buffer[0], toRead - firstChunk);
        readPos.store(r + toRead, std::memory_order_release);
        return toRead;
    }

    // Direct write API: caller fills buffer at positions
    // (directWritePos() + byteOffset) & capacityMask, then calls commitWrite().
    // Returns false if insufficient free space.
    bool beginDirectWrite(size_t& outMask, uint8_t*& outBuf, size_t needed) {
        if (freeSpace() < needed) return false;
        outMask = capacityMask;
        outBuf = buffer.data();
        return true;
    }

    size_t directWritePos() const {
        return writePos.load(std::memory_order_relaxed);
    }

    void commitWrite(size_t len) {
        writePos.store(writePos.load(std::memory_order_relaxed) + len,
                       std::memory_order_release);
    }
};

#endif // CAMERA_RING_BUFFER_H
