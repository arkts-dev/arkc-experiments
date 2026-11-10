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

#ifndef ARKTSX_VIDEO_DEMUXER_H
#define ARKTSX_VIDEO_DEMUXER_H

// Shared types for the hand-written container demuxers (Video Stage 1).
// Pure C++, no third-party code. Container implementations:
//   demux/ivf-demuxer.{h,cc}  — IVF (AV1 test vectors)     [Stage 1, M1]
//   demux/mp4-demuxer.{h,cc}  — MP4/ISOBMFF (av01/mp4a)    [Stage 1, M3]

#include <cstdint>
#include <cstddef>
#include <string>
#include <vector>

namespace video {

// ---------------------------------------------------------------------------
// Error codes — mirror of VideoError in arktsx/video/lib/types.ets. Keep in sync.
// Errors are states, not exceptions: interop methods return these codes and
// carry context through getLastError().
// ---------------------------------------------------------------------------
enum class DemuxError : int32_t {
    OK = 0,
    UNSUPPORTED_CONTAINER = 1,
    INVALID_ARGUMENT = 2,
    NOT_OPEN = 3,
    OUT_OF_RANGE = 4,
    TRUNCATED = 5,
    UNSUPPORTED_TRACK = 6,
    NO_DECODER_BACKEND = 7,
    DECODER_ERROR = 8,
    BUFFER_TOO_SMALL = 9,
    NOT_IMPLEMENTED = 10,
    INTERNAL = 11,
};

inline const char* demuxErrorName(DemuxError e) {
    switch (e) {
        case DemuxError::OK: return "OK";
        case DemuxError::UNSUPPORTED_CONTAINER: return "UNSUPPORTED_CONTAINER";
        case DemuxError::INVALID_ARGUMENT: return "INVALID_ARGUMENT";
        case DemuxError::NOT_OPEN: return "NOT_OPEN";
        case DemuxError::OUT_OF_RANGE: return "OUT_OF_RANGE";
        case DemuxError::TRUNCATED: return "TRUNCATED";
        case DemuxError::UNSUPPORTED_TRACK: return "UNSUPPORTED_TRACK";
        case DemuxError::NO_DECODER_BACKEND: return "NO_DECODER_BACKEND";
        case DemuxError::DECODER_ERROR: return "DECODER_ERROR";
        case DemuxError::BUFFER_TOO_SMALL: return "BUFFER_TOO_SMALL";
        case DemuxError::NOT_IMPLEMENTED: return "NOT_IMPLEMENTED";
        case DemuxError::INTERNAL: return "INTERNAL";
    }
    return "UNKNOWN";
}

// ---------------------------------------------------------------------------
// Enums mirrored from lib/types.ets
// ---------------------------------------------------------------------------
enum class TrackKind : int32_t { UNKNOWN = 0, VIDEO = 1, AUDIO = 2 };
enum class MediaCodec : int32_t { NONE = 0, AV1 = 1, MP3 = 2, PCM_S16LE = 3, AAC = 4, UNSUPPORTED = 5 };

// Sample status returned by readSample — mirror of SampleStatus in types.ets.
enum class SampleStatus : int32_t {
    OK = 0,
    EOS = 1,
    ERROR = 2,
    // The caller's output buffer is smaller than the sample; the sample is
    // NOT consumed — retry with a larger buffer (a code, not error text, so
    // callers never re-parse getLastError() to detect it).
    BUFFER_TOO_SMALL = 3,
};

// Saturating int64 add: timestamp fields come from untrusted tables and the
// accumulation loops would otherwise hit signed-overflow UB.
inline int64_t saturatingAdd(int64_t a, int64_t b) {
    if (b > 0 && a > INT64_MAX - b) return INT64_MAX;
    if (b < 0 && a < INT64_MIN - b) return INT64_MIN;
    return a + b;
}

// Sample flags (infoOut[5] bit positions, see MediaDemuxer.idl).
constexpr uint32_t kSampleFlagKeyframe = 1u << 0;
constexpr uint32_t kSampleFlagConfigPart = 1u << 1;

// ---------------------------------------------------------------------------
// Little-endian readers (IVF is little-endian on disk)
// ---------------------------------------------------------------------------
inline uint16_t rd16(const uint8_t* p) {
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t rd32(const uint8_t* p) {
    return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
           (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}

inline uint64_t rd64(const uint8_t* p) {
    return static_cast<uint64_t>(rd32(p)) | (static_cast<uint64_t>(rd32(p + 4)) << 32);
}

// Big-endian readers (MP4/ISOBMFF is big-endian on disk)
inline uint16_t be16(const uint8_t* p) {
    return static_cast<uint16_t>((static_cast<uint16_t>(p[0]) << 8) | p[1]);
}

inline uint32_t be32(const uint8_t* p) {
    return (static_cast<uint32_t>(p[0]) << 24) | (static_cast<uint32_t>(p[1]) << 16) |
           (static_cast<uint32_t>(p[2]) << 8) | static_cast<uint32_t>(p[3]);
}

inline uint64_t be64(const uint8_t* p) {
    return (static_cast<uint64_t>(be32(p)) << 32) | be32(p + 4);
}

inline uint32_t fourcc(const char s[4]) {
    return static_cast<uint32_t>(static_cast<uint8_t>(s[0])) |
           (static_cast<uint32_t>(static_cast<uint8_t>(s[1])) << 8) |
           (static_cast<uint32_t>(static_cast<uint8_t>(s[2])) << 16) |
           (static_cast<uint32_t>(static_cast<uint8_t>(s[3])) << 24);
}

inline std::string fourccStr(uint32_t v) {
    char s[5] = {
        static_cast<char>(v & 0xFF), static_cast<char>((v >> 8) & 0xFF),
        static_cast<char>((v >> 16) & 0xFF), static_cast<char>((v >> 24) & 0xFF), 0,
    };
    // Keep control chars out of error text
    for (int i = 0; i < 4; i++) {
        if (s[i] < 0x20 || s[i] > 0x7E) s[i] = '?';
    }
    return std::string(s);
}

// ---------------------------------------------------------------------------
// Parsed track metadata
// ---------------------------------------------------------------------------
struct TrackInfo {
    TrackKind kind{TrackKind::UNKNOWN};
    MediaCodec codec{MediaCodec::UNSUPPORTED};
    int32_t width{0};
    int32_t height{0};
    int32_t sampleRate{0};
    int32_t channels{0};
    int64_t timescale{0};   // ticks per second used by container timestamps
    int64_t durationUs{-1}; // -1 = unknown

    // Codec config bytes (IVF sequence header OBU / MP4 av1C payload)
    std::vector<uint8_t> config;
};

// ---------------------------------------------------------------------------
// Demuxer base. A demuxer owns no memory: it keeps a non-owning view of the
// whole-file buffer supplied at open() and parses lazily on demand.
// All methods are called from the pipeline worker thread only.
// ---------------------------------------------------------------------------
class Demuxer {
public:
    virtual ~Demuxer() = default;

    virtual const char* containerName() const = 0;
    virtual size_t trackCount() const = 0;
    virtual const TrackInfo& track(size_t index) const = 0;

    // Reads the next sample of the track into out (at most capacity bytes).
    // Fills size/pts/dts/flags. Returns SampleStatus.
    virtual SampleStatus readSample(size_t track, uint8_t* out, size_t capacity,
                                    size_t* size, int64_t* ptsUs, int64_t* dtsUs,
                                    uint32_t* flags) = 0;

    // Seeks to the keyframe with pts <= targetUs. Returns landed ptsUs or
    // a negative DemuxError cast to int64_t.
    virtual int64_t seekTrack(size_t track, int64_t targetUs) = 0;

    // Rewinds the track to its first sample. Returns DemuxError.
    virtual DemuxError resetTrack(size_t track) = 0;

    // Context text for the last failed operation ("" when none).
    virtual const std::string& lastError() const = 0;
};

// Sniffs the container signature. Returns the container short name
// ("ivf", "mp4") or nullptr when nothing matches.
const char* sniffContainer(const uint8_t* data, size_t length);

// ---------------------------------------------------------------------------
// AV1 OBU header-level peeking (used by demuxers for keyframe detection and
// sequence-header extraction; no decoding, no third-party code).
// obu_header byte: forbidden(1) obu_type(4) ext_flag(1) has_size(1) reserved(1)
// ---------------------------------------------------------------------------
namespace obu {

constexpr uint32_t kObuSequenceHeader = 1;
constexpr uint32_t kObuTemporalDelimiter = 2;
constexpr uint32_t kObuFrameHeader = 3;
constexpr uint32_t kObuTileGroup = 4;
constexpr uint32_t kObuFrame = 6;

// Reads a leb128 value. Returns bytes consumed, or 0 on malformation/EOB.
size_t readLeb128(const uint8_t* p, const uint8_t* end, uint64_t* value);

// True when the payload's first frame header (OBU_FRAME_HEADER or OBU_FRAME)
// is a KEY_FRAME. frame header byte 0: show_existing(1) frame_type(3)
// show_frame(1) error_resilient(1) ...; frame_type 0 = KEY_FRAME.
bool payloadIsKeyframe(const uint8_t* payload, size_t size);

// Copies the first OBU_SEQUENCE_HEADER (complete OBU: header + size + body)
// from the payload into out. Returns true when found.
bool extractSequenceHeader(const uint8_t* payload, size_t size, std::vector<uint8_t>* out);

} // namespace obu

} // namespace video

#endif // ARKTSX_VIDEO_DEMUXER_H
