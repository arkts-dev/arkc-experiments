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

import { Assert, Async } from "@koalaui/harness"
import {
    Bitmap,
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    ColorType,
    EncodedImageFormat,
    ImageInfo,
    IRect,
} from "arktsx.graphics"
import { FileMode, OpenFlags } from "arktsx.libc"
import { DirectBuffer, FileStream, ensureDirSync, readFileSync, writeFileSync } from "arktsx.io"
import { WaitOutcome } from "../lib/wait"
import {
    GoldenStore,
    SelectorRect,
    SpecResult,
    SpecStepResult,
    WaitRecord,
    checkGolden,
    compareImagesMasked,
    defaultGoldenOptions,
    waitStats,
    writeJUnitXml,
} from "arktsx.qa"

const WHITE: int = 0xFFFFFFFF.toInt()
const RED: int = 0xFFFF0000.toInt()

function solidBitmap(width: int, height: int, color: int): Bitmap {
    const info = ImageInfo.create(
        ColorInfo.create(ColorType.RGBA_8888, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()),
        width, height)
    const bitmap = Bitmap.make()
    bitmap.allocPixelsRowBytes(info, width * 4)
    bitmap.eraseColor(color)
    return bitmap
}

function paint(bitmap: Bitmap, x: int, y: int, color: int): void {
    bitmap.erase(color, new IRect(x, y, x + 1, y + 1))
}

function pngOf(bitmap: Bitmap): DirectBuffer {
    const image = bitmap.makeImage()
    const data = image.encodeToData(EncodedImageFormat.PNG, 100)
    if (data === undefined) {
        throw new Error("PNG encode failed in test fixture")
    }
    return new DirectBuffer(data.writableData(), data.size, data)
}

async function writeFileBytes(path: string, bytes: DirectBuffer): Promise<void> {
    const stream = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR)
    try {
        await stream.write(bytes, 0, bytes.length())
    } finally {
        stream.close()
    }
}

