/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * Golden image baselines: platform-keyed paths, masked pixel compare,
 * baseline generation, and failure artifacts.
 *
 * The decode/compare/diff primitives are the framework's (testing/
 * image-diff.ets); qa adds the store layout, mask handling and the
 * artifact conventions on top. Baselines are ONLY written by explicit
 * generation (QA_GOLDEN=generate) — a normal run never mutates them.
 */

import { Bitmap, EncodedImageFormat } from "arktsx.graphics"
import { DirectBuffer, FileStream, ensureDirSync, existsSync, readFileBinarySync } from "arktsx.io"
import { FileMode, OpenFlags } from "arktsx.libc"
import {
    ImageDiffResult,
    SelectorRect,
    decodePNGToBitmap,
    generateDiffImage,
} from "arktsx.ui"

/** Default share of differing pixels tolerated: 0.1 = 10%. */
export const DEFAULT_GOLDEN_THRESHOLD: double = 0.1

export interface GoldenOptions {
    /** Differing-pixel fraction tolerated (0.1 = 10%, default). */
    threshold: double
    /** Rects excluded from the comparison (e.g. a clock or caret region). */
    maskRects: SelectorRect[]
}

export function defaultGoldenOptions(): GoldenOptions {
    return { threshold: DEFAULT_GOLDEN_THRESHOLD, maskRects: [] }
}

/**
 * Baseline store: <goldenDir>/<spec>/<platformKey>/<step>.png, falling back
 * to the unqualified <goldenDir>/<spec>/<step>.png when the platform has no
 * qualified baseline (headless-Linux vs device renders differ — never
 * silently compare against the wrong platform when a qualified one exists).
 */
/**
 * Spec-controlled strings must never escape the golden tree: specs can
 * arrive over the network (qa_run / viewer WS), and a name like "../.."
 * or an absolute goldenDir turns the store into an arbitrary-read/write
 * primitive. Rejects empty, ".", "..", separators, and absolute paths.
 */
function assertSafeSegment(segment: string, what: string): void {
    if (segment.length === 0 || segment === "." || segment === ".." ||
        segment.startsWith("/") || segment.startsWith("\\") ||
        segment.indexOf("/") >= 0 || segment.indexOf("\\") >= 0) {
        throw new Error(`unsafe ${what} '${segment}' in golden path`)
    }
}

/** goldenDir is operator/test-configured and may be an absolute or relative
 *  multi-segment path (tests use /tmp/...) — but never a ".." segment, the
 *  actual traversal vector. Name segments inside it stay strictly validated. */
function assertSafeDir(dir: string, what: string): void {
    if (dir.length === 0 || dir === "..") {
        throw new Error(`unsafe ${what} '${dir}' in golden path`)
    }
    const segments = dir.split("/")
    for (let i: int = 0; i < segments.length; i++) {
        if (segments[i] === "..") {
            throw new Error(`unsafe ${what} '${dir}' in golden path (.. segment)`)
        }
    }
}

export class GoldenStore {
    private readonly goldenDir: string
    private readonly platformKey: string

    constructor(goldenDir: string, platformKey: string) {
        assertSafeDir(goldenDir, "goldenDir")
        if (platformKey.length > 0) {
            assertSafeSegment(platformKey, "platformKey")
        }
        this.goldenDir = goldenDir
        this.platformKey = platformKey
    }

    qualifiedPath(specName: string, stepName: string): string {
        assertSafeSegment(specName, "spec name")
        assertSafeSegment(stepName, "golden name")
        if (this.platformKey.length === 0) {
            return this.unqualifiedPath(specName, stepName)
        }
        return `${this.goldenDir}/${specName}/${this.platformKey}/${stepName}.png`
    }

    unqualifiedPath(specName: string, stepName: string): string {
        assertSafeSegment(specName, "spec name")
        assertSafeSegment(stepName, "golden name")
        return `${this.goldenDir}/${specName}/${stepName}.png`
    }

