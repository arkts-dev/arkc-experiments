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

// Binarization: Otsu threshold computation and grayscale-to-BitMatrix conversion.
// TODO: Future HybridBinarizer for adaptive block-based thresholding.

import { DirectBuffer } from "arktsx.io"
import { BitMatrix } from "../shared/bit-matrix"
import { readPixel } from "./image-utils"

export class BinarizeResult {
    threshold: int
    matrix: BitMatrix

    constructor(threshold: int, matrix: BitMatrix) {
        this.threshold = threshold
        this.matrix = matrix
    }
}

// Compute Otsu threshold from a grayscale buffer.
// Samples every step-th pixel for speed (use step=1 for exact, step=4 for fast).
// Returns threshold 0-255, or 128 for empty images.
export function computeOtsuThreshold(buffer: DirectBuffer, width: int, height: int, stride: int, step: int): int {
    const bufferLen: int = buffer.length()
    // Build 256-bin histogram
    const histogram: int[] = new Array<int>(256)
    for (let i: int = 0; i < 256; i++) {
        histogram[i] = 0
    }
    let total: int = 0
    for (let y: int = 0; y < height; y += step) {
        const rowOffset: int = y * stride
        if (rowOffset >= bufferLen) break
        for (let x: int = 0; x < width; x += step) {
            const offset: int = rowOffset + x
            if (offset >= bufferLen) break
            histogram[readPixel(buffer, offset)]++
            total++
        }
    }
    if (total === 0) return 128

    // Compute weighted sum
    let sum: int = 0
    for (let i: int = 0; i < 256; i++) {
        sum += i * histogram[i]
    }

    // Find threshold maximizing inter-class variance
    let sumBg: int = 0
    let weightBg: int = 0
    let maxVariance: double = 0.0
    let bestThreshold: int = 128
    for (let t: int = 0; t < 256; t++) {
        weightBg += histogram[t]
        if (weightBg === 0) continue
        const weightFg: int = total - weightBg
        if (weightFg === 0) break
        sumBg += t * histogram[t]
        const meanBg: double = sumBg.toDouble() / weightBg.toDouble()
        const meanFg: double = (sum - sumBg).toDouble() / weightFg.toDouble()
        const diff: double = meanBg - meanFg
        const variance: double = weightBg.toDouble() * weightFg.toDouble() * diff * diff
        if (variance > maxVariance) {
            maxVariance = variance
            bestThreshold = t
        }
    }
    return bestThreshold
}

// Binarize grayscale buffer into a BitMatrix using a fixed threshold.
// A pixel is black (true in BitMatrix) if its value <= threshold (dark pixels).
export function binarize(buffer: DirectBuffer, width: int, height: int, stride: int, threshold: int): BitMatrix {
    const matrix: BitMatrix = new BitMatrix(width, height)
    const bufferLen: int = buffer.length()
    for (let y: int = 0; y < height; y++) {
        const rowOffset: int = y * stride
        for (let x: int = 0; x < width; x++) {
            const offset: int = rowOffset + x
            if (offset < bufferLen && readPixel(buffer, offset) <= threshold) {
                matrix.set(x, y)
            }
        }
    }
    return matrix
}

// Auto-binarize: compute Otsu threshold and binarize in one call.
export function binarizeAuto(buffer: DirectBuffer, width: int, height: int, stride: int): BinarizeResult {
    const threshold: int = computeOtsuThreshold(buffer, width, height, stride, 4)
    const matrix: BitMatrix = binarize(buffer, width, height, stride, threshold)
    return new BinarizeResult(threshold, matrix)
}
