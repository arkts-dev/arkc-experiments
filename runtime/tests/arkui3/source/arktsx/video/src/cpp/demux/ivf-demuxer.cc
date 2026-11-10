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

#include "ivf-demuxer.h"

#include <algorithm>
#include <cstring>

namespace video {

// ---------------------------------------------------------------------------
// OBU peeking
// ---------------------------------------------------------------------------
namespace obu {

size_t readLeb128(const uint8_t* p, const uint8_t* end, uint64_t* value) {
    uint64_t result = 0;
    size_t consumed = 0;
    while (p + consumed < end && consumed < 8) {
        uint8_t b = p[consumed];
        result |= static_cast<uint64_t>(b & 0x7F) << (consumed * 7);
        consumed++;
        if ((b & 0x80) == 0) {
            *value = result;
            return consumed;
        }
    }
    return 0; // malformed or truncated leb128
}

bool payloadIsKeyframe(const uint8_t* payload, size_t size) {
    const uint8_t* p = payload;
    const uint8_t* end = payload + size;
    while (p < end) {
        uint8_t header = *p++;
        uint32_t type = (header >> 3) & 0xF;
        bool hasExtension = ((header >> 2) & 1) != 0;
        bool hasSize = ((header >> 1) & 1) != 0;
        if ((header & 0x80) != 0) return false; // forbidden bit set

        if (hasExtension) {
            if (p >= end) return false;
            p += 1; // extension header byte
        }

        size_t bodySize = 0;
        if (hasSize) {
            uint64_t obuSize = 0;
            size_t leb = readLeb128(p, end, &obuSize);
            if (leb == 0) return false;
            p += leb;
            bodySize = static_cast<size_t>(obuSize);
        } else {
            bodySize = static_cast<size_t>(end - p); // trailing OBU spans the rest
        }
        if (p + bodySize > end) return false; // truncated OBU

        if (type == kObuFrameHeader || type == kObuFrame) {
            if (bodySize < 1) return false;
            uint8_t fh = *p;
            // uncompressed_header: show_existing_frame f(1), frame_type f(2).
            if ((fh & 0x80) != 0) return false; // show_existing_frame
            uint32_t frameType = (fh >> 5) & 0x3;
            return frameType == 0; // KEY_FRAME
        }
        if (type == kObuTileGroup) return false; // no frame header in this payload
        p += bodySize;
    }
    return false;
}

bool extractSequenceHeader(const uint8_t* payload, size_t size, std::vector<uint8_t>* out) {
    const uint8_t* p = payload;
    const uint8_t* end = payload + size;
    while (p < end) {
        const uint8_t* obuStart = p;
        uint8_t header = *p++;
        uint32_t type = (header >> 3) & 0xF;
        bool hasExtension = ((header >> 2) & 1) != 0;
        bool hasSize = ((header >> 1) & 1) != 0;
        if ((header & 0x80) != 0) return false;

        if (hasExtension) {
            if (p >= end) return false;
            p += 1;
        }

        size_t bodySize = 0;
        if (hasSize) {
            uint64_t obuSize = 0;
            size_t leb = readLeb128(p, end, &obuSize);
            if (leb == 0) return false;
            p += leb;
            bodySize = static_cast<size_t>(obuSize);
        } else {
            bodySize = static_cast<size_t>(end - p);
        }
        if (p + bodySize > end) return false;

        if (type == kObuSequenceHeader) {
            out->assign(obuStart, p + bodySize);
            return true;
        }
        p += bodySize;
    }
    return false;
}

} // namespace obu

// ---------------------------------------------------------------------------
// IvfDemuxer
// ---------------------------------------------------------------------------
IvfDemuxer* IvfDemuxer::create(const uint8_t* data, size_t length, DemuxError* err) {
    *err = DemuxError::OK;
    if (data == nullptr || length < 32) {
        *err = DemuxError::TRUNCATED;
        return nullptr;
    }
    if (memcmp(data, "DKIF", 4) != 0) {
        *err = DemuxError::UNSUPPORTED_CONTAINER;
        return nullptr;
    }
    uint16_t headerLength = rd16(data + 6);
    if (headerLength < 32 || headerLength > length) {
        *err = DemuxError::TRUNCATED;
        return nullptr;
    }

    auto* d = new IvfDemuxer();
    d->data_ = data;
    d->length_ = length;
    d->frameOffset_ = headerLength;
    d->rate_ = rd32(data + 16);
    d->scale_ = rd32(data + 20);
    uint32_t frameCount = rd32(data + 24);
    uint32_t fourccValue = rd32(data + 8);

    d->track_.kind = TrackKind::VIDEO;
    d->track_.codec = fourccValue == fourcc("AV01") ? MediaCodec::AV1 : MediaCodec::UNSUPPORTED;
    d->track_.width = rd16(data + 12);
    d->track_.height = rd16(data + 14);
    d->track_.timescale = d->rate_ != 0 ? static_cast<int64_t>(d->rate_) : 0;
    if (frameCount != 0 && d->rate_ != 0 && d->scale_ != 0) {
        // Multiply before dividing (dividing first truncates: 1e6/12 = 83333
        // and 24 * 83333 != 2s), with the u64 product guarded against the
        // ticks * 1e6 int64 overflow large u32 fields could cause.
        const uint64_t ticks = static_cast<uint64_t>(frameCount) * static_cast<uint64_t>(d->scale_);
        if (ticks > static_cast<uint64_t>(INT64_MAX / 1000000)) {
            d->track_.durationUs = INT64_MAX;
        } else {
            d->track_.durationUs =
                static_cast<int64_t>(ticks * 1000000ull / static_cast<uint64_t>(d->rate_));
        }
    }
    // Microseconds per timestamp tick (rate = ticks per second).
    // pts conversion is done per sample as ts * 1000000 / rate_ (int64 math).

    // Peek the first frame for a sequence-header OBU (IVF convention: encoders
    // emit it as — or inside — the first frame; gav1 also accepts it inline, so
    // its absence is not an error).
    size_t off = headerLength;
    if (off + 12 <= length) {
        uint32_t firstSize = rd32(data + off);
        if (firstSize > 0 && off + 12 + firstSize <= length) {
            obu::extractSequenceHeader(data + off + 12, firstSize, &d->track_.config);
        }
    }
    return d;
}

const TrackInfo& IvfDemuxer::track(size_t index) const {
    // trackCount() == 1; callers bounds-check before calling.
    (void)index;
    return track_;
}

void IvfDemuxer::fail(DemuxError code, const std::string& context) {
    lastError_ = std::string(demuxErrorName(code)) + ": " + context;
}

SampleStatus IvfDemuxer::readSample(size_t index, uint8_t* out, size_t capacity, size_t* size,
                                     int64_t* ptsUs, int64_t* dtsUs, uint32_t* flags) {
    (void)index;
    lastError_.clear();
    *size = 0;
    *ptsUs = 0;
    *dtsUs = 0;
    *flags = 0;

    if (frameOffset_ >= length_) return SampleStatus::EOS;
    size_t off = frameOffset_;
    if (off + 12 > length_) {
        fail(DemuxError::TRUNCATED, "readSample: frame header truncated at offset " + std::to_string(off));
        return SampleStatus::ERROR;
    }
    uint32_t frameSize = rd32(data_ + off);
    uint64_t ts = rd64(data_ + off + 4);
    if (off + 12 + frameSize > length_) {
        fail(DemuxError::TRUNCATED, "readSample: frame payload truncated (need " +
                                        std::to_string(frameSize) + " bytes)");
        return SampleStatus::ERROR;
    }
    if (frameSize > capacity) {
        fail(DemuxError::BUFFER_TOO_SMALL, "readSample: frame is " + std::to_string(frameSize) +
                                               " bytes, capacity " + std::to_string(capacity));
        return SampleStatus::BUFFER_TOO_SMALL;
    }
    const uint8_t* payload = data_ + off + 12;
    memcpy(out, payload, frameSize);
    *size = frameSize;
    *ptsUs = rate_ != 0 ? static_cast<int64_t>(ts) * 1000000 / rate_ : static_cast<int64_t>(ts);
    *dtsUs = *ptsUs;
    *flags = obu::payloadIsKeyframe(payload, frameSize) ? kSampleFlagKeyframe : 0;
    frameOffset_ = off + 12 + frameSize;
    return SampleStatus::OK;
}

int64_t IvfDemuxer::seekTrack(size_t index, int64_t targetUs) {
    (void)index;
    lastError_.clear();

    // Walk frame headers from the start, remembering the last keyframe whose
    // pts <= targetUs. Frame 0 is always the initial keyframe.
    size_t off = 0;
    // Locate the first frame header via the stored file header length.
    // (Re-read it: frameOffset_ may have moved.)
    uint16_t headerLength = rd16(data_ + 6);
    off = headerLength;

    size_t bestOffset = off;
    int64_t bestPtsUs = 0;
    int walked = 0;
    while (off + 12 <= length_) {
        uint32_t frameSize = rd32(data_ + off);
        uint64_t ts = rd64(data_ + off + 4);
        if (off + 12 + frameSize > length_) {
            fail(DemuxError::TRUNCATED, "seekTrack: frame payload truncated at offset " +
                                            std::to_string(off));
            return -static_cast<int64_t>(DemuxError::TRUNCATED);
        }
        int64_t ptsUs = rate_ != 0 ? static_cast<int64_t>(ts) * 1000000 / rate_
                                   : static_cast<int64_t>(ts);
        if (ptsUs > targetUs) break;
        const uint8_t* payload = data_ + off + 12;
        if (walked == 0 || obu::payloadIsKeyframe(payload, frameSize)) {
            bestOffset = off;
            bestPtsUs = ptsUs;
        }
        off += 12 + frameSize;
        walked++;
    }
    frameOffset_ = bestOffset;
    return bestPtsUs;
}

DemuxError IvfDemuxer::resetTrack(size_t index) {
    (void)index;
    lastError_.clear();
    frameOffset_ = rd16(data_ + 6);
    return DemuxError::OK;
}

} // namespace video