    /** Existing baseline for the step: qualified first, then unqualified. */
    existingGolden(specName: string, stepName: string): string | undefined {
        const qualified = this.qualifiedPath(specName, stepName)
        if (existsSync(qualified)) {
            return qualified
        }
        const plain = this.unqualifiedPath(specName, stepName)
        if (this.platformKey.length > 0 && existsSync(plain)) {
            return plain
        }
        return undefined
    }

    readGolden(path: string): DirectBuffer | undefined {
        try {
            return readFileBinarySync(path)
        } catch (_) {
            return undefined
        }
    }

    /** Write a baseline (generation only) — creating directories as needed. */
    async saveGolden(specName: string, stepName: string, png: DirectBuffer): Promise<string> {
        const path = this.qualifiedPath(specName, stepName)
        const dirEnd = path.lastIndexOf("/")
        if (dirEnd > 0) {
            ensureDirSync(path.substring(0, dirEnd))
        }
        await savePng(path, png)
        return path
    }
}

function inMasks(masks: SelectorRect[], x: int, y: int): boolean {
    for (let i: int = 0; i < masks.length; i++) {
        const r = masks[i]
        if (x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) {
            return true
        }
    }
    return false
}

/**
 * compareImages with excluded rects: pixels inside any mask are skipped by
 * BOTH the differing-pixel count and the total (a masked region is not
 * pixels that must match — it is pixels that do not exist).
 */
export function compareImagesMasked(
    actual: Bitmap,
    expected: Bitmap,
    maskRects: SelectorRect[]
): ImageDiffResult {
    const w = actual.imageInfo.width
    const h = actual.imageInfo.height
    const ew = expected.imageInfo.width
    const eh = expected.imageInfo.height
    if (w !== ew || h !== eh) {
        return {
            matches: false,
            diffPixelCount: w * h,
            totalPixelCount: w * h,
            diffPercentage: 100.0
        }
    }
    let diffCount: int = 0
    let total: int = 0
    for (let y: int = 0; y < h; y++) {
        for (let x: int = 0; x < w; x++) {
            if (inMasks(maskRects, x, y)) {
                continue
            }
            total++
            if (actual.getColor(x, y) !== expected.getColor(x, y)) {
                diffCount++
            }
        }
    }
    // int/int division truncates in ArkTS — go through a double before
    // the percentage math (`diffCount / total * 100.0` would always
    // yield 0; the framework's compareImages carried that exact bug).
    const ratio: double = diffCount.toDouble()
    return {
        matches: diffCount === 0,
        diffPixelCount: diffCount,
        totalPixelCount: total,
        diffPercentage: total > 0 ? ratio / total * 100.0 : 0.0
    }
}

/** Outcome of one golden check — everything the runner needs to report. */
export interface GoldenCheck {
    matches: boolean
    /** "" on match, else the human reason ("missing golden", "diff ...", ...). */
    reason: string
    /** Baseline actually compared against ("" when none existed). */
    goldenPath: string
    diffPercentage: double
    diffPixelCount: int
    /** Baseline bytes — for the failure artifact; undefined on match/missing. */
    expectedPng: DirectBuffer | undefined
    /** Red-marked diff — for the failure artifact; undefined on match/missing. */
    diffBitmap: Bitmap | undefined
}

/**
 * Compare a captured frame PNG against the stored baseline. Never throws —
 * every failure mode (missing baseline, undecodable file, threshold
 * exceeded) is a GoldenCheck with matches:false and a reason.
 */
