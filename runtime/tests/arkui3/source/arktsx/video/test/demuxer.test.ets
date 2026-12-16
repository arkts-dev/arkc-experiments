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

import { Assert } from "@koalaui/harness"
import { readFileBinarySync, DirectBuffer } from "arktsx.io"
import { MediaDemuxer } from "arktsx.video"
import {
    MediaCodec,
    SampleStatus,
    TrackKind,
    VideoError,
    VideoSampleInfo,
    toTrackKind,
    toMediaCodec,
} from "arktsx.video"

// Fixtures are AV1 files produced by test/fixtures/generate.sh
// (ffmpeg's libaom encoder, Apache-2.0). Each signal is encoded once and
// stream-copied into both containers, so IVF and MP4 carry identical
// elementary streams. 64x48: 24 frames @ 12 fps, GOP 12. The frag fixture is
// deliberately fragmented (moof) for the UNSUPPORTED_CONTAINER path.
const FIXTURE_SMALL = "test/fixtures/av1-64x48.ivf"
const FIXTURE_LARGE = "test/fixtures/av1-320x180.ivf"
const FIXTURE_SMALL_MP4 = "test/fixtures/av1-64x48.mp4"
const FIXTURE_LARGE_MP4 = "test/fixtures/av1-320x180.mp4"
const FIXTURE_FRAG_MP4 = "test/fixtures/av1-frag-64x48.mp4"
const FIXTURE_MP3_MP4 = "test/fixtures/av1-mp3-testsrc.mp4"
const FIXTURE_PCM_MP4 = "test/fixtures/av1-pcm-64x48.mp4"

// Per-sample scratch: 1 KiB comfortably covers 64x48 AV1 frames.
const SAMPLE_CAPACITY = 64 * 1024

function openFixture(path: string): MediaDemuxer {
    const data = readFileBinarySync(path)
    Assert.isTrue(data.length() > 32, `fixture ${path} should be non-trivial`)
    const demuxer = MediaDemuxer.create()
    const code = demuxer.open(data.address(), data.length().toLong())
    Assert.equal(code, VideoError.OK.valueOf(), `open(${path}) failed: ${demuxer.getLastError()}`)
    return demuxer
}

function readAllSamples(demuxer: MediaDemuxer): VideoSampleInfo[] {
    const sample = new DirectBuffer(SAMPLE_CAPACITY)
    const info = new DirectBuffer(32)
    const samples: VideoSampleInfo[] = []
    try {
        while (true) {
            const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
            if (status === SampleStatus.EOS.valueOf()) break
            Assert.equal(status, SampleStatus.OK.valueOf(), `readSample failed: ${demuxer.getLastError()}`)
            samples.push(VideoSampleInfo.fromInfoArray(info))
        }
    } finally {
        sample.close()
        info.close()
    }
    return samples
}

