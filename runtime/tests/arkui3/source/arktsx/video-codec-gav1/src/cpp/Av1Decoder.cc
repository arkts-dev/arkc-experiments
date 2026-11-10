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

#include "gav1-interop.h"

#include <deque>
#include <memory>
#include <string>
#include <vector>

#include "gav1/decoder.h"
#include "yuv-to-rgba.h" // arktsx/video/src/cpp (header-only, no .so link)

// ---------------------------------------------------------------------------
// Av1Decoder interop — libgav1 backend (Video Stage 1).
//
// One instance wraps one libgav1::Decoder, held by unique_ptr so close()
// destroys it (and its frame-buffer pool + thread pool) deterministically
// instead of waiting for GC finalization. configure() is idempotent while
// the decoder lives and re-creates it after a close(); SignalEOS() resets
// the decoder for a new coded video sequence and is used both to drain at
// end of stream (flush()) and to drop state before a seek (flushToIdle()).
// AV1 repeats the sequence header OBU on every keyframe, so decoding
// resumes after either path.
//
// All YUV -> RGBA conversion happens here, reading gav1's planes in place.
// ---------------------------------------------------------------------------

// Mirror of VideoError in arktsx/video/lib/types.ets (subset used here).
constexpr int32_t VERR_OK = 0;
constexpr int32_t VERR_INVALID_ARGUMENT = 2;
constexpr int32_t VERR_DECODER_ERROR = 8;

// Mirror of DecodeStatus in arktsx/video/lib/types.ets.
constexpr int32_t DSTAT_FRAME_READY = 0;
constexpr int32_t DSTAT_NEED_MORE_INPUT = 1;
constexpr int32_t DSTAT_EOS = 2;
constexpr int32_t DSTAT_ERROR = 3;

namespace {

// Stage 1 decodes strictly single-threaded: in non-frame-parallel mode
// libgav1's temporal-unit queue holds one TU, which is exactly what this
// wrapper's enqueue-one → drain-to-frame discipline (and its config priming)
// is correct for. threads > 1 selects frame-parallel mode, which the
// discipline does not handle and yields garbage frames on multi-core
// machines — so any requested value is clamped to 1 here rather than trusted.
constexpr int32_t kStageOneThreadCount = 1;

// Stage-1 converter carries 601/709 coefficients only. Unspecified (the
// ffmpeg/libaom default) is interpreted as BT.601, the conventional SD choice;
// BT.2020/ICtCp are approximated with the closer of the two.
video::YuvMatrix matrixFor(const libgav1::DecoderBuffer& buffer) {
    switch (buffer.matrix_coefficients) {
        case libgav1::kMatrixCoefficientsBt709:
        case libgav1::kMatrixCoefficientsBt2020Ncl:
        case libgav1::kMatrixCoefficientsBt2020Cl:
        case libgav1::kMatrixCoefficientsIctcp:
            return video::YuvMatrix::BT_709;
        default:
            return video::YuvMatrix::BT_601;
    }
}

// Copy one decoded frame into rgbaOut (R,G,B,A memory order, matching
// kRGBA_8888_SkColorType in VideoTexture).
bool convertBuffer(const libgav1::DecoderBuffer& buffer, uint8_t* rgba, int32_t capacity, std::string* err) {
    video::YuvFrameView view;
    switch (buffer.image_format) {
        case libgav1::kImageFormatYuv420:
            view.layout = video::YuvLayout::YUV_420;
            break;
        case libgav1::kImageFormatYuv422:
            view.layout = video::YuvLayout::YUV_422;
            break;
        case libgav1::kImageFormatYuv444:
            view.layout = video::YuvLayout::YUV_444;
            break;
        case libgav1::kImageFormatMonochrome400:
            view.layout = video::YuvLayout::MONO_400;
            break;
        default:
            *err = "DECODER_ERROR: unsupported image format " + std::to_string(static_cast<int>(buffer.image_format));
            return false;
    }
    view.width = buffer.displayed_width[0];
    view.height = buffer.displayed_height[0];
    view.bitdepth = buffer.bitdepth;
    view.matrix = matrixFor(buffer);
    view.fullRange = buffer.color_range == libgav1::kColorRangeFull;
    const int planes = buffer.NumPlanes();
    for (int i = 0; i < planes; i++) {
        view.plane[i] = buffer.plane[i];
        view.stride[i] = buffer.stride[i];
    }
    return video::yuvToRgba(view, rgba, static_cast<size_t>(capacity), err);
}

} // namespace

