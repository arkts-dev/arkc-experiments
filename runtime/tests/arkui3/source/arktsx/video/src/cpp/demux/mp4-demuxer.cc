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

#include "mp4-demuxer.h"

#include <algorithm>
#include <cstring>

// MP4/ISOBMFF structure reference used below (all fields big-endian; offsets
// are relative to a box's payload, i.e. past the 8-byte size+type header):
//   tkhd  v0: width@76 height@80 (16.16 fixed)   v1: width@84 height@88
//   mdhd  v0: timescale@12 duration@16           v1: timescale@20 duration@24
//   hdlr  handler_type@8
//   stsd  entry_count@4, sample entries@8 (each entry itself a box)
//   stts/stss/stco/ctts: count@4, entries@8
//   stsc: count@4, 12-byte entries@8 (first_chunk, samples_per_chunk, sdi)
//   stsz: sample_size@4, sample_count@8, per-sample sizes@12
// Visual sample entry (v0): width@24 height@26, child boxes@78.
// Audio sample entry (v0): channelcount@16, samplerate@24 (16.16), children@28.

namespace video {
namespace {

// A located box: 4-byte type + payload range.
struct Box {
    const uint8_t* type{nullptr};
    const uint8_t* payload{nullptr};
    size_t size{0};

    template <size_t N>
    bool is(const char (&t)[N]) const {
        static_assert(N == 5, "box type literals are 4 chars");
        return type != nullptr && memcmp(type, t, 4) == 0;
    }
};

// Failure propagation out of the parse tree.
struct ParseFail {
    DemuxError code{DemuxError::OK};
    std::string context;