export function testDemuxerOpenIvf(): void {
    const demuxer = openFixture(FIXTURE_SMALL)
    try {
        Assert.equal(demuxer.getContainerName(), "ivf", "container should be ivf")
        Assert.equal(demuxer.getTrackCount(), 1, "IVF exposes one track")
        Assert.equal(toTrackKind(demuxer.getTrackKind(0)), TrackKind.VIDEO, "track 0 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(0)), MediaCodec.AV1, "track 0 codec")
        Assert.equal(demuxer.getTrackWidth(0), 64, "width")
        Assert.equal(demuxer.getTrackHeight(0), 48, "height")
        Assert.equal(demuxer.getTrackTimescale(0), 12, "timescale = rate ticks/s")
        Assert.equal(demuxer.getTrackDurationUs(0), 2000000, "24 frames @ 12 fps = 2s")
        // Out-of-range accessors degrade to sentinels, never crash.
        Assert.equal(demuxer.getTrackKind(5), -1, "bad track index -> -1")
    } finally {
        demuxer.close()
    }
    console.log("IVF open/track-info test passed")
}

export function testDemuxerSequenceHeaderConfig(): void {
    const demuxer = openFixture(FIXTURE_SMALL)
    try {
        const config = new DirectBuffer(4096)
        try {
            const size = demuxer.getTrackConfig(0, config.address(), config.length())
            Assert.isTrue(size > 0, "sequence header should be exposed as track config")
            // First OBU header byte: type bits (>>3)&0xF == 1 (OBU_SEQUENCE_HEADER)
            const obuHeader = config.readInt8(0)
            Assert.equal((obuHeader >> 3) & 0xF, 1, "config must start with a sequence-header OBU")
        } finally {
            config.close()
        }
    } finally {
        demuxer.close()
    }
    console.log("IVF sequence-header config test passed")
}

export function testDemuxerSampleWalk(): void {
    const demuxer = openFixture(FIXTURE_LARGE)
    try {
        const samples = readAllSamples(demuxer)
        // 320x180 @ 24 fps for 2s
        Assert.equal(samples.length, 48, "expected 48 samples")
        let lastPts: long = 0
        let keyframes = 0
        for (const s of samples) {
            Assert.isTrue(s.sizeBytes > 0, "sample size must be positive")
            Assert.isTrue(s.ptsUs >= lastPts, "pts must be non-decreasing")
            Assert.equal(s.dtsUs, s.ptsUs, "IVF has no reordering (dts == pts)")
            if (s.isKeyframe()) keyframes++
            lastPts = s.ptsUs
        }
        Assert.isTrue(keyframes > 1, `GOP 24 over 48 frames -> >1 keyframe (got ${keyframes})`)
        Assert.isTrue(keyframes <= 3, `unexpectedly many keyframes (got ${keyframes})`)
        Assert.isTrue(samples[0].isKeyframe(), "first sample must be a keyframe")
        // Reaching EOS again keeps reporting EOS.
        const sample = new DirectBuffer(SAMPLE_CAPACITY)
        const info = new DirectBuffer(32)
        try {
            Assert.equal(
                demuxer.readSample(0, sample.address(), sample.length(), info.address()),
                SampleStatus.EOS.valueOf(), "post-EOS read must stay EOS")
        } finally {
            sample.close()
            info.close()
        }
    } finally {
        demuxer.close()
    }
    console.log("IVF sample walk test passed")
}

export function testDemuxerSeek(): void {
    const demuxer = openFixture(FIXTURE_LARGE)
    try {
        // Seek past the midpoint keyframe (frame 24 of 48): must land on a
        // keyframe with pts <= target, then the next sample must be one.
        const target: long = 1200000 // 1.2s
        const landed = demuxer.seekTrack(0, target)
        Assert.isTrue(landed <= target, `seek must not land past the target (${landed} > ${target})`)
        const sample = new DirectBuffer(SAMPLE_CAPACITY)
        const info = new DirectBuffer(32)
        try {
            const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
            Assert.equal(status, SampleStatus.OK.valueOf(), "read after seek")
            const first = VideoSampleInfo.fromInfoArray(info)
            Assert.equal(first.ptsUs, landed, "post-seek sample pts == landed pts")
            Assert.isTrue(first.isKeyframe(), "post-seek sample must be a keyframe")
        } finally {
            sample.close()
            info.close()
        }

        // Seek to zero rewinds to frame 0.
        const zero: long = 0
        Assert.equal(demuxer.seekTrack(0, zero), zero, "seek(0) lands at 0")

        // Seek far past the end clamps to the last keyframe <= target.
        const far: long = 60000000
        const clamped = demuxer.seekTrack(0, far)
        Assert.isTrue(clamped <= 2000000, `far seek clamps within duration (got ${clamped})`)
    } finally {
        demuxer.close()
    }
    console.log("IVF seek test passed")
}

export function testDemuxerResetTrack(): void {
    const demuxer = openFixture(FIXTURE_SMALL)
    try {
        const first = readAllSamples(demuxer)
        Assert.equal(demuxer.resetTrack(0), VideoError.OK.valueOf(), "resetTrack")
        const again = readAllSamples(demuxer)
        Assert.equal(again.length, first.length, "same sample count after reset")
        Assert.equal(again[0].ptsUs, first[0].ptsUs, "restarts at frame 0")
    } finally {
        demuxer.close()
    }
    console.log("IVF reset track test passed")
}

export function testDemuxerTruncated(): void {
    const data = readFileBinarySync(FIXTURE_SMALL)
    try {
        // Chop the last frame's tail: open still succeeds (header is intact),
        // but walking into the final frame must report TRUNCATED.
        const cut = data.length() - 5
        const truncated = new DirectBuffer(cut)
        try {
            truncated.copyFrom(data, 0, 0, cut)
            const demuxer = MediaDemuxer.create()
            Assert.equal(demuxer.open(truncated.address(), truncated.length().toLong()), VideoError.OK.valueOf(),
                "open succeeds on a header-complete file")
            const sample = new DirectBuffer(SAMPLE_CAPACITY)
            const info = new DirectBuffer(32)
            try {
                let sawTruncation = false
                while (true) {
                    const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
                    if (status === SampleStatus.EOS.valueOf()) break
                    if (status === SampleStatus.ERROR.valueOf()) {
                        Assert.isTrue(demuxer.getLastError().includes("TRUNCATED"),
                            `expected TRUNCATED, got: ${demuxer.getLastError()}`)
                        sawTruncation = true
                        break
                    }
                }
                Assert.isTrue(sawTruncation, "truncated file must surface TRUNCATED")
            } finally {
                sample.close()
                info.close()
            }
            demuxer.close()
        } finally {
            truncated.close()
        }
    } finally {
        data.close()
    }
    console.log("IVF truncation test passed")
}

export function testDemuxerBadContainer(): void {
    const garbage = new DirectBuffer(64)
    try {
        for (let i: int = 0; i < garbage.length(); i++) {
            garbage.writeInt8(i, (i * 7 + 1) & 0xFF)
        }
        const demuxer = MediaDemuxer.create()
        Assert.equal(demuxer.open(garbage.address(), garbage.length()),
            VideoError.UNSUPPORTED_CONTAINER.valueOf(), "garbage input")
        Assert.equal(demuxer.getTrackCount(), 0, "no tracks after failed open")
        Assert.isTrue(demuxer.getLastError().includes("UNSUPPORTED_CONTAINER"), "error text names the state")
        demuxer.close()
    } finally {
        garbage.close()
    }
    console.log("bad-container test passed")
}

export function testDemuxerBufferTooSmall(): void {
    const demuxer = openFixture(FIXTURE_SMALL)
    try {
        const tiny = new DirectBuffer(4)
        const info = new DirectBuffer(32)
        try {
            const status = demuxer.readSample(0, tiny.address(), tiny.length(), info.address())
            // Capacity failures are a status, not error text: the sample is
            // not consumed and the same sample reads out after growing.
            Assert.equal(status, SampleStatus.BUFFER_TOO_SMALL.valueOf(), "tiny buffer must report BUFFER_TOO_SMALL")
            const grown = new DirectBuffer(1024 * 1024)
            const retryStatus = demuxer.readSample(0, grown.address(), grown.length(), info.address())
            Assert.equal(retryStatus, SampleStatus.OK.valueOf(), "retry with a grown buffer must succeed")
            grown.close()
        } finally {
            tiny.close()
            info.close()
        }
    } finally {
        demuxer.close()
    }
    console.log("IVF buffer-too-small test passed")
}

// ---------------------------------------------------------------------------
// MP4/ISOBMFF (M3)
// ---------------------------------------------------------------------------

export function testDemuxerOpenMp4(): void {
    const demuxer = openFixture(FIXTURE_LARGE_MP4)
    try {
        Assert.equal(demuxer.getContainerName(), "mp4", "container should be mp4")
        Assert.equal(demuxer.getTrackCount(), 1, "MP4 exposes one track")
        Assert.equal(toTrackKind(demuxer.getTrackKind(0)), TrackKind.VIDEO, "track 0 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(0)), MediaCodec.AV1, "track 0 codec")
        // Dimensions come from tkhd (v1 in these files; both versions parsed).
        Assert.equal(demuxer.getTrackWidth(0), 320, "width")
        Assert.equal(demuxer.getTrackHeight(0), 180, "height")
        Assert.isTrue(demuxer.getTrackTimescale(0) > 0, "timescale must be positive")
        const duration = demuxer.getTrackDurationUs(0)
        Assert.isTrue(duration >= 1900000 && duration <= 2000000,
            `48 frames @ 24 fps ~ 2s (got ${duration})`)
    } finally {
        demuxer.close()
    }
    console.log("MP4 open/track-info test passed")
}

export function testDemuxerMp4ConfigMatchesIvf(): void {
    // The MP4 av1C configOBUs must equal the IVF in-band sequence header:
    // same encode, two containers.
    const ivf = openFixture(FIXTURE_SMALL)
    const mp4 = openFixture(FIXTURE_SMALL_MP4)
    try {
        const ivfConfig = new DirectBuffer(4096)
        const mp4Config = new DirectBuffer(4096)
        try {
            const ivfSize = ivf.getTrackConfig(0, ivfConfig.address(), ivfConfig.length())
            const mp4Size = mp4.getTrackConfig(0, mp4Config.address(), mp4Config.length())
            Assert.isTrue(ivfSize > 0, "IVF config present")
            Assert.isTrue(mp4Size > 0, "MP4 config present")
            Assert.equal(mp4Size, ivfSize, "av1C configOBUs length == IVF sequence header length")
            let bytesMatch = true
            for (let i: int = 0; i < mp4Size; i++) {
                if (mp4Config.readInt8(i) !== ivfConfig.readInt8(i)) {
                    bytesMatch = false
                    break
                }
            }
            Assert.isTrue(bytesMatch, "av1C configOBUs bytes == IVF sequence header bytes")
            // First OBU header byte: type bits (>>3)&0xF == 1 (OBU_SEQUENCE_HEADER)
            const obuHeader = mp4Config.readInt8(0)
            Assert.equal((obuHeader >> 3) & 0xF, 1, "config must start with a sequence-header OBU")
        } finally {
            ivfConfig.close()
            mp4Config.close()
        }
    } finally {
        ivf.close()
        mp4.close()
    }
    console.log("MP4 config == IVF sequence header test passed")
}

export function testDemuxerMp4MatchesIvfSamples(): void {
    // Lockstep walk of the same encode in both containers: sample counts,
    // bytes, keyframe flags and timestamps must agree.
    const ivf = openFixture(FIXTURE_LARGE)
    const mp4 = openFixture(FIXTURE_LARGE_MP4)
    const ivfSample = new DirectBuffer(SAMPLE_CAPACITY)
    const mp4Sample = new DirectBuffer(SAMPLE_CAPACITY)
    const ivfInfo = new DirectBuffer(32)
    const mp4InfoBuf = new DirectBuffer(32)
    try {
        let count = 0
        while (true) {
            const ivfStatus = ivf.readSample(0, ivfSample.address(), ivfSample.length(), ivfInfo.address())
            const mp4Status = mp4.readSample(0, mp4Sample.address(), mp4Sample.length(), mp4InfoBuf.address())
            Assert.equal(mp4Status, ivfStatus, `statuses diverge at sample ${count}`)
            if (ivfStatus === SampleStatus.EOS.valueOf()) break
            const a = VideoSampleInfo.fromInfoArray(ivfInfo)
            const b = VideoSampleInfo.fromInfoArray(mp4InfoBuf)
            // AV1-in-MP4 samples omit the leading temporal-delimiter OBU that
            // IVF frames carry (AV1-in-ISOBMFF keeps TDs out of mdat; they
            // are decoder no-ops). Skip it before comparing bytes.
            let ivfOffset: int = 0
            if (a.sizeBytes >= 2) {
                const hdr = ivfSample.readInt8(0)
                if (((hdr >> 3) & 0xF) === 2 && (hdr & 0x02) !== 0 && ivfSample.readInt8(1) === 0) {
                    ivfOffset = 2
                }
            }
            Assert.equal(b.sizeBytes, a.sizeBytes - ivfOffset,
                `sample ${count} size mismatch (MP4 vs IVF minus temporal delimiter)`)
            let bytesMatch = true
            for (let i: int = 0; i < b.sizeBytes; i++) {
                if (mp4Sample.readInt8(i) !== ivfSample.readInt8(ivfOffset + i)) {
                    bytesMatch = false
                    break
                }
            }
            Assert.isTrue(bytesMatch, `sample ${count} bytes differ between containers`)
            Assert.equal(b.isKeyframe(), a.isKeyframe(), `sample ${count} keyframe flag mismatch`)
            // Timestamps agree within 1 ms (container timescales differ).
            const ptsDiff = b.ptsUs > a.ptsUs ? b.ptsUs - a.ptsUs : a.ptsUs - b.ptsUs
            Assert.isTrue(ptsDiff <= 1000, `sample ${count} pts differ by ${ptsDiff}us`)
            Assert.isTrue(b.dtsUs <= b.ptsUs, "MP4 dts must not exceed pts")
            count++
        }
        Assert.equal(count, 48, "expected 48 samples in both containers")
    } finally {
        ivfSample.close()
        mp4Sample.close()
        ivfInfo.close()
        mp4InfoBuf.close()
        ivf.close()
        mp4.close()
    }
    console.log("MP4/IVF lockstep sample walk test passed")
}

export function testDemuxerMp4Seek(): void {
    const demuxer = openFixture(FIXTURE_LARGE_MP4)
    try {
        // GOP 24 over 48 frames: a 1.2s target must land on the frame-24
        // keyframe (1.0s) and read back a keyframe at exactly the landed pts.
        const target: long = 1200000
        const landed = demuxer.seekTrack(0, target)
        Assert.isTrue(landed <= target, `seek must not land past the target (${landed} > ${target})`)
        const sample = new DirectBuffer(SAMPLE_CAPACITY)
        const info = new DirectBuffer(32)
        try {
            const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
            Assert.equal(status, SampleStatus.OK.valueOf(), "read after seek")
            const first = VideoSampleInfo.fromInfoArray(info)
            Assert.equal(first.ptsUs, landed, "post-seek sample pts == landed pts")
            Assert.isTrue(first.isKeyframe(), "post-seek sample must be a keyframe")
        } finally {
            sample.close()
            info.close()
        }

        const zero: long = 0
        Assert.equal(demuxer.seekTrack(0, zero), zero, "seek(0) lands at 0")

        const far: long = 60000000
        const clamped = demuxer.seekTrack(0, far)
        Assert.isTrue(clamped <= 2000000, `far seek clamps within duration (got ${clamped})`)
    } finally {
        demuxer.close()
    }
    console.log("MP4 seek test passed")
}

export function testDemuxerMp4Truncated(): void {
    const data = readFileBinarySync(FIXTURE_SMALL_MP4)
    try {
        // moov is the last box: cutting the tail truncates it, and open
        // itself must fail with TRUNCATED (unlike IVF, whose header-first
        // layout survives tail cuts).
        const cut = data.length() - 5
        const truncated = new DirectBuffer(cut)
        try {
            truncated.copyFrom(data, 0, 0, cut)
            const demuxer = MediaDemuxer.create()
            Assert.equal(demuxer.open(truncated.address(), truncated.length().toLong()),
                VideoError.TRUNCATED.valueOf(), "open must fail on a truncated moov")
            Assert.isTrue(demuxer.getLastError().includes("TRUNCATED"),
                `expected TRUNCATED, got: ${demuxer.getLastError()}`)
            Assert.equal(demuxer.getTrackCount(), 0, "no tracks after failed open")
            demuxer.close()
        } finally {
            truncated.close()
        }
    } finally {
        data.close()
    }
    console.log("MP4 truncation test passed")
}

export function testDemuxerMp4FragmentedRejected(): void {
    const data = readFileBinarySync(FIXTURE_FRAG_MP4)
    try {
        const demuxer = MediaDemuxer.create()
        Assert.equal(demuxer.open(data.address(), data.length().toLong()),
            VideoError.UNSUPPORTED_CONTAINER.valueOf(), "fragmented MP4 must be rejected")
        Assert.isTrue(demuxer.getLastError().includes("fragmented"),
            `error must name fragmentation, got: ${demuxer.getLastError()}`)
        demuxer.close()
    } finally {
        data.close()
    }
    console.log("MP4 fragmented-rejection test passed")
}

// ---------------------------------------------------------------------------
// M5: audio tracks (mp4a MP3 + ipcm PCM)
// ---------------------------------------------------------------------------

function readAllSamplesOnTrack(demuxer: MediaDemuxer, track: int): VideoSampleInfo[] {
    const sample = new DirectBuffer(SAMPLE_CAPACITY)
    const info = new DirectBuffer(32)
    const samples: VideoSampleInfo[] = []
    try {
        while (true) {
            const status = demuxer.readSample(track, sample.address(), sample.length(), info.address())
            if (status === SampleStatus.EOS.valueOf()) break
            Assert.equal(status, SampleStatus.OK.valueOf(), `readSample(track ${track}) failed: ${demuxer.getLastError()}`)
            samples.push(VideoSampleInfo.fromInfoArray(info))
        }
    } finally {
        sample.close()
        info.close()
    }
    return samples
}

function assertAudioSamplesAllSync(demuxer: MediaDemuxer, track: int): void {
    const samples = readAllSamplesOnTrack(demuxer, track)
    Assert.isTrue(samples.length > 0, "audio track must have samples")
    let lastPts: long = -1
    for (const s of samples) {
        Assert.isTrue(s.sizeBytes > 0, "audio sample size must be positive")
        Assert.isTrue(s.ptsUs >= lastPts, "audio pts must be non-decreasing")
        Assert.isTrue(s.isKeyframe(), "audio samples are all sync points (no stss)")
        lastPts = s.ptsUs
    }
    Assert.isTrue(lastPts > 0, "audio track must span a non-zero duration")
}

export function testDemuxerMp4Mp3AudioTrack(): void {
    const demuxer = openFixture(FIXTURE_MP3_MP4)
    try {
        Assert.equal(demuxer.getTrackCount(), 2, "AV1+MP3 MP4 exposes two tracks")
        Assert.equal(toTrackKind(demuxer.getTrackKind(0)), TrackKind.VIDEO, "track 0 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(0)), MediaCodec.AV1, "track 0 codec")
        Assert.equal(toTrackKind(demuxer.getTrackKind(1)), TrackKind.AUDIO, "track 1 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(1)), MediaCodec.MP3, "track 1 codec")
        Assert.equal(demuxer.getTrackChannels(1), 1, "MP3 channel count")
        Assert.equal(demuxer.getTrackSampleRate(1), 44100, "MP3 sample rate")
        // MP3 needs no codec config: the demuxer exposes none (esds OTI is the
        // only codec signal, and the decoder re-reads the MP3 frame header).
        const config = new DirectBuffer(4096)
        try {
            Assert.equal(demuxer.getTrackConfig(1, config.address(), config.length()), 0,
                "MP3 track has no codec config")
        } finally {
            config.close()
        }
        assertAudioSamplesAllSync(demuxer, 1)
    } finally {
        demuxer.close()
    }
    console.log("MP4 MP3 audio-track test passed")
}

export function testDemuxerMp4PcmAudioTrack(): void {
    const demuxer = openFixture(FIXTURE_PCM_MP4)
    try {
        Assert.equal(demuxer.getTrackCount(), 2, "AV1+PCM MP4 exposes two tracks")
        Assert.equal(toTrackKind(demuxer.getTrackKind(0)), TrackKind.VIDEO, "track 0 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(0)), MediaCodec.AV1, "track 0 codec")
        Assert.equal(toTrackKind(demuxer.getTrackKind(1)), TrackKind.AUDIO, "track 1 kind")
        Assert.equal(toMediaCodec(demuxer.getTrackCodec(1)), MediaCodec.PCM_S16LE,
            "ipcm/pcmC (s16le) must map to PCM_S16LE")
        Assert.equal(demuxer.getTrackChannels(1), 1, "PCM channel count")
        Assert.equal(demuxer.getTrackSampleRate(1), 44100, "PCM sample rate")
        assertAudioSamplesAllSync(demuxer, 1)
    } finally {
        demuxer.close()
    }
    console.log("MP4 PCM audio-track test passed")
}

export function main(): void {
    testDemuxerOpenIvf()
    testDemuxerSequenceHeaderConfig()
    testDemuxerSampleWalk()
    testDemuxerSeek()
    testDemuxerResetTrack()
    testDemuxerTruncated()
    testDemuxerBadContainer()
    testDemuxerBufferTooSmall()
    testDemuxerOpenMp4()
    testDemuxerMp4ConfigMatchesIvf()
    testDemuxerMp4MatchesIvfSamples()
    testDemuxerMp4Seek()
    testDemuxerMp4Truncated()
    testDemuxerMp4FragmentedRejected()
    testDemuxerMp4Mp3AudioTrack()
    testDemuxerMp4PcmAudioTrack()
}
