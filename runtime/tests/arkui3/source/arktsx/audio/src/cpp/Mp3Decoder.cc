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

// Enable stdio in dr_mp3 for file-based streaming
#define DR_MP3_IMPLEMENTATION
#include "dr_mp3.h"

#include <vector>
#include <cstring>
#include <mutex>

// ---------------------------------------------------------------------------
// Per-instance decoder state
// ---------------------------------------------------------------------------
struct Mp3DecoderState {
    enum class Mode { None, File, Memory, Streaming };

    Mode        mode{Mode::None};
    drmp3       mp3{};
    bool        mp3Init{false};

    // Streaming mode: dr_mp3 reads through the callbacks below from the
    // unconsumed region [streamOffset, streamBuffer.size()) of the bytes fed
    // so far. One drmp3 instance lives for the whole stream — no per-feed
    // re-init, no brute-force seek, each byte decoded exactly once (the
    // re-init design was O(n^2): every resumed position re-decoded the whole
    // prefix, and the buffer grew to the full track). The consumed prefix is
    // compacted in feed() so retention is bounded by the feed-ahead window.
    std::vector<uint8_t> streamBuffer;
    size_t               streamOffset{0};
    bool                 streamFinished{false};

    std::mutex mutex;

    void cleanup() {
        std::lock_guard<std::mutex> lock(mutex);
        if (mp3Init) { drmp3_uninit(&mp3); mp3Init = false; }
        streamBuffer.clear();
        streamOffset = 0;
        streamFinished = false;
        mode = Mode::None;
    }

    ~Mp3DecoderState() { cleanup(); }
};

// ---------------------------------------------------------------------------
// dr_mp3 data source over the streaming buffer. A read returning 0 makes
// dr_mp3 latch atEnd; feed() clears the flag once more input has arrived
// (atEnd is a public field of the pinned vendored header).
// ---------------------------------------------------------------------------
namespace {

size_t mp3StreamRead(void* user, void* out, size_t bytesToRead) {
    auto* s = static_cast<Mp3DecoderState*>(user);
    const size_t available = s->streamBuffer.size() - s->streamOffset;
    const size_t chunk = bytesToRead < available ? bytesToRead : available;
    if (chunk > 0) {
        memcpy(out, s->streamBuffer.data() + s->streamOffset, chunk);
        s->streamOffset += chunk;
    }
    return chunk;
}

drmp3_bool32 mp3StreamSeek(void* user, int offset, drmp3_seek_origin origin) {
    auto* s = static_cast<Mp3DecoderState*>(user);
    // The total stream length is unknown until the whole MP3 bitstream has
    // been fed, so SEEK_END must be rejected: drmp3_init() latches
    // streamLength from onSeek(0, SEEK_END) + onTell, and drmp3__on_read_clamped
    // then clamps every read to that snapshot. Reporting "the end of what's fed
    // so far" makes the decoder read 0 bytes forever once that initial window
    // is consumed. With SEEK_END refused, streamLength stays DRMP3_UINT64_MAX
    // (unknown) and reads are never clamped.
    if (origin == DRMP3_SEEK_END) {
        return DRMP3_FALSE;
    }
    // Offsets are relative to the current logical stream. SEEK_SET maps to
    // 0 (only requested by drmp3_init() before any compaction shifts the
    // window).
    int64_t base = 0;
    if (origin == DRMP3_SEEK_CUR) {
        base = static_cast<int64_t>(s->streamOffset);
    }
    const int64_t target = base + offset;
    if (target < 0 || static_cast<uint64_t>(target) > s->streamBuffer.size()) {
        return DRMP3_FALSE;
    }
    s->streamOffset = static_cast<size_t>(target);
    return DRMP3_TRUE;
}

drmp3_bool32 mp3StreamTell(void* user, drmp3_int64* position) {
    auto* s = static_cast<Mp3DecoderState*>(user);
    *position = static_cast<drmp3_int64>(s->streamOffset);
    return DRMP3_TRUE;
}

// 4 KiB is enough for drmp3_init() to find the first frame header.
constexpr size_t kStreamInitThreshold = 4096;
// Compact the consumed prefix once it dominates, keeping compaction itself
// amortized (the erase is O(remaining), which the threshold ratio bounds).
constexpr size_t kCompactThreshold = 65536;

} // namespace

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deleteDecoder(Mp3DecoderState* s) { delete s; }
KNativePointer impl_Mp3Decoder_GetFinalizer() {
    return fnPtr<Mp3DecoderState>(&deleteDecoder);
}
KOALA_INTEROP_DIRECT_0(Mp3Decoder_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_Mp3Decoder_Create() {
    return reinterpret_cast<KNativePointer>(new Mp3DecoderState());
}
KOALA_INTEROP_DIRECT_0(Mp3Decoder_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: initFile(String path)
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_InitFile(KNativePointer self, const KStringPtr& path) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s) return -1;

    s->cleanup();

    std::string pathStr = kStringPtrToString(path);
    if (!drmp3_init_file(&s->mp3, pathStr.c_str(), nullptr)) {
        return -2;
    }
    s->mp3Init = true;
    s->mode = Mp3DecoderState::Mode::File;
    return 0;
}
KOALA_INTEROP_2(Mp3Decoder_InitFile, KInt, KNativePointer, KStringPtr)