struct Av1DecoderState {
    // Owned pointer: close() resets it so the frame-buffer pool and the
    // thread pool are released at close() time, not at GC finalization.
    std::unique_ptr<libgav1::Decoder> decoder;
    bool initialized{false};
    bool eosSignaled{false};
    int32_t width{0};
    int32_t height{0};
    std::string lastError;

    // Samples accepted from the caller but not yet fed to libgav1.
    // Depth stays at 0 in the steady state (enqueue immediately followed by
    // a drain): a sample is stashed only when the one-TU queue is occupied
    // by a leftover, and it is fed on the next pump. Depth is bounded by
    // decoder delay, not by stream length.
    std::deque<std::vector<uint8_t>> pending;

    // libgav1's TemporalUnit stores the caller's pointer WITHOUT copying:
    // the enqueued sample's storage must outlive the TU. It lives here from
    // enqueue until a dequeue confirms the queue ran dry (a FRAME_READY can
    // leave the TU queued with buffered output frames still referencing it).
    std::vector<uint8_t> inFlight;

    void fail(const std::string& context) { lastError = context; }

    // Dequeue until a displayable frame comes out or the queue runs dry.
    // Each DequeueFrame call consumes exactly one temporal unit, which may
    // hold no displayable frame at all (the configure() sequence header, or
    // a reference-only / shown-later frame), so a single call per decode()
    // would let the queue drift one TU ahead of the caller.
    // eosMode is set while draining (flush): an empty queue means the stream
    // is over rather than "keep feeding".
    int32_t dequeue(uint8_t* rgba, int32_t capacity, bool eosMode) {
        while (true) {
            const libgav1::DecoderBuffer* buffer = nullptr;
            const libgav1::StatusCode st = decoder->DequeueFrame(&buffer);
            if (st == libgav1::kStatusOk) {
                if (buffer == nullptr) continue; // this TU displays nothing
                width = buffer->displayed_width[0];
                height = buffer->displayed_height[0];
                std::string err;
                if (!convertBuffer(*buffer, rgba, capacity, &err)) {
                    fail(err);
                    return DSTAT_ERROR;
                }
                return DSTAT_FRAME_READY;
            }
            if (st == libgav1::kStatusNothingToDequeue || st == libgav1::kStatusTryAgain) {
                return eosMode ? DSTAT_EOS : DSTAT_NEED_MORE_INPUT;
            }
            fail(std::string("libgav1 dequeue: ") + libgav1::GetErrorString(st));
            return DSTAT_ERROR;
        }
    }

