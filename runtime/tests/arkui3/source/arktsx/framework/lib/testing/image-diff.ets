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

import { Bitmap, Codec, Data, IRect, EncodedImageFormat } from "arktsx.graphics"
import { DirectBuffer } from "arktsx.io"

export interface ImageDiffResult {
    matches: boolean
    diffPixelCount: int
    totalPixelCount: int
    diffPercentage: number
}

export interface ImageComparison {
    matches: boolean
    stats: ImageDiffResult
    diffBitmap: Bitmap | undefined
}

/** PNG file signature: 8 bytes every valid PNG starts with. */
const PNG_SIG: int = 0x474E5089 // first 4 bytes LE
const PNG_SIG2: int = 0x0A1A0A0D // last 4 bytes LE

export function decodePNGToBitmap(pngBuffer: DirectBuffer): Bitmap | undefined {
    if (pngBuffer.length() < 8) return undefined
    const hdr1 = pngBuffer.readInt32(0)
    const hdr2 = pngBuffer.readInt32(4)
    if (hdr1 !== PNG_SIG || hdr2 !== PNG_SIG2) return undefined
    const ab = pngBuffer.asArrayBuffer()
    const data = Data.makeFromBytes(ab, 0, pngBuffer.length())
    if (!data) return undefined
    const codec = Codec.makeFromData(data)
    if (!codec) return undefined
    const info = codec.imageInfo
    if (!info) return undefined
    const bitmap = Bitmap.make()
    const rowBytes = info.width * 4
    bitmap.allocPixelsRowBytes(info, rowBytes)
    codec.readPixels(bitmap, 0, -1)
    return bitmap
}

export function compareImages(actual: Bitmap, expected: Bitmap): ImageDiffResult {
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
    const total: int = w * h
    for (let y: int = 0; y < h; y++) {
        for (let x: int = 0; x < w; x++) {
            if (actual.getColor(x, y) !== expected.getColor(x, y)) {
                diffCount++
            }
        }
    }
    // int/int division truncates in ArkTS — go through a number before
    // the percentage math (same idiom as qa's golden compare).
    const ratio: number = diffCount
    return {
        matches: diffCount === 0,
        diffPixelCount: diffCount,
        totalPixelCount: total,
        diffPercentage: total > 0 ? ratio / total * 100.0 : 0.0
    }
}

export function generateDiffImage(actual: Bitmap, expected: Bitmap): Bitmap {
    const diff = actual.makeClone()
    const w = diff.imageInfo.width
    const h = diff.imageInfo.height
    const red = 0xFFFF0000.toInt()
    for (let y: int = 0; y < h; y++) {
        for (let x: int = 0; x < w; x++) {
            if (actual.getColor(x, y) !== expected.getColor(x, y)) {
                diff.erase(red, new IRect(x, y, x + 1, y + 1))
            }
        }
    }
    return diff
}

/**
 * Compares two PNG-encoded images pixel by pixel.
 *
 * `threshold` is the tolerated fraction of differing pixels: 0.1 = 10%.
 * `stats.diffPercentage` is on a 0-100 scale, so the check goes through
 * pixel counts — comparing the two directly silently turns "10%" into 0.1%.
 */
export function comparePNGBuffers(
    actualPng: DirectBuffer,
    expectedPng: DirectBuffer,
    threshold: number = 0.1
): ImageComparison {
    const actual = decodePNGToBitmap(actualPng)
    const expected = decodePNGToBitmap(expectedPng)
    if (!actual || !expected) {
        return {
            matches: false,
            stats: { matches: false, diffPixelCount: -1, totalPixelCount: -1, diffPercentage: 100.0 },
            diffBitmap: undefined
        }
    }
    const stats = compareImages(actual, expected)
    if (stats.matches || stats.diffPixelCount <= threshold * stats.totalPixelCount) {
        return { matches: true, stats: stats, diffBitmap: undefined }
    }
    const diffBitmap = generateDiffImage(actual, expected)
    return { matches: false, stats: stats, diffBitmap: diffBitmap }
}