// ---------------------------------------------------------------------------
// Interop: initMemory(pointer data, i32 length)
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_InitMemory(KNativePointer self, KNativePointer data, KInt length) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !data || length <= 0) return -1;

    s->cleanup();

    auto* bytes = static_cast<const uint8_t*>(data);
    if (!drmp3_init_memory(&s->mp3, bytes, (size_t)length, nullptr)) {
        return -2;
    }
    s->mp3Init = true;
    s->mode = Mp3DecoderState::Mode::Memory;
    return 0;
}
KOALA_INTEROP_DIRECT_3(Mp3Decoder_InitMemory, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: initStreaming()
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_InitStreaming(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s) return -1;

    s->cleanup();
    s->mode = Mp3DecoderState::Mode::Streaming;
    return 0;
}
KOALA_INTEROP_DIRECT_1(Mp3Decoder_InitStreaming, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: feed(pointer data, i32 length)
//   Appends MP3 bytes to the streaming source and wakes a decoder that ran
//   dry. One drmp3 instance serves the whole stream.
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_Feed(KNativePointer self, KNativePointer data, KInt length) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !data || length <= 0) return -1;

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->mode != Mp3DecoderState::Mode::Streaming) return -2;

    auto* bytes = static_cast<const uint8_t*>(data);
    s->streamBuffer.insert(s->streamBuffer.end(), bytes, bytes + (size_t)length);

    if (!s->mp3Init && s->streamBuffer.size() >= kStreamInitThreshold) {
        if (drmp3_init(&s->mp3, mp3StreamRead, mp3StreamSeek, mp3StreamTell,
                       nullptr, s, nullptr)) {
            s->mp3Init = true;
        }
    }
    if (s->mp3Init) {
        // More input arrived: undo the end-of-stream latch a dry read set,
        // so the next decode() resumes exactly where it stopped.
        s->mp3.atEnd = DRMP3_FALSE;
    }

    if (s->streamOffset > kCompactThreshold &&
        s->streamOffset * 2 > s->streamBuffer.size()) {
        s->streamBuffer.erase(s->streamBuffer.begin(),
                              s->streamBuffer.begin() + s->streamOffset);
        s->streamOffset = 0;
    }

    return length;
}
KOALA_INTEROP_DIRECT_3(Mp3Decoder_Feed, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: finishStreaming()
// ---------------------------------------------------------------------------
void impl_Mp3Decoder_FinishStreaming(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s) return;

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->mode != Mp3DecoderState::Mode::Streaming) return;

    s->streamFinished = true;

    // Late start (small final chunk, never reached the init threshold).
    if (!s->mp3Init && !s->streamBuffer.empty()) {
        if (drmp3_init(&s->mp3, mp3StreamRead, mp3StreamSeek, mp3StreamTell,
                       nullptr, s, nullptr)) {
            s->mp3Init = true;
        }
    }
}
KOALA_INTEROP_DIRECT_V1(Mp3Decoder_FinishStreaming, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: decode(pointer output, i32 capacityBytes)
//   In streaming mode: returns 0 when the fed input ran dry (need more
//   feed(); the decoder resumes from where it stopped). The managed side
//   should read from ByteStream, feed(), then decode again.
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_Decode(KNativePointer self, KNativePointer output, KInt capacityBytes) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init || !output || capacityBytes <= 0) return 0;

    drmp3_uint32 channels = s->mp3.channels;
    if (channels == 0) return 0;
    drmp3_uint64 maxFrames = (drmp3_uint64)capacityBytes / (channels * sizeof(drmp3_int16));

    auto* out = static_cast<drmp3_int16*>(output);
    drmp3_uint64 decoded = drmp3_read_pcm_frames_s16(&s->mp3, maxFrames, out);

    return (KInt)decoded;
}
KOALA_INTEROP_DIRECT_3(Mp3Decoder_Decode, KInt, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Interop: getSampleRate()
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_GetSampleRate(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init) return 0;
    return (KInt)s->mp3.sampleRate;
}
KOALA_INTEROP_DIRECT_1(Mp3Decoder_GetSampleRate, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getChannels()
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_GetChannels(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init) return 0;
    return (KInt)s->mp3.channels;
}
KOALA_INTEROP_DIRECT_1(Mp3Decoder_GetChannels, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: getDuration()
// ---------------------------------------------------------------------------
KDouble impl_Mp3Decoder_GetDuration(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init || s->mp3.sampleRate == 0) return 0.0;
    // Streaming: frame-counting walks (and consumes) the callback source, so
    // the duration is unknown until the whole stream has been decoded — the
    // caller should use the container's track duration instead.
    if (s->mode == Mp3DecoderState::Mode::Streaming) return 0.0;
    drmp3_uint64 pcmFrames = 0;
    drmp3_uint64 mp3Frames = 0;
    drmp3_get_mp3_and_pcm_frame_count(&s->mp3, &mp3Frames, &pcmFrames);
    if (pcmFrames == 0) return 0.0;
    return (KDouble)pcmFrames / (KDouble)s->mp3.sampleRate;
}
KOALA_INTEROP_DIRECT_1(Mp3Decoder_GetDuration, KDouble, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: seekTo(f64)
// ---------------------------------------------------------------------------
void impl_Mp3Decoder_SeekTo(KNativePointer self, KDouble seconds) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init || s->mp3.sampleRate == 0) return;
    if (s->mode == Mp3DecoderState::Mode::Streaming) return;

    if (seconds < 0.0) seconds = 0.0;
    drmp3_uint64 total = drmp3_get_pcm_frame_count(&s->mp3);
    if (total > 0) {
        KDouble dur = (KDouble)total / (KDouble)s->mp3.sampleRate;
        if (seconds > dur) seconds = dur;
    }

    drmp3_uint64 targetFrame = (drmp3_uint64)(seconds * (KDouble)s->mp3.sampleRate);
    drmp3_seek_to_pcm_frame(&s->mp3, targetFrame);
}
KOALA_INTEROP_DIRECT_V2(Mp3Decoder_SeekTo, KNativePointer, KDouble)

