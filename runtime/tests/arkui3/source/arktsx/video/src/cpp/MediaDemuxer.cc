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

#include "video-interop.h"
#include "demuxer.h"
#include "demux/ivf-demuxer.h"
#include "demux/mp4-demuxer.h"

#include <new> // std::bad_alloc crosses no other interop boundary uncaught

// ---------------------------------------------------------------------------
// MediaDemuxer interop — in-memory container demuxer (Video Stage 1).
//
// open() sniffs the container (DKIF -> IVF, 'ftyp'/'moov'/'mdat' ->
// MP4/ISOBMFF) and instantiates the matching hand-written demuxer over the
// caller's buffer (non-owning view; the buffer must outlive the demuxer).
// IVF landed in M1, the MP4 box walker in M3.
// ---------------------------------------------------------------------------

using video::DemuxError;
using video::Demuxer;
using video::IvfDemuxer;
using video::Mp4Demuxer;
using video::MediaCodec;
using video::SampleStatus;
using video::TrackInfo;
using video::TrackKind;

struct MediaDemuxerState {
    const uint8_t* data{nullptr};
    size_t length{0};
    bool opened{false};
    std::string container;
    std::string lastError;
    Demuxer* demuxer{nullptr}; // owned; null until a container parser exists

    ~MediaDemuxerState() { delete demuxer; }

    void fail(DemuxError code, const std::string& context) {
        lastError = std::string(video::demuxErrorName(code)) + ": " + context;
    }

    void clearError() { lastError.clear(); }
};

// Container sniffing — shared with the demuxer implementations.
namespace video {

const char* sniffContainer(const uint8_t* data, size_t length) {
    if (data == nullptr || length < 12) return nullptr;
    if (memcmp(data, "DKIF", 4) == 0) return "ivf";
    if (memcmp(data + 4, "ftyp", 4) == 0) return "mp4";
    // ftyp-less files: any of the standard first boxes at box-type position.
    if (memcmp(data + 4, "moov", 4) == 0 || memcmp(data + 4, "mdat", 4) == 0 ||
        memcmp(data + 4, "free", 4) == 0 || memcmp(data + 4, "skip", 4) == 0 ||
        memcmp(data + 4, "wide", 4) == 0) {
        return "mp4";
    }
    return nullptr;
}

} // namespace video

// ---------------------------------------------------------------------------
// Interop: finalizer
// ---------------------------------------------------------------------------
static void deleteDemuxer(MediaDemuxerState* s) { delete s; }
KNativePointer impl_MediaDemuxer_GetFinalizer() {
    return fnPtr<MediaDemuxerState>(&deleteDemuxer);
}
KOALA_INTEROP_DIRECT_0(MediaDemuxer_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// Interop: create()
// ---------------------------------------------------------------------------
KNativePointer impl_MediaDemuxer_Create() {
    return reinterpret_cast<KNativePointer>(new MediaDemuxerState());
}
KOALA_INTEROP_DIRECT_0(MediaDemuxer_Create, KNativePointer)

// open(pointer data, i64 length) -> VideoError
KInt impl_MediaDemuxer_Open(KNativePointer self, KNativePointer data, KLong length) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    s->clearError();

    const uint8_t* bytes = reinterpret_cast<const uint8_t*>(data);
    if (bytes == nullptr || length < 0) {
        s->fail(DemuxError::INVALID_ARGUMENT, "open: null data or negative length");
        return static_cast<KInt>(DemuxError::INVALID_ARGUMENT);
    }

    delete s->demuxer;
    s->demuxer = nullptr;
    s->data = nullptr;
    s->length = 0;
    s->opened = false;
    s->container.clear();

    const char* name = video::sniffContainer(bytes, static_cast<size_t>(length));
    if (name == nullptr) {
        s->fail(DemuxError::UNSUPPORTED_CONTAINER, "open: no known container signature");
        return static_cast<KInt>(DemuxError::UNSUPPORTED_CONTAINER);
    }
    s->container = name;

    if (s->container == "ivf") {
        DemuxError err = DemuxError::OK;
        try {
            s->demuxer = IvfDemuxer::create(bytes, static_cast<size_t>(length), &err);
        } catch (const std::bad_alloc&) {
            s->fail(DemuxError::INTERNAL, "open: out of memory parsing IVF tables");
            return static_cast<KInt>(DemuxError::INTERNAL);
        }
        if (s->demuxer == nullptr) {
            s->fail(err, "open: bad IVF file");
            return static_cast<KInt>(err);
        }
    } else if (s->container == "mp4") {
        DemuxError err = DemuxError::OK;
        std::string context;
        try {
            s->demuxer = Mp4Demuxer::create(bytes, static_cast<size_t>(length), &err, &context);
        } catch (const std::bad_alloc&) {
            s->fail(DemuxError::INTERNAL, "open: out of memory expanding MP4 tables");
            return static_cast<KInt>(DemuxError::INTERNAL);
        }
        if (s->demuxer == nullptr) {
            s->fail(err, "open: bad MP4 file: " + context);
            return static_cast<KInt>(err);
        }
    }

    s->data = bytes;
    s->length = static_cast<size_t>(length);
    s->opened = true;
    return static_cast<KInt>(DemuxError::OK);
}

