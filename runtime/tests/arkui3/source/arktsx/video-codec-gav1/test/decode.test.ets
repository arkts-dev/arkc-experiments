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
import { readFileBinarySync, readFileSync, writeFileSync, DirectBuffer, Process } from "arktsx.io"
import {
    MediaDemuxer,
    MediaCodec,
    SampleStatus,
    VideoError,
    VideoSampleInfo,
    DecodeStatus,
    DecoderSession,
    createDecoderSession,
} from "arktsx.video"
import { registerGav1Backend } from "arktsx.video-codec-gav1"

// Decode goldens for the libgav1 backend. Fixtures are the same AV1-in-IVF
// files the core demuxer tests use (produced by test/fixtures/generate.sh);
// this package builds after arktsx/video, so a relative path into the sibling
// package works both locally and in CI (same checkout).
const FIXTURE_SMALL = "../video/test/fixtures/av1-64x48.ivf" // 24 frames
const FIXTURE_LARGE = "../video/test/fixtures/av1-320x180.ivf" // 48 frames
// Same encodes, MP4 container (M3 demuxer): decode output must be identical.
const FIXTURE_SMALL_MP4 = "../video/test/fixtures/av1-64x48.mp4"
const FIXTURE_LARGE_MP4 = "../video/test/fixtures/av1-320x180.mp4"
const GOLDENS_PATH = "test/goldens.json"

// Per-sample scratch: the largest fixture sample is a few KiB.
const SAMPLE_CAPACITY = 256 * 1024
const INFO_CAPACITY = 32
const CONFIG_CAPACITY = 4096

// ---------------------------------------------------------------------------
// FNV-1a-64 over output bytes — deterministic across builds and platforms.
// Goldens store the signed-decimal string form of the hash.
// ---------------------------------------------------------------------------
const FNV_OFFSET_BASIS: long = -3750763034362895579 // 0xcbf29ce484222325
const FNV_PRIME: long = 1099511628211 // 0x100000001b3

function fnv1a64(bytes: DirectBuffer, offset: int, length: int): long {
    let h: long = FNV_OFFSET_BASIS
    const end: int = offset + length
    for (let i: int = offset; i < end; i++) {
        h = h ^ (bytes.readInt8(i) & 0xff).toLong()
        h = h * FNV_PRIME
    }
    return h
}

// Known-answer test vectors from the FNV reference suite — proves the long
// arithmetic wraps at 64 bits (a promoting runtime would produce garbage).
export function testFnv1a64Vectors(): void {
    const buf = new DirectBuffer(8)
    try {
        // FNV-1a-64("") == offset basis
        Assert.equal(fnv1a64(buf, 0, 0).toString(), "-3750763034362895579", "fnv of empty string")

        // "a" -> 0xaf63dc4c8601ec8c
        buf.writeInt8(0, 97)
        Assert.equal(fnv1a64(buf, 0, 1).toString(), "-5808556873153909620", "fnv of \"a\"")

        // "foobar" -> 0x85944171f73967e8
        buf.writeInt8(0, 102)
        buf.writeInt8(1, 111)
        buf.writeInt8(2, 111)
        buf.writeInt8(3, 98)
        buf.writeInt8(4, 97)
        buf.writeInt8(5, 114)
        Assert.equal(fnv1a64(buf, 0, 6).toString(), "-8821353812377114648", "fnv of \"foobar\"")
    } finally {
        buf.close()
    }
    console.log("FNV-1a-64 known-answer vectors passed")
}

// ---------------------------------------------------------------------------
// Golden decode walk
// ---------------------------------------------------------------------------

class DecodeWalk {
    frames: int = 0
    width: int = 0
    height: int = 0
    firstHash: string = ""
    midHash: string = ""
    lastHash: string = ""
    firstMeanX10: int = 0
    midMeanX10: int = 0
    lastMeanX10: int = 0
    sawNeedMoreInput: boolean = false
}