    void set(DemuxError c, const std::string& ctx) {
        if (code == DemuxError::OK) {
            code = c;
            context = ctx;
        }
    }
};

using BoxFn = bool (*)(const Box& box, void* state);

// Iterates the boxes in [begin, end). The callback returns false to stop the
// walk early (not an error). Returns false only when the box structure itself
// is malformed or truncated within the range.
bool walkBoxes(const uint8_t* begin, const uint8_t* end, BoxFn callback, void* state) {
    const uint8_t* p = begin;
    while (p + 8 <= end) {
        uint64_t size = be32(p);
        size_t headerSize = 8;
        if (size == 1) {
            if (p + 16 > end) return false;
            size = be64(p + 8); // largesize
            headerSize = 16;
        } else if (size == 0) {
            size = static_cast<uint64_t>(end - p); // box extends to the end
        }
        if (size < headerSize || size > static_cast<uint64_t>(end - p)) return false;
        Box box{p + 4, p + headerSize, static_cast<size_t>(size - headerSize)};
        if (!callback(box, state)) return true;
        p += size;
    }
    return p == end; // trailing partial header is a truncation
}

// Collects every visited box (the parse driver then inspects the list).
struct BoxSink {
    std::vector<Box> found;
};

bool collectAll(const Box& box, void* state) {
    static_cast<BoxSink*>(state)->found.push_back(box);
    return true;
}

// First box only (sample entries).
bool collectFirst(const Box& box, void* state) {
    *static_cast<Box*>(state) = box;
    return false;
}

// Reads an MPEG-4 descriptor length (1-4 bytes, 7 bits each, high bit set =
// more). Returns bytes consumed, or 0 on malformation.
size_t descriptorLength(const uint8_t* p, size_t size, uint32_t* value) {
    uint32_t v = 0;
    for (size_t i = 0; i < 4; i++) {
        if (i >= size) return 0;
        const uint8_t b = p[i];
        v = (v << 7) | (b & 0x7F);
        if ((b & 0x80) == 0) {
            *value = v;
            return i + 1;
        }
    }
    return 0;
}

// Extracts the objectTypeIndication from an esds payload
// (ES_Descriptor 0x03 -> DecoderConfigDescriptor 0x04 -> OTI byte).
// Returns 0 when the walk does not find one.
uint32_t parseOtiFromEsds(const uint8_t* p, size_t size) {
    if (size < 2 || p[0] != 0x03) return 0;
    uint32_t esLen = 0;
    const size_t esLenBytes = descriptorLength(p + 1, size - 1, &esLen);
    if (esLenBytes == 0) return 0;
    const uint8_t* body = p + 1 + esLenBytes;
    const size_t bodyLen = std::min<size_t>(esLen, size - (1 + esLenBytes));
    if (bodyLen < 3) return 0;
    size_t off = 3; // ES_ID(2) + streamPriority/flags(1)
    const uint8_t flags = body[2];
    if ((flags & 0x80) != 0) off += 2; // dependsOn_ES_ID
    if ((flags & 0x40) != 0) off += 2; // OCR_ES_Id
    if ((flags & 0x20) != 0) {         // URL string, length-prefixed
        if (off >= bodyLen) return 0;
        off += 1 + body[off];
    }
    if (off + 2 > bodyLen || body[off] != 0x04) return 0; // DecoderConfigDescriptor
    uint32_t dcLen = 0;
    const size_t dcLenBytes = descriptorLength(body + off + 1, bodyLen - off - 1, &dcLen);
    if (dcLenBytes == 0 || off + 1 + dcLenBytes >= bodyLen) return 0;
    return body[off + 1 + dcLenBytes]; // objectTypeIndication
}

// ---------------------------------------------------------------------------
// stsd sample-entry parsing (fills the TrackInfo fields it understands)
// ---------------------------------------------------------------------------
bool parseStsdEntry(const Box& stsd, TrackInfo* info, ParseFail* fail) {
    if (stsd.payload == nullptr || stsd.size < 8) {
        fail->set(DemuxError::TRUNCATED, "missing or short stsd");
        return false;
    }
    if (be32(stsd.payload + 4) < 1) {
        fail->set(DemuxError::TRUNCATED, "stsd has no sample description");
        return false;
    }
    Box entry{};
    if (!walkBoxes(stsd.payload + 8, stsd.payload + stsd.size, collectFirst, &entry)) {
        fail->set(DemuxError::TRUNCATED, "malformed first sample entry");
        return false;
    }

    if (entry.is("av01")) {
        info->kind = TrackKind::VIDEO;
        info->codec = MediaCodec::AV1;
        if (entry.size >= 28) { // visual entry: width@24 height@26
            info->width = be16(entry.payload + 24);
            info->height = be16(entry.payload + 26);
        }
        BoxSink children;
        if (entry.size > 78 &&
            !walkBoxes(entry.payload + 78, entry.payload + entry.size, collectAll, &children)) {
            fail->set(DemuxError::TRUNCATED, "malformed av01 child boxes");
            return false;
        }
        for (const Box& child : children.found) {
            if (child.is("sinf")) {
                fail->set(DemuxError::UNSUPPORTED_TRACK, "encrypted track (sinf) is not supported");
                return false;
            }
            if (child.is("av1C")) {
                // av1C payload: 4 fixed config bytes, then the configOBUs (a
                // sequence header OBU). The OBU bytes are the track config —
                // identical to what the IVF demuxer extracts in band.
                if (child.size < 5) {
                    fail->set(DemuxError::TRUNCATED, "av1C box has no configOBUs");
                    return false;
                }
                info->config.assign(child.payload + 4, child.payload + child.size);
            }
        }
        return true;
    }
    if (entry.is("encv") || entry.is("enca")) {
        fail->set(DemuxError::UNSUPPORTED_TRACK,
                  std::string("encrypted sample entry (") + (entry.is("encv") ? "encv" : "enca") +
                      ") is not supported");
        return false;
    }
    if (entry.is("mp4a")) {
        info->kind = TrackKind::AUDIO;
        info->codec = MediaCodec::UNSUPPORTED;
        if (entry.size >= 28) {
            info->channels = be16(entry.payload + 16);
            info->sampleRate = static_cast<int32_t>(be32(entry.payload + 24) >> 16);
        }
        BoxSink children;
        if (entry.size > 28 &&
            !walkBoxes(entry.payload + 28, entry.payload + entry.size, collectAll, &children)) {
            fail->set(DemuxError::TRUNCATED, "malformed mp4a child boxes");
            return false;
        }
        for (const Box& child : children.found) {
            if (child.is("esds")) {
                // esds is a FullBox: version(1) + flags(3) precede the
                // ES_Descriptor. parseOtiFromEsds expects the ES_Descriptor tag
                // first, so skip the 4-byte full-box header.
                const uint32_t oti = child.size >= 4
                    ? parseOtiFromEsds(child.payload + 4, child.size - 4)
                    : 0;
                if (oti == 0x69 || oti == 0x6B) info->codec = MediaCodec::MP3;
                else if (oti == 0x40) info->codec = MediaCodec::AAC;
                // Anything else stays UNSUPPORTED (named by codec value).
            }
        }
        return true;
    }
    if (entry.is("ipcm")) {
        info->kind = TrackKind::AUDIO;
        info->codec = MediaCodec::UNSUPPORTED; // resolved by pcmC below
        if (entry.size >= 28) { // same audio sample entry layout as mp4a
            info->channels = be16(entry.payload + 16);
            info->sampleRate = static_cast<int32_t>(be32(entry.payload + 24) >> 16);
        }
        BoxSink children;
        if (entry.size > 28 &&
            !walkBoxes(entry.payload + 28, entry.payload + entry.size, collectAll, &children)) {
            fail->set(DemuxError::TRUNCATED, "malformed ipcm child boxes");
            return false;
        }
        for (const Box& child : children.found) {
            if (!child.is("pcmC")) continue;
            // pcmC is a FullBox (version + flags), then format_flags +
            // PCM_sample_size. format_flags bit0 = little-endian (ffmpeg
            // writes 1 for s16le, 0 for s16be). The AudioPlayer ring consumes
            // signed 16-bit little-endian only, so anything else is unsupported.
            if (child.size < 6) {
                fail->set(DemuxError::TRUNCATED, "short pcmC box");
                return false;
            }
            const uint8_t formatFlags = child.payload[4];
            const uint8_t sampleSize = child.payload[5];
            if ((formatFlags & 0x01) != 0 && sampleSize == 16) {
                info->codec = MediaCodec::PCM_S16LE;
            }
        }
        return true;
    }
    if (entry.is("fpcm")) {
        // 32-bit float PCM — not the s16le the AudioPlayer ring consumes.
        info->kind = TrackKind::AUDIO;
        info->codec = MediaCodec::UNSUPPORTED;
        return true;
    }
    // Unrecognized codec: keep the track (the sample tables are
    // codec-agnostic) with a named-unsupported codec; the decode layer
    // refuses it.
    info->codec = MediaCodec::UNSUPPORTED;
    return true;
}

// ---------------------------------------------------------------------------
// Sample-table expansion (stsz/stts/ctts/stsc/stco|co64/stss)
// ---------------------------------------------------------------------------
bool expandSizes(const Box& stsz, size_t fileLength, std::vector<uint32_t>* sizes, uint32_t* count,
                 ParseFail* fail) {
    if (stsz.payload == nullptr || stsz.size < 12) {
        fail->set(DemuxError::TRUNCATED, "missing or short stsz");
        return false;
    }
    const uint32_t uniform = be32(stsz.payload + 4);
    *count = be32(stsz.payload + 8);
    if (static_cast<uint64_t>(*count) > fileLength) {
        // Each sample occupies at least one byte of the file.
        fail->set(DemuxError::TRUNCATED, "stsz sample count exceeds file size");
        return false;
    }
    if (uniform != 0) {
        // Sample byte ranges are disjoint and live inside the file, so a
        // uniform table claiming more total bytes than the file amplifies
        // ~28 bytes of host memory per 4 declared bytes (and then fails at
        // read time anyway) — reject it here.
        if (static_cast<uint64_t>(*count) * uniform > fileLength) {
            fail->set(DemuxError::TRUNCATED, "stsz uniform table exceeds file size");
            return false;
        }
        sizes->assign(*count, uniform);
        return true;
    }
    if (stsz.size < 12 + static_cast<size_t>(*count) * 4) {
        fail->set(DemuxError::TRUNCATED, "stsz entry table truncated");
        return false;
    }
    sizes->resize(*count);
    for (uint32_t i = 0; i < *count; i++) {
        (*sizes)[i] = be32(stsz.payload + 12 + static_cast<size_t>(i) * 4);
    }
    return true;
}

bool expandDts(const Box& stts, uint32_t count, std::vector<int64_t>* dts, ParseFail* fail) {
    if (stts.payload == nullptr || stts.size < 8) {
        fail->set(DemuxError::TRUNCATED, "missing or short stts");
        return false;
    }
    const uint32_t entries = be32(stts.payload + 4);
    if (stts.size < 8 + static_cast<size_t>(entries) * 8) {
        fail->set(DemuxError::TRUNCATED, "stts entry table truncated");
        return false;
    }
    dts->assign(count, 0);
    uint32_t sample = 0;
    int64_t ticks = 0;
    for (uint32_t e = 0; e < entries && sample < count; e++) {
        const uint32_t run = be32(stts.payload + 8 + static_cast<size_t>(e) * 8);
        const int64_t delta = be32(stts.payload + 12 + static_cast<size_t>(e) * 8);
        for (uint32_t k = 0; k < run && sample < count; k++) {
            (*dts)[sample++] = ticks;
            ticks = saturatingAdd(ticks, delta);
        }
    }
    if (sample < count) {
        fail->set(DemuxError::TRUNCATED,
                  "stts covers only " + std::to_string(sample) + " of " + std::to_string(count) +
                      " samples");
        return false;
    }
    return true;
}

bool expandCts(const Box& ctts, uint32_t count, std::vector<int64_t>* cts, ParseFail* fail) {
    if (ctts.payload == nullptr) return true; // no ctts: pts == dts
    if (ctts.size < 8) {
        fail->set(DemuxError::TRUNCATED, "short ctts");
        return false;
    }
    const uint8_t version = ctts.payload[0];
    const uint32_t entries = be32(ctts.payload + 4);
    if (ctts.size < 8 + static_cast<size_t>(entries) * 8) {
        fail->set(DemuxError::TRUNCATED, "ctts entry table truncated");
        return false;
    }
    cts->assign(count, 0);
    uint32_t sample = 0;
    for (uint32_t e = 0; e < entries && sample < count; e++) {
        const uint32_t run = be32(ctts.payload + 8 + static_cast<size_t>(e) * 8);
        const uint32_t raw = be32(ctts.payload + 12 + static_cast<size_t>(e) * 8);
        const int64_t offset = version == 1 ? static_cast<int64_t>(static_cast<int32_t>(raw))
                                            : static_cast<int64_t>(raw);
        for (uint32_t k = 0; k < run && sample < count; k++) {
            (*cts)[sample++] = offset;
        }
    }
    if (sample < count) {
        fail->set(DemuxError::TRUNCATED,
                  "ctts covers only " + std::to_string(sample) + " of " + std::to_string(count) +
                      " samples");
        return false;
    }
    return true;
}

bool expandOffsets(const Box& stsc, const Box& stco, const Box& co64,
                   const std::vector<uint32_t>& sizes, std::vector<uint64_t>* offsets,
                   ParseFail* fail) {
    const bool is64 = co64.payload != nullptr;
    const Box& chunkBox = is64 ? co64 : stco;
    if (stsc.payload == nullptr || stsc.size < 8) {
        fail->set(DemuxError::TRUNCATED, "missing or short stsc");
        return false;
    }
    if (chunkBox.payload == nullptr || chunkBox.size < 8) {
        fail->set(DemuxError::TRUNCATED, "missing or short chunk-offset box (stco/co64)");
        return false;
    }
    const uint32_t scEntries = be32(stsc.payload + 4);
    if (stsc.size < 8 + static_cast<size_t>(scEntries) * 12) {
        fail->set(DemuxError::TRUNCATED, "stsc entry table truncated");
        return false;
    }
    // stsc entries are 12 bytes at payload+8: first_chunk(1-based),
    // samples_per_chunk, sample_description_index.
    const auto firstChunkAt = [&stsc](uint32_t e) {
        return be32(stsc.payload + 8 + static_cast<size_t>(e) * 12);
    };
    const auto samplesPerChunkAt = [&stsc](uint32_t e) {
        return be32(stsc.payload + 12 + static_cast<size_t>(e) * 12);
    };
    const auto descriptionAt = [&stsc](uint32_t e) {
        return be32(stsc.payload + 16 + static_cast<size_t>(e) * 12);
    };
    const uint32_t chunkCount = be32(chunkBox.payload + 4);
    const size_t chunkEntrySize = is64 ? 8 : 4;
    if (chunkBox.size < 8 + static_cast<size_t>(chunkCount) * chunkEntrySize) {
        fail->set(DemuxError::TRUNCATED, "chunk-offset table truncated");
        return false;
    }
    if (scEntries == 0 && !sizes.empty()) {
        // An empty stsc passes the size check above but leaves the loop below
        // reading entry 0 of a table that has no entries.
        fail->set(DemuxError::TRUNCATED, "stsc has no entries but the track has samples");
        return false;
    }
    if (scEntries > 0 && firstChunkAt(0) > 1) {
        fail->set(DemuxError::UNSUPPORTED_CONTAINER, "stsc starts past the first chunk");
        return false;
    }

    const size_t count = sizes.size();
    offsets->assign(count, 0);
    size_t sample = 0;
    uint32_t entry = 0;
    for (uint32_t chunk = 1; chunk <= chunkCount && sample < count; chunk++) {
        while (entry + 1 < scEntries && firstChunkAt(entry + 1) <= chunk) {
            entry++;
        }
        const uint32_t samplesPerChunk = samplesPerChunkAt(entry);
        const uint32_t descriptionIndex = descriptionAt(entry);
        if (descriptionIndex > 1) {
            fail->set(DemuxError::UNSUPPORTED_TRACK,
                      "alternate sample descriptions (index " + std::to_string(descriptionIndex) +
                          ") not supported");
            return false;
        }
        const size_t chunkAt = 8 + static_cast<size_t>(chunk - 1) * chunkEntrySize;
        uint64_t offset = is64 ? be64(chunkBox.payload + chunkAt) : be32(chunkBox.payload + chunkAt);
        for (uint32_t k = 0; k < samplesPerChunk && sample < count; k++) {
            (*offsets)[sample] = offset;
            offset += sizes[sample];
            sample++;
        }
    }
    if (sample < count) {
        fail->set(DemuxError::TRUNCATED,
                  "chunk tables cover only " + std::to_string(sample) + " of " +
                      std::to_string(count) + " samples");
        return false;
    }
    return true;
}

bool expandSync(const Box& stss, uint32_t count, std::vector<uint32_t>* sync, ParseFail* fail) {
    if (stss.payload == nullptr) return true; // absent: only sample 0 is sync
    if (stss.size < 8) {
        fail->set(DemuxError::TRUNCATED, "short stss");
        return false;
    }
    const uint32_t entries = be32(stss.payload + 4);
    if (stss.size < 8 + static_cast<size_t>(entries) * 4) {
        fail->set(DemuxError::TRUNCATED, "stss entry table truncated");
        return false;
    }
    sync->reserve(entries);
    for (uint32_t i = 0; i < entries; i++) {
        const uint32_t oneBased = be32(stss.payload + 8 + static_cast<size_t>(i) * 4);
        if (oneBased == 0 || oneBased > count) {
            fail->set(DemuxError::TRUNCATED, "stss entry out of sample range");
            return false;
        }
        sync->push_back(oneBased - 1);
    }
    return true;
}

// ---------------------------------------------------------------------------
// Per-trak parse: metadata + located sample-table boxes. The tables are
// expanded by the caller, which has Mp4Demuxer private access.
// ---------------------------------------------------------------------------
struct ParsedTrak {
    TrackInfo info;
    int64_t timescale{0};
    int64_t durationTicks{-1};
    int handlerKind{0}; // 0 unknown, 1 vide, 2 soun
    bool haveTkhd{false};
    int32_t tkhdWidth{0};
    int32_t tkhdHeight{0};
    Box stsd, stts, ctts, stsc, stsz, stco, co64, stss;
};

bool parseOneTrak(const Box& trak, ParsedTrak* out, ParseFail* fail) {
    BoxSink trakBoxes;
    if (!walkBoxes(trak.payload, trak.payload + trak.size, collectAll, &trakBoxes)) {
        fail->set(DemuxError::TRUNCATED, "box structure truncated inside trak");
        return false;
    }
    for (const Box& box : trakBoxes.found) {
        if (box.is("tkhd") && box.size >= 84) {
            const size_t widthAt = box.payload[0] == 1 ? 84 : 76;
            if (box.size >= widthAt + 8) {
                out->tkhdWidth = static_cast<int32_t>(be32(box.payload + widthAt) >> 16);
                out->tkhdHeight = static_cast<int32_t>(be32(box.payload + widthAt + 4) >> 16);
                out->haveTkhd = true;
            }
        } else if (box.is("mdia")) {
            BoxSink mdiaBoxes;
            if (!walkBoxes(box.payload, box.payload + box.size, collectAll, &mdiaBoxes)) {
                fail->set(DemuxError::TRUNCATED, "box structure truncated inside mdia");
                return false;
            }
            for (const Box& m : mdiaBoxes.found) {
                if (m.is("mdhd") && m.size >= 20) {
                    if (m.payload[0] == 1 && m.size >= 32) {
                        out->timescale = be32(m.payload + 20);
                        const uint64_t d = be64(m.payload + 24);
                        out->durationTicks = d == UINT64_MAX ? -1 : static_cast<int64_t>(d);
                    } else {
                        out->timescale = be32(m.payload + 12);
                        const uint32_t d = be32(m.payload + 16);
                        out->durationTicks = d == UINT32_MAX ? -1 : static_cast<int64_t>(d);
                    }
                } else if (m.is("hdlr") && m.size >= 12) {
                    if (memcmp(m.payload + 8, "vide", 4) == 0) out->handlerKind = 1;
                    else if (memcmp(m.payload + 8, "soun", 4) == 0) out->handlerKind = 2;
                } else if (m.is("minf")) {
                    BoxSink minfBoxes;
                    if (!walkBoxes(m.payload, m.payload + m.size, collectAll, &minfBoxes)) {
                        fail->set(DemuxError::TRUNCATED, "box structure truncated inside minf");
                        return false;
                    }
                    for (const Box& mf : minfBoxes.found) {
                        if (!mf.is("stbl")) continue;
                        BoxSink stblBoxes;
                        if (!walkBoxes(mf.payload, mf.payload + mf.size, collectAll, &stblBoxes)) {
                            fail->set(DemuxError::TRUNCATED, "box structure truncated inside stbl");
                            return false;
                        }
                        for (const Box& sb : stblBoxes.found) {
                            if (sb.is("stsd")) out->stsd = sb;
                            else if (sb.is("stts")) out->stts = sb;
                            else if (sb.is("ctts")) out->ctts = sb;
                            else if (sb.is("stsc")) out->stsc = sb;
                            else if (sb.is("stsz")) out->stsz = sb;
                            else if (sb.is("stz2")) {
                                fail->set(DemuxError::UNSUPPORTED_CONTAINER,
                                          "stz2 (compact sizes) not supported");
                                return false;
                            } else if (sb.is("stco")) out->stco = sb;
                            else if (sb.is("co64")) out->co64 = sb;
                            else if (sb.is("stss")) out->stss = sb;
                        }
                    }
                }
            }
        }
    }
    return true;
}

} // namespace

// ---------------------------------------------------------------------------
// Mp4Demuxer
// ---------------------------------------------------------------------------
Mp4Demuxer* Mp4Demuxer::create(const uint8_t* data, size_t length, DemuxError* err,
                               std::string* context) {
    *err = DemuxError::OK;
    context->clear();
    if (data == nullptr || length < 8) {
        *err = DemuxError::TRUNCATED;
        *context = "file too small for a box header";
        return nullptr;
    }

    // Top-level walk: locate moov, reject fragmented files up front.
    BoxSink top;
    if (!walkBoxes(data, data + length, collectAll, &top)) {
        *err = DemuxError::TRUNCATED;
        *context = "box structure truncated at top level";
        return nullptr;
    }
    const Box* moov = nullptr;
    for (const Box& box : top.found) {
        if (box.is("moof") || box.is("styp")) {
            *err = DemuxError::UNSUPPORTED_CONTAINER;
            *context = "fragmented MP4 (moof/styp) is not supported in stage 1";
            return nullptr;
        }
        if (box.is("moov")) moov = &box;
    }
    if (moov == nullptr) {
        *err = DemuxError::UNSUPPORTED_CONTAINER;
        *context = "no moov box (metadata missing or truncated)";
        return nullptr;
    }

    auto* d = new Mp4Demuxer();
    d->data_ = data;
    d->length_ = length;

    ParseFail fail;
    BoxSink moovBoxes;
    if (!walkBoxes(moov->payload, moov->payload + moov->size, collectAll, &moovBoxes)) {
        fail.set(DemuxError::TRUNCATED, "box structure truncated inside moov");
    }
    for (const Box& trak : moovBoxes.found) {
        if (fail.code != DemuxError::OK) break;
        if (!trak.is("trak")) continue;

        ParsedTrak pt;
        if (!parseOneTrak(trak, &pt, &fail)) break;
        if (!parseStsdEntry(pt.stsd, &pt.info, &fail)) break;

        // Entry fourcc carried no kind: fall back to the handler.
        if (pt.info.kind == TrackKind::UNKNOWN) {
            if (pt.handlerKind == 1) pt.info.kind = TrackKind::VIDEO;
            else if (pt.handlerKind == 2) pt.info.kind = TrackKind::AUDIO;
        }
        if (pt.info.kind == TrackKind::UNKNOWN) continue; // meta/hint trak: skip
        if (pt.timescale <= 0) {
            fail.set(DemuxError::TRUNCATED, "track has no mdhd timescale");
            break;
        }

        TrackState t;
        t.info = pt.info;
        if (pt.haveTkhd && pt.tkhdWidth > 0 && pt.tkhdHeight > 0) {
            t.info.width = pt.tkhdWidth; // tkhd carries the display dimensions
            t.info.height = pt.tkhdHeight;
        }
        t.info.timescale = pt.timescale;
        if (pt.durationTicks > 0) {
            t.info.durationUs = ticksToUs(pt.durationTicks, pt.timescale);
        }

        uint32_t count = 0;
        if (!expandSizes(pt.stsz, d->length_, &t.sizes, &count, &fail)) break;
        if (!expandDts(pt.stts, count, &t.dtsTicks, &fail)) break;
        if (!expandCts(pt.ctts, count, &t.ctsTicks, &fail)) break;
        if (!expandOffsets(pt.stsc, pt.stco, pt.co64, t.sizes, &t.offsets, &fail)) break;
        if (!expandSync(pt.stss, count, &t.syncSamples, &fail)) break;
        t.allSync = t.info.kind == TrackKind::AUDIO && t.syncSamples.empty();

        d->tracks_.push_back(std::move(t));
    }
    if (fail.code == DemuxError::OK && d->tracks_.empty()) {
        fail.set(DemuxError::UNSUPPORTED_CONTAINER, "moov has no usable trak");
    }

    if (fail.code != DemuxError::OK) {
        *err = fail.code;
        *context = fail.context;
        delete d;
        return nullptr;
    }
    return d;
}

void Mp4Demuxer::fail(DemuxError code, const std::string& context) {
    lastError_ = std::string(demuxErrorName(code)) + ": " + context;
}

bool Mp4Demuxer::isSync(const TrackState& t, size_t sample) {
    if (t.allSync) return true;
    if (t.syncSamples.empty()) return sample == 0;
    return std::binary_search(t.syncSamples.begin(), t.syncSamples.end(),
                              static_cast<uint32_t>(sample));
}

SampleStatus Mp4Demuxer::readSample(size_t index, uint8_t* out, size_t capacity, size_t* size,
                                    int64_t* ptsUs, int64_t* dtsUs, uint32_t* flags) {
    lastError_.clear();
    *size = 0;
    *ptsUs = 0;
    *dtsUs = 0;
    *flags = 0;

    TrackState& t = tracks_[index]; // caller bounds-checks
    if (t.cursor >= t.sizes.size()) return SampleStatus::EOS;
    const size_t i = t.cursor;
    const uint64_t offset = t.offsets[i];
    const uint32_t sampleSize = t.sizes[i];
    // Overflow-safe bounds check: a co64 entry near 2^64 would wrap the sum
    // past the check and memcpy from a wild pointer.
    if (offset > length_ || sampleSize > length_ - offset) {
        fail(DemuxError::TRUNCATED,
             "readSample: sample " + std::to_string(i) + " runs past end of file");
        return SampleStatus::ERROR;
    }
    if (sampleSize > capacity) {
        fail(DemuxError::BUFFER_TOO_SMALL,
             "readSample: sample is " + std::to_string(sampleSize) + " bytes, capacity " +
                 std::to_string(capacity));
        return SampleStatus::BUFFER_TOO_SMALL;
    }
    memcpy(out, data_ + offset, sampleSize);
    *size = sampleSize;
    *dtsUs = ticksToUs(t.dtsTicks[i], t.info.timescale);
    *ptsUs = ticksToUs(ptsTicksAt(t, i), t.info.timescale);
    *flags = isSync(t, i) ? kSampleFlagKeyframe : 0;
    t.cursor++;
    return SampleStatus::OK;
}

int64_t Mp4Demuxer::seekTrack(size_t index, int64_t targetUs) {
    lastError_.clear();
    TrackState& t = tracks_[index];

    // Last sync sample with pts <= targetUs (sample 0 when none qualifies).
    size_t best = 0;
    if (t.allSync) {
        for (size_t i = 0; i < t.sizes.size(); i++) {
            if (ticksToUs(ptsTicksAt(t, i), t.info.timescale) <= targetUs) best = i;
            else break;
        }
    } else if (!t.syncSamples.empty()) {
        for (uint32_t sample : t.syncSamples) {
            if (ticksToUs(ptsTicksAt(t, static_cast<size_t>(sample)), t.info.timescale) <= targetUs) {
                best = sample;
            } else {
                break;
            }
        }
    }
    t.cursor = best;
    return ticksToUs(ptsTicksAt(t, best), t.info.timescale);
}

DemuxError Mp4Demuxer::resetTrack(size_t index) {
    lastError_.clear();
    tracks_[index].cursor = 0;
    return DemuxError::OK;
}

} // namespace video
