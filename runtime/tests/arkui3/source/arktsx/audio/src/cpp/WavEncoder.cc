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

#include "audio-interop.h"

#include <vector>
#include <cstring>
#include <mutex>
#include <cstdint>

// ---------------------------------------------------------------------------
// WAV header helpers (little-endian, 44-byte standard header)
// ---------------------------------------------------------------------------
static void writeLE16(uint8_t* p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
}
static void writeLE32(uint8_t* p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static void buildWavHeader(uint8_t* hdr, uint16_t channels, uint32_t sampleRate, uint32_t dataSize) {
    uint16_t bitsPerSample = 16;
    uint16_t blockAlign = channels * bitsPerSample / 8;
    uint32_t byteRate = sampleRate * blockAlign;

    memcpy(hdr, "RIFF", 4);
    writeLE32(hdr + 4, 36 + dataSize);
    memcpy(hdr + 8, "WAVE", 4);
    memcpy(hdr + 12, "fmt ", 4);
    writeLE32(hdr + 16, 16);
    writeLE16(hdr + 20, 1);                   // PCM
    writeLE16(hdr + 22, channels);
    writeLE32(hdr + 24, sampleRate);
    writeLE32(hdr + 28, byteRate);
    writeLE16(hdr + 32, blockAlign);
    writeLE16(hdr + 34, bitsPerSample);
    memcpy(hdr + 36, "data", 4);
    writeLE32(hdr + 40, dataSize);
}

// ---------------------------------------------------------------------------
// Per-instance encoder state
//
// Design: buffer all PCM data internally. On flush(), build the complete
// WAV (header + PCM) into outputBuffer. Caller reads it via readWav().
// This avoids the need to seek back and patch header sizes during streaming.
// ---------------------------------------------------------------------------
struct WavEncoderState {
    bool        opened{false};
    uint16_t    channels{0};
    uint32_t    sampleRate{0};

    // Accumulated PCM data (s16le interleaved)
    std::vector<uint8_t> pcmBuffer;
    uint32_t             totalPcmBytes{0};

    // Complete WAV output (header + PCM), populated by flush()
    std::vector<uint8_t> outputBuffer;
    bool                 flushed{false};

    std::mutex mutex;

    void cleanup() {
        std::lock_guard<std::mutex> lock(mutex);
        resetState();
    }

    void resetState() {
        opened = false;
        flushed = false;
        channels = 0;
        sampleRate = 0;
        totalPcmBytes = 0;
        pcmBuffer.clear();
        pcmBuffer.shrink_to_fit();
        outputBuffer.clear();
        outputBuffer.shrink_to_fit();
    }

    ~WavEncoderState() { cleanup(); }
};

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deleteEncoder(WavEncoderState* s) { delete s; }
KNativePointer impl_WavEncoder_GetFinalizer() {
    return fnPtr<WavEncoderState>(&deleteEncoder);
}
KOALA_INTEROP_DIRECT_0(WavEncoder_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_WavEncoder_Create() {
    return reinterpret_cast<KNativePointer>(new WavEncoderState());
}
KOALA_INTEROP_DIRECT_0(WavEncoder_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: open(sampleRate, channels)
// ---------------------------------------------------------------------------
KInt impl_WavEncoder_Open(KNativePointer self, KInt sampleRate, KInt channels) {
    auto* s = reinterpret_cast<WavEncoderState*>(self);
    if (!s) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);
    s->resetState();

    s->sampleRate = (uint32_t)sampleRate;
    s->channels = (uint16_t)channels;
    s->opened = true;

    return 0;
}
KOALA_INTEROP_DIRECT_3(WavEncoder_Open, KInt, KNativePointer, KInt, KInt)

// ---------------------------------------------------------------------------
// Interop: write(pointer pcmData, i32 length)
// ---------------------------------------------------------------------------
KInt impl_WavEncoder_Write(KNativePointer self, KNativePointer pcmData, KInt length) {
    auto* s = reinterpret_cast<WavEncoderState*>(self);
    if (!s || !s->opened || !pcmData || length <= 0) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);

    auto* bytes = static_cast<const uint8_t*>(pcmData);
    s->pcmBuffer.insert(s->pcmBuffer.end(), bytes, bytes + (size_t)length);
    s->totalPcmBytes += (uint32_t)length;

    return length;
}
KOALA_INTEROP_DIRECT_3(WavEncoder_Write, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: readWav(pointer output, i32 capacity)
//   Returns WAV bytes from the output buffer (populated by flush).
// ---------------------------------------------------------------------------
KInt impl_WavEncoder_ReadWav(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<WavEncoderState*>(self);
    if (!s || !output || capacity <= 0) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);
    if (!s->flushed) return 0;

    size_t toCopy = std::min((size_t)capacity, s->outputBuffer.size());
    if (toCopy == 0) return 0;

    memcpy(static_cast<uint8_t*>(output), s->outputBuffer.data(), toCopy);
    s->outputBuffer.erase(s->outputBuffer.begin(), s->outputBuffer.begin() + toCopy);

    return (KInt)toCopy;
}
KOALA_INTEROP_DIRECT_3(WavEncoder_ReadWav, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: flush(pointer output, i32 capacity)
//   Builds complete WAV and copies as much as fits into output.
// ---------------------------------------------------------------------------
KInt impl_WavEncoder_Flush(KNativePointer self, KNativePointer output, KInt capacity) {
    auto* s = reinterpret_cast<WavEncoderState*>(self);
    if (!s || !s->opened || !output || capacity <= 0) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);

    // Build complete WAV: header + all PCM data
    uint8_t header[44];
    buildWavHeader(header, s->channels, s->sampleRate, s->totalPcmBytes);

    s->outputBuffer.clear();
    s->outputBuffer.reserve(44 + s->totalPcmBytes);
    s->outputBuffer.insert(s->outputBuffer.end(), header, header + 44);
    s->outputBuffer.insert(s->outputBuffer.end(),
                           s->pcmBuffer.begin(), s->pcmBuffer.end());
    s->flushed = true;

    // Free PCM buffer since we've moved it into output
    s->pcmBuffer.clear();
    s->pcmBuffer.shrink_to_fit();

    // Copy to caller
    size_t toCopy = std::min((size_t)capacity, s->outputBuffer.size());
    if (toCopy == 0) return 0;

    memcpy(static_cast<uint8_t*>(output), s->outputBuffer.data(), toCopy);
    s->outputBuffer.erase(s->outputBuffer.begin(), s->outputBuffer.begin() + toCopy);

    s->opened = false;

    return (KInt)toCopy;
}
KOALA_INTEROP_DIRECT_3(WavEncoder_Flush, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: close()
// ---------------------------------------------------------------------------
void impl_WavEncoder_Close(KNativePointer self) {
    auto* s = reinterpret_cast<WavEncoderState*>(self);
    if (!s) return;
    s->cleanup();
}
KOALA_INTEROP_DIRECT_V1(WavEncoder_Close, KNativePointer)
