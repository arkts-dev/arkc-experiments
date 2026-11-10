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

#ifndef ARKTSX_VIDEO_IVF_DEMUXER_H
#define ARKTSX_VIDEO_IVF_DEMUXER_H

// IVF demuxer — the AV1 test-vector container (Video Stage 1, M1).
//
// IVF layout (all little-endian):
//   file header (>= 32 bytes):
//     [0..3]   'DKIF'          [4..5]  version (0)
//     [6..7]   header length   [8..11] codec fourcc ('AV01')
//     [12..13] width           [14..15] height
//     [16..19] rate (ticks/s)  [20..23] scale (ticks/frame)
//     [24..27] frame count     [28..31] unused
//   then per frame:
//     [0..3]  frame size       [4..11] timestamp (ticks)
//     payload
//
// Keyframe detection and sequence-header extraction peek into the AV1 OBU
// layer: OBU headers and frame-type bits live before any sequence-dependent
// parsing, so a header-level walk is enough and no decoder is involved.

#include "../demuxer.h"

namespace video {

class IvfDemuxer final : public Demuxer {
public:
    // Parses the file header. Returns nullptr and sets *err on bad input.
    static IvfDemuxer* create(const uint8_t* data, size_t length, DemuxError* err);

    const char* containerName() const override { return "ivf"; }
    size_t trackCount() const override { return 1; }
    const TrackInfo& track(size_t index) const override;

    SampleStatus readSample(size_t index, uint8_t* out, size_t capacity, size_t* size,
                            int64_t* ptsUs, int64_t* dtsUs, uint32_t* flags) override;

    int64_t seekTrack(size_t index, int64_t targetUs) override;
    DemuxError resetTrack(size_t index) override;

    const std::string& lastError() const override { return lastError_; }

private:
    IvfDemuxer() = default;

    void fail(DemuxError code, const std::string& context);

    // Byte offset of the next frame header to read.
    size_t frameOffset_{0};
    // Header-level metadata for the single video track.
    TrackInfo track_;
    std::string lastError_;

    const uint8_t* data_{nullptr};
    size_t length_{0};
    uint32_t rate_{0};   // ticks per second
    uint32_t scale_{0};  // ticks per frame
};

} // namespace video

#endif // ARKTSX_VIDEO_IVF_DEMUXER_H