// ---------------------------------------------------------------------------
// Interop: seekBy(f64)
// ---------------------------------------------------------------------------
void impl_Mp3Decoder_SeekBy(KNativePointer self, KDouble seconds) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s || !s->mp3Init || s->mp3.sampleRate == 0) return;
    if (s->mode == Mp3DecoderState::Mode::Streaming) return;

    drmp3_uint64 currentPCMFrame = s->mp3.currentPCMFrame;
    KDouble curSec = (KDouble)currentPCMFrame / (KDouble)s->mp3.sampleRate;
    KDouble target = curSec + seconds;
    if (target < 0.0) target = 0.0;

    drmp3_uint64 total = drmp3_get_pcm_frame_count(&s->mp3);
    if (total > 0) {
        KDouble dur = (KDouble)total / (KDouble)s->mp3.sampleRate;
        if (target > dur) target = dur;
    }

    drmp3_uint64 targetFrame = (drmp3_uint64)(target * (KDouble)s->mp3.sampleRate);
    drmp3_seek_to_pcm_frame(&s->mp3, targetFrame);
}
KOALA_INTEROP_DIRECT_V2(Mp3Decoder_SeekBy, KNativePointer, KDouble)

// ---------------------------------------------------------------------------
// Interop: isFinished()
// ---------------------------------------------------------------------------
KInt impl_Mp3Decoder_IsFinished(KNativePointer self) {
    auto* s = reinterpret_cast<Mp3DecoderState*>(self);
    if (!s) return 1;
    if (!s->mp3Init) return 0;
    return 0;
}
KOALA_INTEROP_DIRECT_1(Mp3Decoder_IsFinished, KInt, KNativePointer)
