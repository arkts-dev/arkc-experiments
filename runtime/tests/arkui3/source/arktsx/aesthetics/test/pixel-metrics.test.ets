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

import { Assert, suite, test } from "@koalaui/harness"
import { DirectBuffer } from "arktsx.io"
import { ColorAlphaType, ColorType, EncodedImageFormat, Image } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import {
    AestheticProfileId,
    AestheticSeverity,
    AestheticViolation,
    PixelFrame,
    assessPixels,
    getAestheticProfile,
    pixelFrameFromPng
} from "arktsx.aesthetics"

const STEPS: double[] = [4, 8, 12, 16, 24, 32]
const WIDTH: int = 240
const HEIGHT: int = 400

/** Build a white frame; paint boxes with 1px black borders via the callback. */
function syntheticFrame(paint: (setPixel: (x: int, y: int, r: int, g: int, b: int) => void) => void): PixelFrame {
    const buffer = new DirectBuffer(WIDTH * HEIGHT * 4)
    // Typed-array views of a DirectBuffer are snapshots — writes are lost, so
    // paint through the interop accessors instead.
    for (let i = 0; i < WIDTH * HEIGHT; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    const setPixel = (x: int, y: int, r: int, g: int, b: int): void => {
        if (x < 0 || x >= WIDTH || y < 0 || y >= HEIGHT) return
        const i = (y * WIDTH + x) * 4
        buffer.writeInt8(i, r.toByte())
        buffer.writeInt8(i + 1, g.toByte())
        buffer.writeInt8(i + 2, b.toByte())
    }
    paint(setPixel)
    return new PixelFrame(buffer, WIDTH, HEIGHT)
}

function strokeRect(
    setPixel: (x: int, y: int, r: int, g: int, b: int) => void,
    x: int,
    y: int,
    w: int,
    h: int
): void {
    for (let i = x; i < x + w; i++) {
        setPixel(i, y, 0, 0, 0)
        setPixel(i, y + h - 1, 0, 0, 0)
    }
    for (let j = y; j < y + h; j++) {
        setPixel(x, j, 0, 0, 0)
        setPixel(x + w - 1, j, 0, 0, 0)
    }
}

function hasRule(violations: AestheticViolation[], rule: string): boolean {
    for (let i = 0; i < violations.length; i++) {
        if (violations[i].rule === rule) return true
    }
    return false
}

export function main(): void {
    suite("Pixel metrics (L1)") {
        test("blank frame trips the empty-screen gate") {
            const frame = syntheticFrame((_setPixel: (x: int, y: int, r: int, g: int, b: int) => void) => {})
            const assessment = assessPixels(frame, getAestheticProfile(AestheticProfileId.US), STEPS)
            Assert.isTrue(assessment.coverage < 0.02)
            Assert.equal(assessment.density, 0.0)
            Assert.isTrue(hasRule(assessment.violations, "empty-screen"))
            const gate = assessment.violations.filter((v) => v.severity === AestheticSeverity.GATE)
            Assert.equal(gate.length, 1)
            frame.rgba.close()
        }
        test("aligned grid scores higher than jittered clutter") {
            const aligned = syntheticFrame((setPixel) => {
                // Three card columns sharing left/right edge positions.
                for (let c = 0; c < 3; c++) {
                    strokeRect(setPixel, 16 + c * 70, 40, 56, 120)
                }
                strokeRect(setPixel, 16, 200, 196, 100)
            })
            const jittered = syntheticFrame((setPixel) => {
                strokeRect(setPixel, 14, 38, 56, 120)
                strokeRect(setPixel, 89, 45, 56, 118)
                strokeRect(setPixel, 157, 33, 58, 122)
                strokeRect(setPixel, 21, 203, 190, 96)
            })
            const profile = getAestheticProfile(AestheticProfileId.US)
            const alignedScore = assessPixels(aligned, profile, STEPS).alignment
            const jitteredScore = assessPixels(jittered, profile, STEPS).alignment
            Assert.isTrue(alignedScore > 0.5)
            Assert.isTrue(jitteredScore < alignedScore)
            aligned.rgba.close()
            jittered.rgba.close()
        }
        test("large interior blank band is flagged as dead space") {
            const frame = syntheticFrame((setPixel) => {
                strokeRect(setPixel, 16, 20, 200, 80)
                // 250px of nothing in the middle — far over 2×32px tolerance.
                strokeRect(setPixel, 16, 350, 200, 40)
            })
            const assessment = assessPixels(frame, getAestheticProfile(AestheticProfileId.US), STEPS)
            Assert.isTrue(hasRule(assessment.violations, "dead-space-band"))
            frame.rgba.close()
        }
        test("oversaturated frame violates the EU saturation cap") {
            const frame = syntheticFrame((setPixel) => {
                for (let y = 0; y < HEIGHT; y++) {
                    for (let x = 0; x < WIDTH; x++) {
                        setPixel(x, y, 255, 0, 0)
                    }
                }
                strokeRect(setPixel, 10, 10, 100, 50)
            })
            const assessment = assessPixels(frame, getAestheticProfile(AestheticProfileId.EU), STEPS)
            Assert.isTrue(assessment.meanSaturation > 0.9)
            Assert.isTrue(hasRule(assessment.violations, "saturation-band"))
            Assert.isTrue(assessment.color < 1.0)
            frame.rgba.close()
        }
        test("pixelFrameFromPng round-trips dimensions and rejects non-PNG bytes") {
            const frame = syntheticFrame((setPixel) => {
                strokeRect(setPixel, 16, 16, 100, 60)
            })
            const info = ImageInfoExt.make(WIDTH, HEIGHT, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
            const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), WIDTH * 4)
            const pngData = image.encodeToData(EncodedImageFormat.PNG, 100)
            if (pngData === undefined) {
                Assert.fail("PNG encode failed")
            } else {
                Assert.isTrue(pngData.size > 8)
                const pngBuffer = new DirectBuffer(pngData.writableData(), pngData.size, pngData)
                const decoded = pixelFrameFromPng(pngBuffer)
                if (decoded === undefined) {
                    Assert.fail("PNG round-trip decode failed")
                } else {
                    Assert.equal(decoded.width, WIDTH)
                    Assert.equal(decoded.height, HEIGHT)
                    const assessment = assessPixels(decoded, getAestheticProfile(AestheticProfileId.US), STEPS)
                    Assert.isTrue(assessment.coverage > 0.0)
                    decoded.rgba.close()
                }
                pngBuffer.close()
            }

            const garbage = new DirectBuffer(64)
            Assert.isTrue(pixelFrameFromPng(garbage) === undefined)
            garbage.close()
            frame.rgba.close()
        }
    }
}