export async function main(): Promise<void> {
    await Async.suite("qa golden + reporting", async () => {
        await Async.test("masked compare: identical bitmaps match", async () => {
            const a = solidBitmap(4, 2, WHITE)
            const b = solidBitmap(4, 2, WHITE)
            const stats = compareImagesMasked(a, b, [])
            Assert.isTrue(stats.matches, "identical bitmaps must match")
            Assert.equal(stats.diffPixelCount, 0)
            Assert.equal(stats.totalPixelCount, 8)
        })

        await Async.test("masked compare: differing pixels count against the unmasked total", async () => {
            const a = solidBitmap(4, 2, WHITE)
            const b = solidBitmap(4, 2, WHITE)
            paint(b, 0, 0, RED)
            paint(b, 3, 1, RED)
            const stats = compareImagesMasked(a, b, [])
            Assert.isFalse(stats.matches)
            Assert.equal(stats.diffPixelCount, 2)
            Assert.equal(stats.totalPixelCount, 8)
            Assert.isTrue(Math.abs(stats.diffPercentage - 25.0) < 0.001, `25% expected, got ${stats.diffPercentage}`)
        })

        await Async.test("masked compare: masks drop pixels from both counts", async () => {
            const a = solidBitmap(4, 2, WHITE)
            const b = solidBitmap(4, 2, WHITE)
            paint(b, 0, 0, RED)
            paint(b, 3, 1, RED)
            // mask out the first differing pixel
            const mask: SelectorRect = { x: 0, y: 0, width: 1, height: 1 }
            const stats = compareImagesMasked(a, b, [mask])
            Assert.equal(stats.diffPixelCount, 1)
            Assert.equal(stats.totalPixelCount, 7)
            Assert.isTrue(Math.abs(stats.diffPercentage - 100.0 / 7.0) < 0.001)
        })

        await Async.test("masked compare: size mismatch is 100% diff", async () => {
            const a = solidBitmap(4, 2, WHITE)
            const b = solidBitmap(2, 2, WHITE)
            const stats = compareImagesMasked(a, b, [])
            Assert.isFalse(stats.matches)
            Assert.equal(stats.diffPercentage, 100.0)
        })

        await Async.test("store layout: qualified, unqualified and fallback", async () => {
            const store = new GoldenStore("goldens", "linux-x64")
            Assert.equal(store.qualifiedPath("s", "step"), "goldens/s/linux-x64/step.png")
            Assert.equal(store.unqualifiedPath("s", "step"), "goldens/s/step.png")
            const noPlatform = new GoldenStore("goldens", "")
            Assert.equal(noPlatform.qualifiedPath("s", "step"), "goldens/s/step.png")

            // fallback: only the unqualified baseline exists — run-unique dir,
            // a leftover qualified baseline from a previous run would break it
            const dir = `/tmp/qa-golden-test/fallback-${Date.now()}`
            ensureDirSync(`${dir}/s`)
            writeFileSync(`${dir}/s/step.png`, "x")
            const withPlatform = new GoldenStore(dir, "linux-x64")
            Assert.equal(withPlatform.existingGolden("s", "step"), `${dir}/s/step.png`)
            // qualified wins when both exist
            ensureDirSync(`${dir}/s/linux-x64`)
            writeFileSync(`${dir}/s/linux-x64/step.png`, "x")
            Assert.equal(withPlatform.existingGolden("s", "step"), `${dir}/s/linux-x64/step.png`)
            Assert.isUndefined(withPlatform.existingGolden("s", "other"))
        })

        await Async.test("checkGolden: missing baseline is a reported miss, not a throw", async () => {
            const store = new GoldenStore("/tmp/qa-golden-test/absent", "")
            const png = pngOf(solidBitmap(4, 2, WHITE))
            const check = await checkGolden(store, "s", "step", png, defaultGoldenOptions())
            Assert.isFalse(check.matches)
            Assert.isTrue(check.reason.indexOf("no golden") >= 0, check.reason)
        })

        await Async.test("checkGolden: real PNG roundtrip matches; corrupt baseline fails with a reason", async () => {
            const dir = "/tmp/qa-golden-test/roundtrip"
            const store = new GoldenStore(dir, "")
            const baseline = solidBitmap(4, 2, WHITE)
            paint(baseline, 1, 0, RED)
            ensureDirSync(`${dir}/s`)
            const baselinePng = pngOf(baseline)
            await writeFileBytes(`${dir}/s/step.png`, baselinePng)
            const readBack = store.readGolden(`${dir}/s/step.png`)!
            Assert.equal(readBack.length(), baselinePng.length(), "readGolden must return every baseline byte")

            const same = solidBitmap(4, 2, WHITE)
            paint(same, 1, 0, RED)
            const ok = await checkGolden(store, "s", "step", pngOf(same), defaultGoldenOptions())
            Assert.isTrue(ok.matches, ok.reason)

            // corrupt the baseline: the decodable-PNG check must catch it
            writeFileSync(`${dir}/s/step.png`, "not a png at all")
            const bad = await checkGolden(store, "s", "step", pngOf(same), defaultGoldenOptions())
            Assert.isFalse(bad.matches)
            Assert.isTrue(bad.reason.indexOf("decodable PNG") >= 0, bad.reason)
        })

        await Async.test("waitStats: p50/p99 and satisfied share", async () => {
            const records: WaitRecord[] = []
            for (let i: int = 1; i <= 100; i++) {
                const r: WaitRecord = {
                    step: `s${i}`,
                    selector: "{}",
                    state: "visible",
                    framesUsed: i,
                    ms: i * 16,
                    outcome: i <= 90 ? WaitOutcome.Satisfied : WaitOutcome.Timeout,
                }
                records.push(r)
            }
            const stats = waitStats(records)
            Assert.equal(stats.count, 100)
            Assert.equal(stats.framesTotal, 5050)
            Assert.equal(stats.p50, 51)
            // nearest-rank p99 of 1..100 is 99 (ceil(0.99 * 100)th value)
            Assert.equal(stats.p99, 99)
            Assert.isTrue(Math.abs(stats.satisfiedPercent - 90.0) < 0.001)
        })

        await Async.test("JUnit XML: failures carry the ExpectFailure JSON, escaped", async () => {
            const step: SpecStepResult = {
                name: `count's <"evil"> &`,
                passed: false,
                framesUsed: 3,
                ms: 42,
                error: "actual 'Count: 1' is not equal to expected 'Count: 999'",
                failure: {
                    expectation: "toHaveText",
                    selector: "{\"kind\":\"testId\"}",
                    message: "mismatch",
                    actual: "Count: 1",
                    expected: "Count: 999",
                },
            }
            const result: SpecResult = {
                specName: "counter",
                passed: false,
                steps: [step],
                framesTotal: 3,
                waits: [],
                failure: "boom",
            }
            const path = "/tmp/qa-golden-test/junit.xml"
            writeJUnitXml(result, path)
            const xml = readFileSync(path)
            Assert.isTrue(xml.indexOf("<?xml") === 0, "XML declaration first")
            Assert.isTrue(xml.indexOf("<failure") > 0, "failure element present")
            Assert.isTrue(xml.indexOf("&amp;") > 0, "ampersand escaped")
            Assert.isTrue(xml.indexOf("&lt;") > 0, "angle bracket escaped")
            Assert.isTrue(xml.indexOf("&quot;") > 0, "quote escaped")
            Assert.isTrue(xml.indexOf("toHaveText") > 0, "ExpectFailure JSON in body")
            Assert.isTrue(xml.indexOf("failures=\"1\"") > 0, "failure count attribute")
        })
    })
}