// Mean of (R+G+B)/3 over the frame, scaled by 10 to stay integral.
function frameMeanX10(rgba: DirectBuffer, bytes: int): int {
    let sum: int = 0
    for (let i: int = 0; i < bytes; i += 4) {
        sum += (rgba.readInt8(i) & 0xff) + (rgba.readInt8(i + 1) & 0xff) + (rgba.readInt8(i + 2) & 0xff)
    }
    const pixels: int = bytes / 4
    return sum * 10 / (pixels * 3)
}

function recordFrame(walk: DecodeWalk, rgba: DirectBuffer, rgbaBytes: int, midIndex: int): void {
    const hash = fnv1a64(rgba, 0, rgbaBytes).toString()
    const meanX10 = frameMeanX10(rgba, rgbaBytes)
    if (walk.frames === 0) {
        walk.firstHash = hash
        walk.firstMeanX10 = meanX10
    }
    if (walk.frames === midIndex) {
        walk.midHash = hash
        walk.midMeanX10 = meanX10
    }
    walk.lastHash = hash
    walk.lastMeanX10 = meanX10
    walk.frames++
}

// Feed the whole fixture through demuxer -> decoder, then drain.
// singleThread keeps the walk deterministic; the thread-count clamping is
// exercised by the re-decode test.
function decodeFixture(path: string, expectedFrames: int, threadCount: int): DecodeWalk {
    registerGav1Backend() // idempotent

    const data = readFileBinarySync(path)
    Assert.isTrue(data.length() > 32, `fixture ${path} should be non-trivial`)

    const demuxer = MediaDemuxer.create()
    Assert.equal(
        demuxer.open(data.address(), data.length().toLong()),
        VideoError.OK.valueOf(),
        `open(${path}) failed: ${demuxer.getLastError()}`
    )

    const walk = new DecodeWalk()
    walk.width = demuxer.getTrackWidth(0)
    walk.height = demuxer.getTrackHeight(0)
    Assert.isTrue(walk.width > 0 && walk.height > 0, "track dimensions must be known before decode")

    const config = new DirectBuffer(CONFIG_CAPACITY)
    const sample = new DirectBuffer(SAMPLE_CAPACITY)
    const info = new DirectBuffer(INFO_CAPACITY)
    const rgba = new DirectBuffer(walk.width * walk.height * 4)
    try {
        const configLength = demuxer.getTrackConfig(0, config.address(), config.length())
        Assert.isTrue(configLength > 0, "sequence header config must be exposed")

        const session = createDecoderSession(MediaCodec.AV1)
        const code = session.configure(config.address(), configLength, threadCount)
        Assert.equal(code, VideoError.OK.valueOf(), `configure failed: ${session.getLastErrorText()}`)

        const midIndex = expectedFrames / 2
        while (true) {
            const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
            if (status === SampleStatus.EOS.valueOf()) break
            Assert.equal(status, SampleStatus.OK.valueOf(), `readSample failed: ${demuxer.getLastError()}`)
            const si = VideoSampleInfo.fromInfoArray(info)
            const dstat = session.decode(sample.address(), si.sizeBytes, rgba.address(), rgba.length())
            if (dstat === DecodeStatus.FRAME_READY.valueOf()) {
                Assert.equal(session.getWidth(), walk.width, "decoder width must match track")
                Assert.equal(session.getHeight(), walk.height, "decoder height must match track")
                recordFrame(walk, rgba, rgba.length(), midIndex)
            } else {
                Assert.equal(dstat, DecodeStatus.NEED_MORE_INPUT.valueOf(), `decode failed: ${session.getLastErrorText()}`)
                walk.sawNeedMoreInput = true
            }
        }

        // Drain any reorder tail; every subsequent flush must end at EOS.
        while (true) {
            const dstat = session.flush(rgba.address(), rgba.length())
            if (dstat === DecodeStatus.EOS.valueOf()) break
            Assert.equal(dstat, DecodeStatus.FRAME_READY.valueOf(), `flush failed: ${session.getLastErrorText()}`)
            recordFrame(walk, rgba, rgba.length(), midIndex)
        }

        session.close()
    } finally {
        rgba.close()
        info.close()
        sample.close()
        config.close()
        demuxer.close()
    }

    Assert.equal(walk.frames, expectedFrames, `decoded frame count for ${path}: got ${walk.frames}, want ${expectedFrames}`)
    return walk
}

