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

#ifndef ARKTSX_VIDEO_MP4_DEMUXER_H
#define ARKTSX_VIDEO_MP4_DEMUXER_H

// MP4/ISOBMFF demuxer — hand-written box walker (Video Stage 1, M3).
//
// Parses the classic non-fragmented layout:
//   ftyp? moov{ mvhd?, trak+ } mdat
//   trak: tkhd, mdia{ mdhd, hdlr, minf{ stbl{ stsd, stts, ctts?, stsc, stsz,
//                                              stco|co64, stss? } } }
// Sample bytes are addressed by absolute file offsets from the chunk tables —
// mdat is never scanned or copied. Fragmented MP4 (moof/styp) and encrypted
// sample entries (sinf/encv/enca) fail with named errors, never a silent
// misparse.
//
// Codec surface (stage 1): 'av01' (VIDEO/AV1, av1C → track config), 'mp4a'
// (AUDIO, esds OTI → MP3/AAC named), 'ipcm' (AUDIO, pcmC → PCM_S16LE for
// little-endian 16-bit), 'fpcm' and anything else → codec UNSUPPORTED with the
// track still demuxable (the sample tables are codec-agnostic). The av1C
// configOBUs are exposed as the track config so the decoder backend can prime
// streams whose samples never repeat the sequence header in band.

#include "../demuxer.h"

#include <vector>

namespace video {

class Mp4Demuxer final : public Demuxer {
public:
    // Parses moov and precomputes the per-track sample tables. Returns
    // nullptr and sets *err (with context via a follow-up message) on bad input.
    static Mp4Demuxer* create(const uint8_t* data, size_t length, DemuxError* err, std::string* context);

    const char* containerName() const override { return "mp4"; }
    size_t trackCount() const override { return tracks_.size(); }
    const TrackInfo& track(size_t index) const override { return tracks_[index].info; }

    SampleStatus readSample(size_t index, uint8_t* out, size_t capacity, size_t* size,
                            int64_t* ptsUs, int64_t* dtsUs, uint32_t* flags) override;

    int64_t seekTrack(size_t index, int64_t targetUs) override;
    DemuxError resetTrack(size_t index) override;

    const std::string& lastError() const override { return lastError_; }

private:
    struct TrackState {
        TrackInfo info;
        std::vector<uint32_t> sizes;     // bytes per sample
        std::vector<uint64_t> offsets;   // absolute file offset per sample
        std::vector<int64_t> dtsTicks;   // decode timestamps in media timescale
        std::vector<int64_t> ctsTicks;   // composition offsets; empty when no ctts box
        std::vector<uint32_t> syncSamples; // 0-based ascending; empty+!allSync → only sample 0
        bool allSync{false};             // audio without stss: every sample is a sync point
        size_t cursor{0};
    };

    Mp4Demuxer() = default;

    void fail(DemuxError code, const std::string& context);

    static int64_t ptsTicksAt(const TrackState& t, size_t sample) {
        return saturatingAdd(t.dtsTicks[sample],
                             sample < t.ctsTicks.size() ? t.ctsTicks[sample] : 0);
    }
    static int64_t ticksToUs(int64_t ticks, int64_t timescale) {
        if (timescale <= 0) return ticks;
        // ticks * 1000000 overflows for large tick counts (saturated dts
        // accumulations included); saturate at the int64 extremes.
        if (ticks > INT64_MAX / 1000000) return INT64_MAX;
        if (ticks < INT64_MIN / 1000000) return INT64_MIN;
        return ticks * 1000000 / timescale;
    }
    static bool isSync(const TrackState& t, size_t sample);

    const uint8_t* data_{nullptr};
    size_t length_{0};
    std::vector<TrackState> tracks_;
    std::string lastError_;
};

} // namespace video

#endif // ARKTSX_VIDEO_MP4_DEMUXER_H