    // Feed stashed samples into the decoder until one produces a
    // displayable frame, an error surfaces, or all are consumed with no
    // output. This is the self-healing path for libgav1's one-TU queue:
    // EnqueueFrame returns kStatusTryAgain (sample NOT consumed) whenever a
    // TU is still queued — reachable after an abandoned flush(), a config
    // blob that carried more than one TU, or frame reordering. Reporting
    // that as NEED_MORE_INPUT would make the caller advance the demuxer and
    // silently decode nothing from then on. Instead: drain the leftover,
    // then retry the same sample; a sample that arrives while the queue is
    // occupied is stashed and fed in order, so neither samples nor frames
    // are ever dropped.
    int32_t pumpPending(uint8_t* rgba, int32_t capacity) {
        while (!pending.empty()) {
            std::vector<uint8_t>& front = pending.front();
            const libgav1::StatusCode st =
                decoder->EnqueueFrame(front.data(), front.size(), 0, nullptr);
            if (st == libgav1::kStatusOk) {
                // The TU holds front's buffer: move the storage into
                // inFlight so it survives until the TU is consumed.
                inFlight = std::move(front);
                pending.pop_front();
                const int32_t status = dequeue(rgba, capacity, /*eosMode=*/false);
                if (status != DSTAT_NEED_MORE_INPUT) return status;
                inFlight = std::vector<uint8_t>(); // queue dry — TU gone
                continue; // sample consumed, no frame yet — feed the next
            }
            if (st == libgav1::kStatusTryAgain) {
                const int32_t status = dequeue(rgba, capacity, /*eosMode=*/false);
                if (status != DSTAT_NEED_MORE_INPUT) return status;
                continue; // queue drained — retry the same sample
            }
            fail(std::string("libgav1 enqueue: ") + libgav1::GetErrorString(st));
            return DSTAT_ERROR;
        }
        return DSTAT_NEED_MORE_INPUT;
    }
};

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deleteDecoder(Av1DecoderState* s) { delete s; }
KNativePointer impl_Av1Decoder_GetFinalizer() {
    return fnPtr<Av1DecoderState>(&deleteDecoder);
}
KOALA_INTEROP_DIRECT_0(Av1Decoder_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_Av1Decoder_Create() {
    return reinterpret_cast<KNativePointer>(new Av1DecoderState());
}
KOALA_INTEROP_DIRECT_0(Av1Decoder_Create, KNativePointer)

// configure(pointer config, i32 length, i32 threadCount) -> VideoError
KInt impl_Av1Decoder_Configure(KNativePointer self, KNativePointer config, KInt length, KInt threadCount) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    s->lastError.clear();
    if (config == nullptr || length <= 0) {
        s->fail("INVALID_ARGUMENT: configure: empty config (a sequence header is required)");
        return VERR_INVALID_ARGUMENT;
    }
    if (s->initialized) {
        // Settings cannot change within one decoder lifetime; a second
        // configure() with a valid config is a no-op. The engine close()s
        // and create()s a session when the source really changes.
        return VERR_OK;
    }
    s->decoder = std::make_unique<libgav1::Decoder>();
    libgav1::DecoderSettings settings{};
    settings.threads = kStageOneThreadCount;
    (void)threadCount; // see kStageOneThreadCount: clamped, not honored
    const libgav1::StatusCode st = s->decoder->Init(&settings);
    if (st != libgav1::kStatusOk) {
        s->decoder.reset();
        s->fail(std::string("libgav1 init: ") + libgav1::GetErrorString(st));
        return VERR_DECODER_ERROR;
    }
    s->initialized = true;
    // Prime the sequence header so streams whose samples never repeat it
    // (MP4 av1C) decode; IVF keyframes re-send it, which the spec allows.
    // It produces no displayable frame, so the first decode() still reports
    // the first picture. Every TU the config produces is consumed right
    // here: in non-frame-parallel mode the internal queue holds exactly ONE
    // temporal unit, so leaving anything queued would make every later
    // EnqueueFrame return kStatusTryAgain (a config blob may carry more
    // than one TU — drain until the queue runs dry, not just once).
    const libgav1::StatusCode est = s->decoder->EnqueueFrame(
        reinterpret_cast<const uint8_t*>(config), static_cast<size_t>(length), 0, nullptr);
    if (est == libgav1::kStatusOk) {
        while (true) {
            const libgav1::DecoderBuffer* unused = nullptr;
            const libgav1::StatusCode dst = s->decoder->DequeueFrame(&unused);
            if (dst == libgav1::kStatusOk) continue; // TU consumed (never displays)
            if (dst != libgav1::kStatusNothingToDequeue && dst != libgav1::kStatusTryAgain) {
                // Not fatal: the config is advisory when samples carry their own
                // sequence headers; a genuinely broken stream fails at decode().
                s->lastError = std::string("libgav1 config: ") + libgav1::GetErrorString(dst);
            }
            break;
        }
    } else if (est != libgav1::kStatusTryAgain) {
        s->lastError = std::string("libgav1 config: ") + libgav1::GetErrorString(est);
    }
    return VERR_OK;
}

// decode(pointer obuData, i32 length, pointer rgbaOut, i32 capacityBytes) -> DecodeStatus
KInt impl_Av1Decoder_Decode(KNativePointer self, KNativePointer obuData, KInt length,
                            KNativePointer rgbaOut, KInt capacityBytes) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    s->lastError.clear();
    if (obuData == nullptr || rgbaOut == nullptr || length <= 0 || capacityBytes <= 0) {
        s->fail("INVALID_ARGUMENT: decode: bad buffers");
        return DSTAT_ERROR;
    }
    if (!s->initialized) {
        s->fail("DECODER_ERROR: decode: not configured (call configure() first)");
        return DSTAT_ERROR;
    }
    s->eosSignaled = false; // new input ends any prior drain
    s->pending.emplace_back(reinterpret_cast<const uint8_t*>(obuData),
                            reinterpret_cast<const uint8_t*>(obuData) + length);
    return s->pumpPending(reinterpret_cast<uint8_t*>(rgbaOut), capacityBytes);
}