interface Anchor {
    path: string
    frames: int
    // ffmpeg -pix_fmt gray luma mean of the first/mid/last display frame, x10.
    // The converter's RGB mean differs from luma by the limited-range scale
    // (~(Y-16)*1.164), so the tolerance below is generous: anchors exist to
    // catch black or garbage output when goldens are first generated.
    firstY: int
    midY: int
    lastY: int
}

const ANCHORS: Anchor[] = [
    { path: FIXTURE_SMALL, frames: 24, firstY: 649, midY: 645, lastY: 640 },
    { path: FIXTURE_LARGE, frames: 48, firstY: 1220, midY: 1233, lastY: 1234 },
]

const ANCHOR_TOLERANCE_X10 = 150

function nearAnchor(value: int, anchor: int): boolean {
    const d = value - anchor
    return d >= -ANCHOR_TOLERANCE_X10 && d <= ANCHOR_TOLERANCE_X10
}

// ---------------------------------------------------------------------------
// Golden comparison / update
// ---------------------------------------------------------------------------

function goldenEntryText(path: string, walk: DecodeWalk): string {
    return [
        `    "${path}": {`,
        `      "frames": ${walk.frames}, "width": ${walk.width}, "height": ${walk.height},`,
        `      "first": { "hash": "${walk.firstHash}", "meanX10": ${walk.firstMeanX10} },`,
        `      "mid": { "hash": "${walk.midHash}", "meanX10": ${walk.midMeanX10} },`,
        `      "last": { "hash": "${walk.lastHash}", "meanX10": ${walk.lastMeanX10} }`,
        `    }`,
    ].join("\n")
}

function goldenNumber(entry: jsonx.JsonElement, key: string, what: string): int {
    const v = entry.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        Assert.isTrue(false, `${what}: '${key}' missing in goldens.json`)
        return -1
    }
    return Double.toInt(v.asDouble())
}

function goldenString(entry: jsonx.JsonElement, key: string, what: string): string {
    const v = entry.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonString) {
        Assert.isTrue(false, `${what}: '${key}' missing in goldens.json`)
        return ""
    }
    return v.asString()
}

function compareGolden(path: string, walk: DecodeWalk, entry: jsonx.JsonElement): void {
    Assert.equal(goldenNumber(entry, "frames", path), walk.frames, `${path}: frame count changed`)
    Assert.equal(goldenNumber(entry, "width", path), walk.width, `${path}: width changed`)
    Assert.equal(goldenNumber(entry, "height", path), walk.height, `${path}: height changed`)

    for (const slot of ["first", "mid", "last"]) {
        const actual = slot === "first" ? walk.firstHash : slot === "mid" ? walk.midHash : walk.lastHash
        const frameEntry = entry.tryGetElement(slot)
        if (frameEntry === undefined) {
            Assert.isTrue(false, `${path}: '${slot}' entry missing in goldens.json`)
            continue
        }
        Assert.equal(actual, goldenString(frameEntry, "hash", `${path}/${slot}`), `${path}: ${slot} frame hash changed`)
    }
}