// getContainerName() -> String
KStringPtr impl_MediaDemuxer_GetContainerName(KNativePointer self) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    return stringToKStringPtr(s->container);
}

// getTrackCount() -> i32
KInt impl_MediaDemuxer_GetTrackCount(KNativePointer self) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!s->opened || s->demuxer == nullptr) return 0;
    return static_cast<KInt>(s->demuxer->trackCount());
}

// --- Track metadata accessors ---

static bool trackIndexValid(MediaDemuxerState* s, KInt track) {
    return s->opened && s->demuxer != nullptr && track >= 0 &&
           track < static_cast<KInt>(s->demuxer->trackCount());
}

KInt impl_MediaDemuxer_GetTrackKind(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return -1;
    return static_cast<KInt>(s->demuxer->track(static_cast<size_t>(track)).kind);
}

KInt impl_MediaDemuxer_GetTrackCodec(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return -1;
    return static_cast<KInt>(s->demuxer->track(static_cast<size_t>(track)).codec);
}

KInt impl_MediaDemuxer_GetTrackWidth(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return 0;
    return s->demuxer->track(static_cast<size_t>(track)).width;
}

KInt impl_MediaDemuxer_GetTrackHeight(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return 0;
    return s->demuxer->track(static_cast<size_t>(track)).height;
}

KInt impl_MediaDemuxer_GetTrackSampleRate(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return 0;
    return s->demuxer->track(static_cast<size_t>(track)).sampleRate;
}

KInt impl_MediaDemuxer_GetTrackChannels(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return 0;
    return s->demuxer->track(static_cast<size_t>(track)).channels;
}

KLong impl_MediaDemuxer_GetTrackTimescale(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return -1;
    return s->demuxer->track(static_cast<size_t>(track)).timescale;
}

KLong impl_MediaDemuxer_GetTrackDurationUs(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    if (!trackIndexValid(s, track)) return -1;
    return s->demuxer->track(static_cast<size_t>(track)).durationUs;
}

// getTrackConfig(track, configOut, capacityBytes) -> bytes copied or -VideoError
KInt impl_MediaDemuxer_GetTrackConfig(KNativePointer self, KInt track, KNativePointer configOut, KInt capacityBytes) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    s->clearError();
    if (!trackIndexValid(s, track)) {
        s->fail(DemuxError::OUT_OF_RANGE, "getTrackConfig: bad track index");
        return -static_cast<KInt>(DemuxError::OUT_OF_RANGE);
    }
    if (configOut == nullptr || capacityBytes < 0) {
        s->fail(DemuxError::INVALID_ARGUMENT, "getTrackConfig: bad output buffer");
        return -static_cast<KInt>(DemuxError::INVALID_ARGUMENT);
    }
    const std::vector<uint8_t>& cfg = s->demuxer->track(static_cast<size_t>(track)).config;
    if (cfg.size() > static_cast<size_t>(capacityBytes)) {
        s->fail(DemuxError::BUFFER_TOO_SMALL, "getTrackConfig: config is " + std::to_string(cfg.size()) +
                                                  " bytes, capacity " + std::to_string(capacityBytes));
        return -static_cast<KInt>(DemuxError::BUFFER_TOO_SMALL);
    }
    if (!cfg.empty()) {
        memcpy(reinterpret_cast<uint8_t*>(configOut), cfg.data(), cfg.size());
    }
    return static_cast<KInt>(cfg.size());
}

