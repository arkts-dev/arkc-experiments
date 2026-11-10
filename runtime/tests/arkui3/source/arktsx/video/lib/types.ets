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

/**
 * Shared value types for the video module (Video Stage 1).
 *
 * Error codes are numeric states, not exceptions (roadmap requirement):
 * native interop returns them as i32 and carries context through
 * MediaDemuxer.getLastError(). This table mirrors DemuxError in
 * src/cpp/demuxer.h — keep the two in sync.
 */

import { DirectBuffer } from "arktsx.io"

/** Result codes for demuxer and pipeline operations. */
export enum VideoError {
    /** Operation succeeded. */
    OK = 0,
    /** No known container signature at the start of the data. */
    UNSUPPORTED_CONTAINER = 1,
    /** Null/zero-length buffer or out-of-range parameter. */
    INVALID_ARGUMENT = 2,
    /** Demuxer was not opened (or was closed). */
    NOT_OPEN = 3,
    /** Track index outside 0..trackCount-1. */
    OUT_OF_RANGE = 4,
    /** Container structure ends mid-box / mid-frame. */
    TRUNCATED = 5,
    /** Track codec is recognized but deliberately not supported (e.g. AAC audio). */
    UNSUPPORTED_TRACK = 6,
    /** No decoder backend registered for the track's codec — see decoder-registry.ets. */
    NO_DECODER_BACKEND = 7,
    /** Registered decoder failed mid-stream. */
    DECODER_ERROR = 8,
    /** Caller-provided output buffer is smaller than the payload. */
    BUFFER_TOO_SMALL = 9,
    /** Capability declared but not wired in this build yet. */
    NOT_IMPLEMENTED = 10,
    /** Unexpected internal condition (file a bug). */
    INTERNAL = 11,
}

/** Convert a raw native result code into a VideoError. */
export function toVideoError(code: int): VideoError {
    switch (code) {
        case 0: return VideoError.OK
        case 1: return VideoError.UNSUPPORTED_CONTAINER
        case 2: return VideoError.INVALID_ARGUMENT
        case 3: return VideoError.NOT_OPEN
        case 4: return VideoError.OUT_OF_RANGE
        case 5: return VideoError.TRUNCATED
        case 6: return VideoError.UNSUPPORTED_TRACK
        case 7: return VideoError.NO_DECODER_BACKEND
        case 8: return VideoError.DECODER_ERROR
        case 9: return VideoError.BUFFER_TOO_SMALL
        case 10: return VideoError.NOT_IMPLEMENTED
        default: return VideoError.INTERNAL
    }
}

/** Human-readable name of a VideoError code. */
export function videoErrorToString(err: VideoError): string {
    switch (err) {
        case VideoError.OK: return "OK"
        case VideoError.UNSUPPORTED_CONTAINER: return "UNSUPPORTED_CONTAINER"
        case VideoError.INVALID_ARGUMENT: return "INVALID_ARGUMENT"
        case VideoError.NOT_OPEN: return "NOT_OPEN"
        case VideoError.OUT_OF_RANGE: return "OUT_OF_RANGE"
        case VideoError.TRUNCATED: return "TRUNCATED"
        case VideoError.UNSUPPORTED_TRACK: return "UNSUPPORTED_TRACK"
        case VideoError.NO_DECODER_BACKEND: return "NO_DECODER_BACKEND"
        case VideoError.DECODER_ERROR: return "DECODER_ERROR"
        case VideoError.BUFFER_TOO_SMALL: return "BUFFER_TOO_SMALL"
        case VideoError.NOT_IMPLEMENTED: return "NOT_IMPLEMENTED"
        case VideoError.INTERNAL: return "INTERNAL"
    }
    return "UNKNOWN"
}

/**
 * Codec identifiers crossing the demuxer/decoder boundary.
 * Values are stable wire codes (also returned by native getTrackCodec).
 */
export enum MediaCodec {
    /** No / not-yet-known codec. */
    NONE = 0,
    /** AOM AV1 (stage 1: libgav1 backend). */
    AV1 = 1,
    /** MP3 audio (stage 1: vendored dr_mp3). */
    MP3 = 2,
    /** Uncompressed signed 16-bit little-endian PCM. */
    PCM_S16LE = 3,
    /** AAC audio — deliberately unsupported in stage 1 (plays silently). */
    AAC = 4,
    /** Container advertised a codec this build does not handle. */
    UNSUPPORTED = 5,
}

/** Convert a raw native codec code into a MediaCodec. */
export function toMediaCodec(code: int): MediaCodec {
    switch (code) {
        case 0: return MediaCodec.NONE
        case 1: return MediaCodec.AV1
        case 2: return MediaCodec.MP3
        case 3: return MediaCodec.PCM_S16LE
        case 4: return MediaCodec.AAC
        default: return MediaCodec.UNSUPPORTED
    }
}