export function testAv1DecodeGoldens(): void {
    const updateEnv: string = Process.current().getEnv("VIDEO_UPDATE_GOLDENS")
    const update = updateEnv === "1"
    const updated: string[] = []

    for (const anchor of ANCHORS) {
        const walk = decodeFixture(anchor.path, anchor.frames, 1)

        // Independent correctness anchors (ffmpeg luma means).
        Assert.isTrue(nearAnchor(walk.firstMeanX10, anchor.firstY),
            `${anchor.path}: first frame mean ${walk.firstMeanX10} far from luma anchor ${anchor.firstY}`)
        Assert.isTrue(nearAnchor(walk.midMeanX10, anchor.midY),
            `${anchor.path}: mid frame mean ${walk.midMeanX10} far from luma anchor ${anchor.midY}`)
        Assert.isTrue(nearAnchor(walk.lastMeanX10, anchor.lastY),
            `${anchor.path}: last frame mean ${walk.lastMeanX10} far from luma anchor ${anchor.lastY}`)

        if (update) {
            updated.push(goldenEntryText(anchor.path, walk))
            continue
        }

        const goldensText: string = readFileSync(GOLDENS_PATH)
        const root = JSON.parseJsonElement(goldensText)
        const fixtures = root.tryGetElement("fixtures")
        if (fixtures === undefined || fixtures.jsonType !== jsonx.JsonType.JsonObject) {
            Assert.isTrue(false, "goldens.json must contain a fixtures object")
            continue
        }
        const entry = fixtures.tryGetElement(anchor.path)
        if (entry === undefined) {
            Assert.isTrue(false,
                `goldens.json has no entry for ${anchor.path} (run with VIDEO_UPDATE_GOLDENS=1)`)
            continue
        }
        compareGolden(anchor.path, walk, entry)
    }

    if (update) {
        const text = `{\n  "fixtures": {\n${updated.join(",\n")}\n  }\n}\n`
        writeFileSync(GOLDENS_PATH, text)
        console.log(`goldens updated: ${GOLDENS_PATH}`)
    }
    console.log("AV1 decode golden test passed")
}

// ---------------------------------------------------------------------------
// Cross-container: the same encode, demuxed from MP4, must decode to
// bit-identical frames (MP4 samples lack the IVF's temporal-delimiter OBUs,
// which are decoder no-ops; the av1C config matches the IVF sequence header).
// ---------------------------------------------------------------------------

interface CrossPair {
    ivf: string
    mp4: string
    frames: int
}

export function testAv1Mp4MatchesIvf(): void {
    const pairs: CrossPair[] = [
        { ivf: FIXTURE_SMALL, mp4: FIXTURE_SMALL_MP4, frames: 24 },
        { ivf: FIXTURE_LARGE, mp4: FIXTURE_LARGE_MP4, frames: 48 },
    ]
    for (const pair of pairs) {
        const ivf = decodeFixture(pair.ivf, pair.frames, 1)
        const mp4 = decodeFixture(pair.mp4, pair.frames, 1)
        Assert.equal(mp4.frames, ivf.frames, `${pair.mp4}: frame count differs from IVF`)
        Assert.equal(mp4.width, ivf.width, `${pair.mp4}: width differs from IVF`)
        Assert.equal(mp4.height, ivf.height, `${pair.mp4}: height differs from IVF`)
        Assert.equal(mp4.firstHash, ivf.firstHash, `${pair.mp4}: first frame hash differs from IVF`)
        Assert.equal(mp4.midHash, ivf.midHash, `${pair.mp4}: mid frame hash differs from IVF`)
        Assert.equal(mp4.lastHash, ivf.lastHash, `${pair.mp4}: last frame hash differs from IVF`)
        Assert.equal(mp4.firstMeanX10, ivf.firstMeanX10, `${pair.mp4}: first frame mean differs from IVF`)
        Assert.equal(mp4.midMeanX10, ivf.midMeanX10, `${pair.mp4}: mid frame mean differs from IVF`)
        Assert.equal(mp4.lastMeanX10, ivf.lastMeanX10, `${pair.mp4}: last frame mean differs from IVF`)
    }
    console.log("AV1 MP4/IVF cross-container decode test passed")
}