export async function checkGolden(
    store: GoldenStore,
    specName: string,
    stepName: string,
    actualPng: DirectBuffer,
    options: GoldenOptions
): Promise<GoldenCheck> {
    const goldenPath = store.existingGolden(specName, stepName)
    if (goldenPath === undefined) {
        const miss: GoldenCheck = {
            matches: false,
            reason: `no golden for '${specName}/${stepName}' under '${store.qualifiedPath(specName, stepName)}' — generate with QA_GOLDEN=generate`,
            goldenPath: "",
            diffPercentage: 100.0,
            diffPixelCount: -1,
            expectedPng: undefined,
            diffBitmap: undefined,
        }
        return miss
    }
    const expectedPng = store.readGolden(goldenPath)
    const actual = decodePNGToBitmap(actualPng)
    if (expectedPng === undefined || actual === undefined) {
        const bad: GoldenCheck = {
            matches: false,
            reason: `golden '${goldenPath}' is missing or not a decodable PNG`,
            goldenPath: goldenPath,
            diffPercentage: 100.0,
            diffPixelCount: -1,
            expectedPng: undefined,
            diffBitmap: undefined,
        }
        return bad
    }
    const expected = decodePNGToBitmap(expectedPng)
    if (expected === undefined) {
        const bad: GoldenCheck = {
            matches: false,
            reason: `golden '${goldenPath}' is not a decodable PNG (decode failed)`,
            goldenPath: goldenPath,
            diffPercentage: 100.0,
            diffPixelCount: -1,
            expectedPng: undefined,
            diffBitmap: undefined,
        }
        return bad
    }
    const stats = compareImagesMasked(actual, expected, options.maskRects)
    // threshold is a fraction (0.1 = 10%) while diffPercentage is 0-100 —
    // compare via pixel counts so the scales cannot silently diverge
    if (stats.matches || stats.diffPixelCount <= options.threshold * stats.totalPixelCount) {
        const ok: GoldenCheck = {
            matches: true,
            reason: "",
            goldenPath: goldenPath,
            diffPercentage: stats.diffPercentage,
            diffPixelCount: stats.diffPixelCount,
            expectedPng: undefined,
            diffBitmap: undefined,
        }
        return ok
    }
    const failed: GoldenCheck = {
        matches: false,
        reason: `diff ${stats.diffPercentage.toFixed(2)}% exceeds threshold ${(options.threshold * 100.0).toFixed(2)}% ` +
            `(${stats.diffPixelCount}/${stats.totalPixelCount} pixels) vs '${goldenPath}'`,
        goldenPath: goldenPath,
        diffPercentage: stats.diffPercentage,
        diffPixelCount: stats.diffPixelCount,
        expectedPng: expectedPng,
        diffBitmap: generateDiffImage(actual, expected),
    }
    return failed
}

/** Paths of the written failure artifacts. */
export interface GoldenArtifacts {
    actualPath: string
    expectedPath: string | undefined
    diffPath: string | undefined
}

/** Write actual/expected/diff images for a failed golden step. */
export async function writeGoldenArtifacts(
    reportDir: string,
    specName: string,
    stepName: string,
    actualPng: DirectBuffer,
    check: GoldenCheck
): Promise<GoldenArtifacts> {
    const dir = `${reportDir}/${specName}`
    ensureDirSync(dir)
    const actualPath = `${dir}/${stepName}_actual.png`
    await savePng(actualPath, actualPng)
    let expectedPath: string | undefined = undefined
    const expectedPng = check.expectedPng
    if (expectedPng !== undefined) {
        expectedPath = `${dir}/${stepName}_expected.png`
        await savePng(expectedPath, expectedPng)
    }
    let diffPath: string | undefined = undefined
    const diffBitmap = check.diffBitmap
    if (diffBitmap !== undefined) {
        const image = diffBitmap.makeImage()
        const data = image.encodeToData(EncodedImageFormat.PNG, 100)
        if (data !== undefined) {
            const buf = new DirectBuffer(data.writableData(), data.size, data)
            try {
                diffPath = `${dir}/${stepName}_diff.png`
                await savePng(diffPath, buf)
            } finally {
                buf.close()
            }
        }
    }
    const artifacts: GoldenArtifacts = {
        actualPath: actualPath,
        expectedPath: expectedPath,
        diffPath: diffPath,
    }
    return artifacts
}

async function savePng(filePath: string, buffer: DirectBuffer): Promise<void> {
    const stream = FileStream.open(filePath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    try {
        let totalWritten: int = 0
        const size = buffer.length()
        while (totalWritten < size) {
            const bytesWritten = await stream.write(buffer, totalWritten, size - totalWritten)
            if (bytesWritten <= 0) {
                throw new Error(`write returned ${bytesWritten} for ${filePath} at offset ${totalWritten}`)
            }
            totalWritten += bytesWritten
        }
    } finally {
        stream.close()
    }
}