// readSample(track, sampleOut, capacityBytes, infoOut) -> SampleStatus
KInt impl_MediaDemuxer_ReadSample(KNativePointer self, KInt track, KNativePointer sampleOut,
                                  KInt capacityBytes, KNativePointer infoOut) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    s->clearError();
    if (!trackIndexValid(s, track)) {
        s->fail(DemuxError::OUT_OF_RANGE, "readSample: bad track index");
        return static_cast<KInt>(SampleStatus::ERROR);
    }
    if (sampleOut == nullptr || infoOut == nullptr || capacityBytes < 0) {
        s->fail(DemuxError::INVALID_ARGUMENT, "readSample: bad buffers");
        return static_cast<KInt>(SampleStatus::ERROR);
    }

    // Zero the info array first so ERROR paths still leave it deterministic.
    int32_t* info = reinterpret_cast<int32_t*>(infoOut);
    for (int i = 0; i < 8; i++) info[i] = 0;

    size_t size = 0;
    int64_t ptsUs = 0;
    int64_t dtsUs = 0;
    uint32_t flags = 0;
    SampleStatus status = s->demuxer->readSample(static_cast<size_t>(track),
                                                 reinterpret_cast<uint8_t*>(sampleOut),
                                                 static_cast<size_t>(capacityBytes), &size,
                                                 &ptsUs, &dtsUs, &flags);
    if (status == SampleStatus::ERROR) {
        s->lastError = s->demuxer->lastError();
        return static_cast<KInt>(status);
    }
    // Layout (see MediaDemuxer.idl):
    //   [0] sizeBytes  [1..2] ptsUs  [3..4] dtsUs  [5] flags  [6..7] reserved
    info[0] = static_cast<int32_t>(size);
    info[1] = static_cast<int32_t>(static_cast<uint64_t>(ptsUs) & 0xFFFFFFFF);
    info[2] = static_cast<int32_t>(static_cast<uint64_t>(ptsUs) >> 32);
    info[3] = static_cast<int32_t>(static_cast<uint64_t>(dtsUs) & 0xFFFFFFFF);
    info[4] = static_cast<int32_t>(static_cast<uint64_t>(dtsUs) >> 32);
    info[5] = static_cast<int32_t>(flags);
    return static_cast<KInt>(status);
}

// seekTrack(track, targetUs) -> landed ptsUs or -VideoError
KLong impl_MediaDemuxer_SeekTrack(KNativePointer self, KInt track, KLong targetUs) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    s->clearError();
    if (!trackIndexValid(s, track)) {
        s->fail(DemuxError::OUT_OF_RANGE, "seekTrack: bad track index");
        return -static_cast<KLong>(DemuxError::OUT_OF_RANGE);
    }
    int64_t result = s->demuxer->seekTrack(static_cast<size_t>(track), targetUs);
    if (result < 0) {
        s->lastError = s->demuxer->lastError();
    }
    return result;
}

// resetTrack(track) -> VideoError
KInt impl_MediaDemuxer_ResetTrack(KNativePointer self, KInt track) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    s->clearError();
    if (!trackIndexValid(s, track)) {
        s->fail(DemuxError::OUT_OF_RANGE, "resetTrack: bad track index");
        return static_cast<KInt>(DemuxError::OUT_OF_RANGE);
    }
    DemuxError err = s->demuxer->resetTrack(static_cast<size_t>(track));
    if (err != DemuxError::OK) {
        s->lastError = s->demuxer->lastError();
    }
    return static_cast<KInt>(err);
}

// getLastError() -> String
KStringPtr impl_MediaDemuxer_GetLastError(KNativePointer self) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    return stringToKStringPtr(s->lastError);
}

// close()
void impl_MediaDemuxer_Close(KNativePointer self) {
    auto* s = reinterpret_cast<MediaDemuxerState*>(self);
    delete s->demuxer;
    s->demuxer = nullptr;
    s->data = nullptr;
    s->length = 0;
    s->opened = false;
    s->container.clear();
    s->lastError.clear();
}
KOALA_INTEROP_DIRECT_V1(MediaDemuxer_Close, KNativePointer)

KOALA_INTEROP_DIRECT_3(MediaDemuxer_Open, KInt, KNativePointer, KNativePointer, KLong)
KOALA_INTEROP_1(MediaDemuxer_GetContainerName, KStringPtr, KNativePointer)
KOALA_INTEROP_DIRECT_1(MediaDemuxer_GetTrackCount, KInt, KNativePointer)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackKind, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackCodec, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackWidth, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackHeight, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackSampleRate, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackChannels, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackTimescale, KLong, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_GetTrackDurationUs, KLong, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_4(MediaDemuxer_GetTrackConfig, KInt, KNativePointer, KInt, KNativePointer, KInt)
KOALA_INTEROP_DIRECT_5(MediaDemuxer_ReadSample, KInt, KNativePointer, KInt, KNativePointer, KInt, KNativePointer)
KOALA_INTEROP_DIRECT_3(MediaDemuxer_SeekTrack, KLong, KNativePointer, KInt, KLong)
KOALA_INTEROP_DIRECT_2(MediaDemuxer_ResetTrack, KInt, KNativePointer, KInt)
KOALA_INTEROP_1(MediaDemuxer_GetLastError, KStringPtr, KNativePointer)