// ---------------------------------------------------------------------------
// Seek-shaped behavior: flushToIdle() + keyframe re-decode is idempotent
// ---------------------------------------------------------------------------

export function testAv1ReDecodeAfterIdle(): void {
    registerGav1Backend()

    const data = readFileBinarySync(FIXTURE_SMALL)
    const demuxer = MediaDemuxer.create()
    Assert.equal(demuxer.open(data.address(), data.length().toLong()), VideoError.OK.valueOf(), "open failed")

    const width = demuxer.getTrackWidth(0)
    const height = demuxer.getTrackHeight(0)
    const config = new DirectBuffer(CONFIG_CAPACITY)
    const sample = new DirectBuffer(SAMPLE_CAPACITY)
    const stash = new DirectBuffer(SAMPLE_CAPACITY)
    const info = new DirectBuffer(INFO_CAPACITY)
    const rgba = new DirectBuffer(width * height * 4)
    try {
        const configLength = demuxer.getTrackConfig(0, config.address(), config.length())
        const session = createDecoderSession(MediaCodec.AV1)
        // threadCount 0 exercises the automatic clamping path.
        Assert.equal(session.configure(config.address(), configLength, 0), VideoError.OK.valueOf(), "configure failed")

        // Decode the first (key)frame and keep its bytes + hash.
        Assert.equal(demuxer.readSample(0, sample.address(), sample.length(), info.address()), SampleStatus.OK.valueOf(), "readSample")
        const si = VideoSampleInfo.fromInfoArray(info)
        stash.copyFrom(sample, 0, 0, si.sizeBytes)
        Assert.equal(session.decode(stash.address(), si.sizeBytes, rgba.address(), rgba.length()),
            DecodeStatus.FRAME_READY.valueOf(), "first decode should produce a frame")
        const hashBefore = fnv1a64(rgba, 0, rgba.length()).toString()

        // "Seek": drop decoder state, then decode the same keyframe again.
        session.flushToIdle()
        Assert.equal(session.decode(stash.address(), si.sizeBytes, rgba.address(), rgba.length()),
            DecodeStatus.FRAME_READY.valueOf(), "re-decode after flushToIdle should produce a frame")
        const hashAfter = fnv1a64(rgba, 0, rgba.length()).toString()
        Assert.equal(hashAfter, hashBefore, "re-decoded keyframe must be bit-identical")

        // A stale drain after new input must not report frames.
        session.flushToIdle()
        Assert.equal(session.flush(rgba.address(), rgba.length()), DecodeStatus.EOS.valueOf(),
            "flush on an idle decoder must report EOS")

        session.close()
    } finally {
        rgba.close()
        info.close()
        stash.close()
        sample.close()
        config.close()
        demuxer.close()
    }
    console.log("AV1 flushToIdle + keyframe re-decode test passed")
}

// ---------------------------------------------------------------------------
// Error paths
// ---------------------------------------------------------------------------

export function testAv1DecodeErrorPaths(): void {
    registerGav1Backend()

    const rgba = new DirectBuffer(16)
    try {
        const session = createDecoderSession(MediaCodec.AV1)
        try {
            // decode() before configure() is a named error, never a crash.
            const scratch = new DirectBuffer(8)
            try {
                scratch.writeInt8(0, 0)
                Assert.equal(session.decode(scratch.address(), 1, rgba.address(), rgba.length()),
                    DecodeStatus.ERROR.valueOf(), "decode before configure must fail")
                Assert.isTrue(session.getLastErrorText().length > 0, "error text must explain the failure")
            } finally {
                scratch.close()
            }
        } finally {
            session.close()
        }
    } finally {
        rgba.close()
    }
    console.log("AV1 decode error-path test passed")
}

export function main(): void {
    testFnv1a64Vectors()
    testAv1DecodeGoldens()
    testAv1Mp4MatchesIvf()
    testAv1ReDecodeAfterIdle()
    testAv1DecodeErrorPaths()
}