/** Human-readable codec name. */
export function mediaCodecToString(codec: MediaCodec): string {
    switch (codec) {
        case MediaCodec.NONE: return "none"
        case MediaCodec.AV1: return "av1"
        case MediaCodec.MP3: return "mp3"
        case MediaCodec.PCM_S16LE: return "pcm_s16le"
        case MediaCodec.AAC: return "aac"
        case MediaCodec.UNSUPPORTED: return "unsupported"
    }
    return "unknown"
}

/** Parse a codec name produced by mediaCodecToString. */
export function parseMediaCodec(name: string): MediaCodec {
    switch (name) {
        case "none": return MediaCodec.NONE
        case "av1": return MediaCodec.AV1
        case "mp3": return MediaCodec.MP3
        case "pcm_s16le": return MediaCodec.PCM_S16LE
        case "aac": return MediaCodec.AAC
        default: return MediaCodec.UNSUPPORTED
    }
}

/** Track kind (native getTrackKind). */
export enum TrackKind {
    UNKNOWN = 0,
    VIDEO = 1,
    AUDIO = 2,
}

/** Convert a raw native track kind into a TrackKind. */
export function toTrackKind(code: int): TrackKind {
    switch (code) {
        case 1: return TrackKind.VIDEO
        case 2: return TrackKind.AUDIO
        default: return TrackKind.UNKNOWN
    }
}

/** Result of a demuxer readSample call. */
export enum SampleStatus {
    /** A sample was copied out; read the info array for size/pts/flags. */
    OK = 0,
    /** No more samples on this track. */
    EOS = 1,
    /** Operation failed; see MediaDemuxer.getLastError(). */
    ERROR = 2,
    /** The output buffer is smaller than the sample; the sample was NOT
     * consumed — retry with a larger buffer (same track cursor position). */
    BUFFER_TOO_SMALL = 3,
}

/**
 * Decoded-frame status returned by a decoder session.
 */
export enum DecodeStatus {
    /** A frame was written to the RGBA output buffer. */
    FRAME_READY = 0,
    /** Input accepted (never dropped), no frame out yet — feed the next sample. */
    NEED_MORE_INPUT = 1,
    /** End of stream flushed, no more buffered frames. */
    EOS = 2,
    /** Decode failed; see the session's last-error text. */
    ERROR = 3,
}

/** Sample flags (bit positions in infoOut[5], see MediaDemuxer.idl). */
export const SAMPLE_FLAG_KEYFRAME: int = 1
export const SAMPLE_FLAG_CONFIG_PART: int = 2

/**
 * Parsed track metadata snapshot (read once at open from the scalar
 * MediaDemuxer accessors; immutable afterwards).
 */
export class VideoTrackInfo {
    readonly index: int
    readonly kind: TrackKind
    readonly codec: MediaCodec
    readonly width: int
    readonly height: int
    readonly sampleRate: int
    readonly channels: int
    readonly timescale: long
    readonly durationUs: long

    constructor(
        index: int,
        kind: TrackKind,
        codec: MediaCodec,
        width: int,
        height: int,
        sampleRate: int,
        channels: int,
        timescale: long,
        durationUs: long,
    ) {
        this.index = index
        this.kind = kind
        this.codec = codec
        this.width = width
        this.height = height
        this.sampleRate = sampleRate
        this.channels = channels
        this.timescale = timescale
        this.durationUs = durationUs
    }
}

/**
 * Per-sample metadata read from the readSample info array (int32[8],
 * layout documented in MediaDemuxer.idl).
 */
export class VideoSampleInfo {
    readonly sizeBytes: int
    readonly ptsUs: long
    readonly dtsUs: long
    readonly flags: int

    constructor(sizeBytes: int, ptsUs: long, dtsUs: long, flags: int) {
        this.sizeBytes = sizeBytes
        this.ptsUs = ptsUs
        this.dtsUs = dtsUs
        this.flags = flags
    }

    isKeyframe(): boolean {
        return (this.flags & SAMPLE_FLAG_KEYFRAME) != 0
    }

    /**
     * Read a 32-bit word as an unsigned long. readInt32() sign-extends its
     * result, and OR-ing a sign-extended low word into a long would smear
     * 1-bits over the high half — so assemble from unsigned 16-bit halves.
     */
    private static readUnsigned32(info: DirectBuffer, offset: int): long {
        const lower = (info.readInt16(offset) & 0xFFFF).toLong()
        const upper = (info.readInt16(offset + 2) & 0xFFFF).toLong()
        return lower | (upper << 16)
    }

    /** Decode the info array filled by MediaDemuxer.readSample. */
    static fromInfoArray(info: DirectBuffer): VideoSampleInfo {
        const sizeBytes = info.readInt32(0)
        const ptsUs: long = (VideoSampleInfo.readUnsigned32(info, 8) << 32) | VideoSampleInfo.readUnsigned32(info, 4)
        const dtsUs: long = (VideoSampleInfo.readUnsigned32(info, 16) << 32) | VideoSampleInfo.readUnsigned32(info, 12)
        const flags = info.readInt32(20)
        return new VideoSampleInfo(sizeBytes, ptsUs, dtsUs, flags)
    }
}