// flush(pointer rgbaOut, i32 capacityBytes) -> DecodeStatus
KInt impl_Av1Decoder_Flush(KNativePointer self, KNativePointer rgbaOut, KInt capacityBytes) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    s->lastError.clear();
    if (rgbaOut == nullptr || capacityBytes <= 0) {
        s->fail("INVALID_ARGUMENT: flush: bad buffers");
        return DSTAT_ERROR;
    }
    if (!s->initialized) {
        s->fail("DECODER_ERROR: flush: not configured (call configure() first)");
        return DSTAT_ERROR;
    }
    // Samples accepted but not yet consumed must be decoded before the
    // end-of-stream drain, or their frames would be lost.
    const int32_t pumped = s->pumpPending(reinterpret_cast<uint8_t*>(rgbaOut), capacityBytes);
    if (pumped != DSTAT_NEED_MORE_INPUT) return pumped;
    if (!s->eosSignaled) {
        const libgav1::StatusCode st = s->decoder->SignalEOS();
        if (st != libgav1::kStatusOk) {
            s->fail(std::string("libgav1 SignalEOS: ") + libgav1::GetErrorString(st));
            return DSTAT_ERROR;
        }
        s->eosSignaled = true;
    }
    const int32_t status = s->dequeue(reinterpret_cast<uint8_t*>(rgbaOut), capacityBytes, /*eosMode=*/true);
    if (status == DSTAT_EOS) s->inFlight = std::vector<uint8_t>(); // queue drained
    return status;
}

// flushToIdle()
void impl_Av1Decoder_FlushToIdle(KNativePointer self) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    if (s->initialized) {
        // Drops held frames and resets decoder state for a new sequence.
        // Stashed samples are dropped too: a seek invalidates them.
        (void)s->decoder->SignalEOS();
    }
    s->pending.clear();
    s->inFlight = std::vector<uint8_t>();
    s->eosSignaled = false;
    s->lastError.clear();
}
KOALA_INTEROP_DIRECT_V1(Av1Decoder_FlushToIdle, KNativePointer)

// getWidth() -> i32
KInt impl_Av1Decoder_GetWidth(KNativePointer self) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    return s->width;
}
KOALA_INTEROP_DIRECT_1(Av1Decoder_GetWidth, KInt, KNativePointer)

// getHeight() -> i32
KInt impl_Av1Decoder_GetHeight(KNativePointer self) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    return s->height;
}
KOALA_INTEROP_DIRECT_1(Av1Decoder_GetHeight, KInt, KNativePointer)

// getLastErrorText() -> String
KStringPtr impl_Av1Decoder_GetLastErrorText(KNativePointer self) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    return stringToKStringPtr(s->lastError);
}

// close()
void impl_Av1Decoder_Close(KNativePointer self) {
    auto* s = reinterpret_cast<Av1DecoderState*>(self);
    // Destroying the decoder releases the frame-buffer pool and the thread
    // pool now, not at GC finalization — close-then-reopen must not hold
    // two full pools on a memory-constrained device.
    s->decoder.reset();
    s->initialized = false;
    s->eosSignaled = false;
    s->width = 0;
    s->height = 0;
    s->lastError.clear();
    s->pending.clear();
    s->inFlight = std::vector<uint8_t>();
}
KOALA_INTEROP_DIRECT_V1(Av1Decoder_Close, KNativePointer)

KOALA_INTEROP_DIRECT_4(Av1Decoder_Configure, KInt, KNativePointer, KNativePointer, KInt, KInt)
KOALA_INTEROP_DIRECT_5(Av1Decoder_Decode, KInt, KNativePointer, KNativePointer, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_3(Av1Decoder_Flush, KInt, KNativePointer, KNativePointer, KInt)
KOALA_INTEROP_1(Av1Decoder_GetLastErrorText, KStringPtr, KNativePointer)
