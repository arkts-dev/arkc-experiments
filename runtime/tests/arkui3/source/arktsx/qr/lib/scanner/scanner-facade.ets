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

// Scanner facade: top-level QR code scanning functions.
// Ties together image processing (Coder 1) and decoding (Coder 2) with
// multi-strategy retry logic for robust decoding of real-world QR codes.
//
// Public API (same as original qr-scanner.ets):
//   scanFromRgba(buffer, width, height, threshold?, stride?)
//   scanFromYuv(buffer, width, height, threshold?, yStride?)
//   scanFromBinaryGrid(grid)
//
// Retry strategies:
//   1. Multi-threshold retry (Otsu +/- offsets)
//   2. Multi-triple retry (score and rank finder-pattern triples)
//   3. Version candidate logic (estimated +/- 2 versions)
//   4. Rotation retry (0/90/180/270 degrees)
//   5. Inversion retry (dark <-> light)

import { getAlignmentPatternPositions, QR_DEBUG } from "../shared/qrcode-shared"
import { QrDecoder } from "../decoder/qrcode-decoder"
import { QrDecoderResult } from "../decoder/qrcode-decoder-result"
import { DirectBuffer } from "arktsx.io"
import { extractGrayscale, readPixel } from "./image-utils"
import { DecodeHints, Interrupter } from "./decode-hints"
import { findFinderPatterns as findFinderPatternsFromMatrix, orderFinderPatterns as orderFinderPatternsFromMatrix, FinderPattern, FinderPatternInfo } from "./finder-pattern"
import { BitMatrix } from "../shared/bit-matrix"

// ---------------------------------------------------------------------------
// Perspective transform (3x3 homography in row-major order)
// ---------------------------------------------------------------------------

export class PerspectiveTransform {
    val: double[]

    constructor(v: double[]) {
        this.val = v
    }

    transformPoint(x: double, y: double, out: double[]): void {
        const v: double[] = this.val
        const w: double = v[6] * x + v[7] * y + v[8]
        out[0] = (v[0] * x + v[1] * y + v[2]) / w
        out[1] = (v[3] * x + v[4] * y + v[5]) / w
    }

    static squareToQuad(x0: double, y0: double, x1: double, y1: double,
        x2: double, y2: double, x3: double, y3: double): PerspectiveTransform {
        const dx3: double = x0 - x1 + x2 - x3
        const dy3: double = y0 - y1 + y2 - y3
        if (dx3 === 0.0 && dy3 === 0.0) {
            return new PerspectiveTransform([x1 - x0, x2 - x1, x0, y1 - y0, y2 - y1, y0, 0.0, 0.0, 1.0])
        }
        const dx1: double = x1 - x2
        const dy1: double = y1 - y2
        const dx2: double = x3 - x2
        const dy2: double = y3 - y2
        const denom: double = dx1 * dy2 - dx2 * dy1
        const a13: double = (dx3 * dy2 - dx2 * dy3) / denom
        const a23: double = (dx1 * dy3 - dx3 * dy1) / denom
        return new PerspectiveTransform([
            x1 - x0 + a13 * x1, x3 - x0 + a23 * x3, x0,
            y1 - y0 + a13 * y1, y3 - y0 + a23 * y3, y0,
            a13, a23, 1.0
        ])
    }

    static quadToSquare(x0: double, y0: double, x1: double, y1: double,
        x2: double, y2: double, x3: double, y3: double): PerspectiveTransform {
        return PerspectiveTransform.squareToQuad(x0, y0, x1, y1, x2, y2, x3, y3).buildAdjoint()
    }

    times(other: PerspectiveTransform): PerspectiveTransform {
        const a: double[] = this.val
        const b: double[] = other.val
        const r: double[] = []
        for (let i: int = 0; i < 3; i++) {
            for (let j: int = 0; j < 3; j++) {
                let sum: double = 0.0
                for (let k: int = 0; k < 3; k++) {
                    sum += a[i * 3 + k] * b[k * 3 + j]
                }
                r.push(sum)
            }
        }
        return new PerspectiveTransform(r)
    }

    buildAdjoint(): PerspectiveTransform {
        const v: double[] = this.val
        return new PerspectiveTransform([
            v[4] * v[8] - v[5] * v[7], v[2] * v[7] - v[1] * v[8], v[1] * v[5] - v[2] * v[4],
            v[5] * v[6] - v[3] * v[8], v[0] * v[8] - v[2] * v[6], v[2] * v[3] - v[0] * v[5],
            v[3] * v[7] - v[4] * v[6], v[1] * v[6] - v[0] * v[7], v[0] * v[4] - v[1] * v[3]
        ])
    }

    static quadToQuad(sx0: double, sy0: double, sx1: double, sy1: double,
        sx2: double, sy2: double, sx3: double, sy3: double,
        dx0: double, dy0: double, dx1: double, dy1: double,
        dx2: double, dy2: double, dx3: double, dy3: double): PerspectiveTransform {
        const q2s: PerspectiveTransform = PerspectiveTransform.quadToSquare(sx0, sy0, sx1, sy1, sx2, sy2, sx3, sy3)
        const s2d: PerspectiveTransform = PerspectiveTransform.squareToQuad(dx0, dy0, dx1, dy1, dx2, dy2, dx3, dy3)
        return s2d.times(q2s)
    }
}

// ---------------------------------------------------------------------------
// Otsu threshold computation
// ---------------------------------------------------------------------------

function computeOtsuThreshold(buffer: DirectBuffer, width: int, height: int, stride: int, step: int): int {
    const bufferLen: int = buffer.length()
    const histogram: int[] = []
    for (let i: int = 0; i < 256; i++) histogram.push(0)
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
    let sum: int = 0
    for (let i: int = 0; i < 256; i++) sum += i * histogram[i]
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

// ---------------------------------------------------------------------------
// Hybrid Binarizer (ported from ZXing's HybridBinarizer.java)
// Uses 8x8 blocks with 5x5 neighborhood averaging for local thresholds.
// Much better than global Otsu for JPEG-compressed and unevenly lit images.
// ---------------------------------------------------------------------------

const BLOCK_SIZE_POWER: int = 3  // default 8x8, overridden for small images
const BLOCK_SIZE: int = 1 << BLOCK_SIZE_POWER // 8
const BLOCK_SIZE_MASK: int = BLOCK_SIZE - 1   // 7
const MINIMUM_DIMENSION: int = BLOCK_SIZE * 5  // 40
const MIN_DYNAMIC_RANGE: int = 24

// Compute optimal block size for the given image dimensions.
// Small images (< 300px) need finer blocks (4x4) to capture local contrast.
function getBlockSizePower(width: int, height: int): int {
    const minDim: int = width < height ? width : height
    if (minDim < 150) return 2  // 4x4 blocks for tiny images
    if (minDim < 400) return 2  // 4x4 blocks for small images
    return 3                     // 8x8 blocks for normal images
}

function hybridBinarize(buffer: DirectBuffer, width: int, height: int, stride: int): BitMatrix {
    const bsp: int = getBlockSizePower(width, height)
    const bs: int = 1 << bsp
    const bsm: int = bs - 1
    const minDim: int = bs * 5
    if (width < minDim || height < minDim) {
        return globalHistogramBinarize(buffer, width, height, stride)
    }
    const subWidth: int = (width >> bsp) + ((width & bsm) !== 0 ? 1 : 0)
    const subHeight: int = (height >> bsp) + ((height & bsm) !== 0 ? 1 : 0)

    const blackPoints: int[][] = calculateBlackPointsEx(buffer, subWidth, subHeight, width, height, stride, bsp, bs)
    const matrix: BitMatrix = new BitMatrix(width, height)
    calculateThresholdForBlockEx(buffer, subWidth, subHeight, width, height, stride, blackPoints, matrix, bsp, bs)
    return matrix
}

function globalHistogramBinarize(buffer: DirectBuffer, width: int, height: int, stride: int): BitMatrix {
    const thresh: int = computeOtsuThreshold(buffer, width, height, stride, 1)
    const matrix: BitMatrix = new BitMatrix(width, height)
    const bufferLen: int = buffer.length()
    for (let y: int = 0; y < height; y++) {
        const rowOff: int = y * stride
        for (let x: int = 0; x < width; x++) {
            const off: int = rowOff + x
            if (off < bufferLen && readPixel(buffer, off) <= thresh) {
                matrix.set(x, y)
            }
        }
    }
    return matrix
}

// Parameterized calculateBlackPoints with dynamic block size.
function calculateBlackPointsEx(buffer: DirectBuffer, subWidth: int, subHeight: int,
    width: int, height: int, stride: int, bsp: int, bs: int): int[][] {
    const maxYOffset: int = height - bs
    const maxXOffset: int = width - bs
    const bufferLen: int = buffer.length()
    const blackPoints: int[][] = []
    for (let i: int = 0; i < subHeight; i++) { const row: int[] = []; for (let j: int = 0; j < subWidth; j++) row.push(0); blackPoints.push(row) }
    for (let y: int = 0; y < subHeight; y++) {
        let yoffset: int = y << bsp; if (yoffset > maxYOffset) yoffset = maxYOffset
        for (let x: int = 0; x < subWidth; x++) {
            let xoffset: int = x << bsp; if (xoffset > maxXOffset) xoffset = maxXOffset
            let sum: int = 0; let min: int = 0xFF; let max: int = 0
            for (let yy: int = 0, off: int = yoffset * stride + xoffset; yy < bs; yy++, off += stride) {
                for (let xx: int = 0; xx < bs; xx++) {
                    if (off + xx >= bufferLen) continue
                    const p: int = readPixel(buffer, off + xx); sum += p
                    if (p < min) min = p; if (p > max) max = p
                }
                if (max - min > MIN_DYNAMIC_RANGE) {
                    for (let yy2 = yy + 1, off2 = off + stride; yy2 < bs; yy2++, off2 += stride)
                        for (let xx2 = 0; xx2 < bs; xx2++) if (off2 + xx2 < bufferLen) sum += readPixel(buffer, off2 + xx2)
                    break
                }
            }
            let avg: int = sum >> (bsp * 2)
            if (max - min <= MIN_DYNAMIC_RANGE) { avg = min / 2; if (y > 0 && x > 0) { const n = (blackPoints[y-1][x] + 2*blackPoints[y][x-1] + blackPoints[y-1][x-1]) / 4; if (min < n) avg = n } }
            blackPoints[y][x] = avg
        }
    }
    return blackPoints
}

// Parameterized calculateThresholdForBlock with dynamic block size.
function calculateThresholdForBlockEx(buffer: DirectBuffer, subWidth: int, subHeight: int,
    width: int, height: int, stride: int, blackPoints: int[][], matrix: BitMatrix,
    bsp: int, bs: int): void {
    const maxYOffset: int = height - bs; const maxXOffset: int = width - bs; const bufferLen: int = buffer.length()
    for (let y: int = 0; y < subHeight; y++) {
        let yoffset: int = y << bsp; if (yoffset > maxYOffset) yoffset = maxYOffset
        const top: int = cap(y, subHeight - 3)
        for (let x: int = 0; x < subWidth; x++) {
            let xoffset: int = x << bsp; if (xoffset > maxXOffset) xoffset = maxXOffset
            const left: int = cap(x, subWidth - 3); let sum: int = 0
            for (let z: int = -2; z <= 2; z++) { const r = blackPoints[top + z]; sum += r[left-2] + r[left-1] + r[left] + r[left+1] + r[left+2] }
            const avg: int = sum / 25
            for (let row: int = 0, off: int = yoffset * stride + xoffset; row < bs; row++, off += stride)
                for (let col: int = 0; col < bs; col++)
                    if (off + col < bufferLen && readPixel(buffer, off + col) <= avg) matrix.set(xoffset + col, yoffset + row)
        }
    }
}

function cap(value: int, max: int): int {
    return value < 2 ? 2 : (value > max ? max : value)
}

function calculateBlackPoints(buffer: DirectBuffer, subWidth: int, subHeight: int,
    width: int, height: int, stride: int): int[][] {
    const maxYOffset: int = height - BLOCK_SIZE
    const maxXOffset: int = width - BLOCK_SIZE
    const bufferLen: int = buffer.length()
    const blackPoints: int[][] = []
    for (let i: int = 0; i < subHeight; i++) {
        const row: int[] = []
        for (let j: int = 0; j < subWidth; j++) {
            row.push(0)
        }
        blackPoints.push(row)
    }

    for (let y: int = 0; y < subHeight; y++) {
        let yoffset: int = y << BLOCK_SIZE_POWER
        if (yoffset > maxYOffset) yoffset = maxYOffset
        for (let x: int = 0; x < subWidth; x++) {
            let xoffset: int = x << BLOCK_SIZE_POWER
            if (xoffset > maxXOffset) xoffset = maxXOffset
            let sum: int = 0
            let min: int = 0xFF
            let max: int = 0
            for (let yy: int = 0, offset: int = yoffset * stride + xoffset;
                yy < BLOCK_SIZE; yy++, offset += stride) {
                for (let xx: int = 0; xx < BLOCK_SIZE; xx++) {
                    if (offset + xx >= bufferLen) continue
                    const pixel: int = readPixel(buffer, offset + xx)
                    sum += pixel
                    if (pixel < min) min = pixel
                    if (pixel > max) max = pixel
                }
                if (max - min > MIN_DYNAMIC_RANGE) {
                    for (let yy2: int = yy + 1, off2: int = offset + stride;
                        yy2 < BLOCK_SIZE; yy2++, off2 += stride) {
                        for (let xx2: int = 0; xx2 < BLOCK_SIZE; xx2++) {
                            if (off2 + xx2 < bufferLen) {
                                sum += readPixel(buffer, off2 + xx2)
                            }
                        }
                    }
                    break
                }
            }

            let average: int = sum >> (BLOCK_SIZE_POWER * 2)
            if (max - min <= MIN_DYNAMIC_RANGE) {
                average = min / 2
                if (y > 0 && x > 0) {
                    const avgNeighbor: int = (blackPoints[y - 1][x] + 2 * blackPoints[y][x - 1] + blackPoints[y - 1][x - 1]) / 4
                    if (min < avgNeighbor) {
                        average = avgNeighbor
                    }
                }
            }
            blackPoints[y][x] = average
        }
    }
    return blackPoints
}

function calculateThresholdForBlock(buffer: DirectBuffer, subWidth: int, subHeight: int,
    width: int, height: int, stride: int, blackPoints: int[][], matrix: BitMatrix): void {
    const maxYOffset: int = height - BLOCK_SIZE
    const maxXOffset: int = width - BLOCK_SIZE
    const bufferLen: int = buffer.length()

    for (let y: int = 0; y < subHeight; y++) {
        let yoffset: int = y << BLOCK_SIZE_POWER
        if (yoffset > maxYOffset) yoffset = maxYOffset
        const top: int = cap(y, subHeight - 3)
        for (let x: int = 0; x < subWidth; x++) {
            let xoffset: int = x << BLOCK_SIZE_POWER
            if (xoffset > maxXOffset) xoffset = maxXOffset
            const left: int = cap(x, subWidth - 3)
            let sum: int = 0
            for (let z: int = -2; z <= 2; z++) {
                const blackRow: int[] = blackPoints[top + z]
                sum += blackRow[left - 2] + blackRow[left - 1] + blackRow[left] + blackRow[left + 1] + blackRow[left + 2]
            }
            const average: int = sum / 25
            // Threshold the block
            for (let row: int = 0, off: int = yoffset * stride + xoffset;
                row < BLOCK_SIZE; row++, off += stride) {
                for (let col: int = 0; col < BLOCK_SIZE; col++) {
                    if (off + col < bufferLen && readPixel(buffer, off + col) <= average) {
                        matrix.set(xoffset + col, yoffset + row)
                    }
                }
            }
        }
    }
}

// Find FPs in a BitMatrix (ZXing-style: scan the binary image).
// Score 7x7 FP pattern match in a BitMatrix (like ZXing's score). 49/49 is perfect.
function scorePixelFPMatchBitMatrix(matrix: BitMatrix, cx: double, cy: double, ms: double): int {
    let score: int = 0
    for (let r: int = -3; r <= 3; r++) {
        for (let c: int = -3; c <= 3; c++) {
            const px: int = Math.round(cx + c.toDouble() * ms).toInt()
            const py: int = Math.round(cy + r.toDouble() * ms).toInt()
            if (px < 0 || px >= matrix.width || py < 0 || py >= matrix.height) continue
            const isDark: boolean = matrix.get(px, py)
            // FP pattern: border dark, inner ring light, center dark
            const absR: int = r < 0 ? -r : r
            const absC: int = c < 0 ? -c : c
            const expectDark: boolean = absR === 3 || absC === 3 || (absR <= 1 && absC <= 1)
            if (isDark === expectDark) score++
        }
    }
    return score
}

function findFinderPatternsFromBitMatrix(matrix: BitMatrix, softPatterns: PixelFinderPattern[]): PixelFinderPattern[] {
    const width: int = matrix.width
    const height: int = matrix.height
    const maxModuleSize: int = Math.floor(Math.max(width.toDouble(), height.toDouble()) / 7.0).toInt()

    let iSkip: int = 3
    let confirmed: PixelFinderPattern[] = []
    let ratioMatches: int = 0

    for (let y: int = 0; y < height; y += iSkip) {
        let state: int[] = [0, 0, 0, 0, 0]
        let currentState: int = 0

        for (let x: int = 0; x < width; x++) {
            const isDark: boolean = matrix.get(x, y)

            if (isDark) {
                if (currentState % 2 === 1) currentState++
                if (currentState <= 4) state[currentState]++
            } else {
                if (currentState === 0 && state[0] === 0) {
                    // Skip leading whitespace
                } else if (currentState % 2 === 0) {
                    if (currentState === 4) {
                        if (checkRatio(state, 4)) {
                            ratioMatches++
                            const centerX: double = x.toDouble() - state[4].toDouble() - state[3].toDouble() - state[2].toDouble() / 2.0
                            const centerY: double = y.toDouble()
                            const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
                            if (tryConfirmPatternBitMatrix(matrix, width, height,
                                centerX, centerY, total, maxModuleSize, confirmed, softPatterns)) {
                                iSkip = 2
                            }
                        }
                        state = [state[2], state[3], state[4], 1, 0]
                        currentState = 3
                    } else {
                        currentState++
                        state[currentState]++
                    }
                } else {
                    state[currentState]++
                }
            }
        }

        if (confirmed.length > MAX_FINDER_CANDIDATES) break
    }

    if (QR_DEBUG) {
        console.log("[QR-HYBRID-FP] ratioMatches=" + ratioMatches.toString() + " confirmed=" + confirmed.length.toString() +
            " size=" + width.toString() + "x" + height.toString())
    }

    let quorumPatterns: PixelFinderPattern[] = []
    for (let i: int = 0; i < confirmed.length; i++) {
        if (confirmed[i].count >= CENTER_QUORUM) {
            quorumPatterns.push(confirmed[i])
        }
    }
    if (quorumPatterns.length < 3) {
        quorumPatterns = confirmed
    }
    if (quorumPatterns.length < 3) {
        throw new Error("Found " + quorumPatterns.length.toString() + " finder patterns, need 3")
    }
    return quorumPatterns
}

// Confirm FP by cross-checking in the BitMatrix (like ZXing's FinderPatternFinder).
function tryConfirmPatternBitMatrix(matrix: BitMatrix, width: int, height: int,
    centerX: double, centerY: double, total: int, maxModuleSize: int,
    confirmed: PixelFinderPattern[], softPatterns: PixelFinderPattern[]): boolean {
    const moduleSize: double = total.toDouble() / 7.0
    if (moduleSize < 1.0) return false
    if (total > maxModuleSize * 7) return false

    // ZXing uses round(moduleSize) for maxCount. For small modules (< 5px), extend to 2x
    // to avoid rejecting valid FPs where outer bands are naturally wider at low resolution.
    const maxCount: int = moduleSize < 5.0
        ? Math.ceil(moduleSize * 2.0).toInt()
        : Math.ceil(moduleSize).toInt()

    // Vertical cross-check
    const vResult: double[] = crossCheckVerticalBitMatrix(matrix, width, height, centerX, centerY, maxCount, total)
    let vCenterY: double = centerY
    let vTotal: int = total
    let vModuleSize: double = moduleSize
    let crossChecksPassed: boolean = vResult[0] >= 0
    if (crossChecksPassed) {
        vCenterY = vResult[0]
        vTotal = vResult[1].toInt()
        vModuleSize = vTotal.toDouble() / 7.0

        // Horizontal cross-check at the vertical center
        const hResult: double[] = crossCheckHorizontalBitMatrix(matrix, width, height, centerX, vCenterY, maxCount, vTotal)
        crossChecksPassed = hResult[0] >= 0
        if (crossChecksPassed) {
            const hCenterX2: double = hResult[0]
            const hTotal: int = hResult[1].toInt()
            const hModuleSize: double = hTotal.toDouble() / 7.0
            const finalModuleSize2: double = (vModuleSize + hModuleSize) / 2.0

            // Diagonal cross-check (like ZXing)
            const dResult: double = crossCheckDiagonalBitMatrix(matrix, width, height, hCenterX2, vCenterY, maxCount)
            crossChecksPassed = dResult >= 0
            if (crossChecksPassed) {
                // Check if this duplicates an existing pattern
                for (let i: int = 0; i < confirmed.length; i++) {
                    const dx: double = confirmed[i].x - hCenterX2
                    const dy: double = confirmed[i].y - vCenterY
                    if (dx * dx + dy * dy < finalModuleSize2 * finalModuleSize2 * 4.0) {
                        confirmed[i].count++
                        return false
                    }
                }
                confirmed.push({
                    x: hCenterX2, y: vCenterY, moduleSize: finalModuleSize2,
                    count: 1, strict: true
                })
                return true
            }
        }
    }

    // Cross-checks failed. Try direct 7x7 FP pattern match as fallback.
    // This handles FPs near image edges where cross-checks hit boundaries.
    if (confirmed.length < 5) {
        if (QR_DEBUG) {
            console.log("[QR-HYBRID-CONFIRM] cross-check fail at (" + centerX.toFixed(1) + "," + centerY.toFixed(1) + ") ms=" + moduleSize.toFixed(1) + ", trying pattern match")
        }
    }
    const score: int = scorePixelFPMatchBitMatrix(matrix, centerX, centerY, moduleSize)
    if (score >= 35) {
        for (let i: int = 0; i < confirmed.length; i++) {
            const dx: double = confirmed[i].x - centerX
            const dy: double = confirmed[i].y - centerY
            if (dx * dx + dy * dy < moduleSize * moduleSize * 4.0) {
                confirmed[i].count++
                return false
            }
        }
        confirmed.push({
            x: centerX, y: centerY, moduleSize: moduleSize,
            count: 1, strict: false
        })
        return true
    }
    // Add as soft pattern even with lower score
    softPatterns.push({
        x: centerX, y: centerY, moduleSize: moduleSize,
        count: 1, strict: false
    })
    return false
}

function crossCheckVerticalBitMatrix(matrix: BitMatrix, width: int, height: int,
    startX: double, startY: double, maxCount: int, originalTotal: int): double[] {
    const cx: int = Math.round(startX).toInt()
    let state: int[] = [0, 0, 0, 0, 0]
    let y: int = Math.round(startY).toInt()

    // Scan up from center
    while (y >= 0 && matrix.get(cx, y)) {
        state[2]++
        y--
    }

    // ZXing-style edge handling: if we hit the edge, check partial pattern
    if (y >= 0) {
        while (y >= 0 && !matrix.get(cx, y) && state[1] <= maxCount) {
            state[1]++
            y--
        }
        if (y >= 0 && state[1] <= maxCount) {
            while (y >= 0 && matrix.get(cx, y) && state[0] <= maxCount) {
                state[0]++
                y--
            }
        }
    }
    // If state[0] > maxCount, pattern is invalid (outer ring too wide)
    if (state[0] > maxCount) return [-1.0, 0.0]

    // Scan down from center (similar edge handling as up scan)
    y = Math.round(startY).toInt() + 1
    while (y < height && matrix.get(cx, y)) {
        state[2]++
        y++
    }
    if (y < height) {
        while (y < height && !matrix.get(cx, y) && state[3] < maxCount) {
            state[3]++
            y++
        }
        if (y < height && state[3] < maxCount) {
            while (y < height && matrix.get(cx, y) && state[4] < maxCount) {
                state[4]++
                y++
            }
        }
    }
    if (state[4] >= maxCount) return [-1.0, 0.0]

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    // Size consistency check (ZXing: 5*|diff| >= 2*original → reject)
    if (5 * Math.abs(total - originalTotal) >= 2 * originalTotal) return [-1.0, 0.0]
    if (!checkRatio(state, 4)) return [-1.0, 0.0]

    // centerFromEnd: (y - state[4] - state[3]) - state[2] / 2.0
    const centerY: double = (y - state[4] - state[3]).toDouble() - state[2].toDouble() / 2.0
    return [centerY, total.toDouble()]
}

function crossCheckHorizontalBitMatrix(matrix: BitMatrix, width: int, height: int,
    startX: double, startY: double, maxCount: int, originalTotal: int): double[] {
    const cy: int = Math.round(startY).toInt()
    let state: int[] = [0, 0, 0, 0, 0]
    let x: int = Math.round(startX).toInt()

    // Scan left from center
    while (x >= 0 && matrix.get(x, cy)) {
        state[2]++
        x--
    }
    if (x < 0) return [-1.0, 0.0]
    while (x >= 0 && !matrix.get(x, cy) && state[1] <= maxCount) {
        state[1]++
        x--
    }
    if (x < 0 || state[1] > maxCount) return [-1.0, 0.0]
    while (x >= 0 && matrix.get(x, cy) && state[0] <= maxCount) {
        state[0]++
        x--
    }
    if (state[0] > maxCount) return [-1.0, 0.0]

    // Scan right from center
    x = Math.round(startX).toInt() + 1
    while (x < width && matrix.get(x, cy)) {
        state[2]++
        x++
    }
    if (x >= width) return [-1.0, 0.0]
    while (x < width && !matrix.get(x, cy) && state[3] < maxCount) {
        state[3]++
        x++
    }
    if (x >= width || state[3] >= maxCount) return [-1.0, 0.0]
    while (x < width && matrix.get(x, cy) && state[4] < maxCount) {
        state[4]++
        x++
    }
    if (state[4] >= maxCount) return [-1.0, 0.0]

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    if (5 * Math.abs(total - originalTotal) >= 2 * originalTotal) return [-1.0, 0.0]
    if (!checkRatio(state, 4)) return [-1.0, 0.0]

    const centerX: double = (x - state[4] - state[3]).toDouble() - state[2].toDouble() / 2.0
    return [centerX, total.toDouble()]
}

function crossCheckDiagonalBitMatrix(matrix: BitMatrix, width: int, height: int,
    centerX: double, centerY: double, maxCount: int): double {
    const ix: int = Math.round(centerX).toInt()
    const iy: int = Math.round(centerY).toInt()
    let state: int[] = [0, 0, 0, 0, 0]

    // Scan up-left
    let x: int = ix
    let y: int = iy
    while (x >= 0 && y >= 0 && matrix.get(x, y)) {
        state[2]++
        x--
        y--
    }
    if (x < 0 || y < 0) return -1.0
    while (x >= 0 && y >= 0 && !matrix.get(x, y) && state[1] <= maxCount) {
        state[1]++
        x--
        y--
    }
    if (x < 0 || y < 0 || state[1] > maxCount) return -1.0
    while (x >= 0 && y >= 0 && matrix.get(x, y) && state[0] <= maxCount) {
        state[0]++
        x--
        y--
    }
    if (state[0] > maxCount) return -1.0

    // Scan down-right
    x = ix + 1
    y = iy + 1
    while (x < width && y < height && matrix.get(x, y)) {
        state[2]++
        x++
        y++
    }
    if (x >= width || y >= height) return -1.0
    while (x < width && y < height && !matrix.get(x, y) && state[3] <= maxCount) {
        state[3]++
        x++
        y++
    }
    if (x >= width || y >= height || state[3] > maxCount) return -1.0
    while (x < width && y < height && matrix.get(x, y) && state[4] <= maxCount) {
        state[4]++
        x++
        y++
    }
    if (state[4] > maxCount) return -1.0

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    if (total < 7) return -1.0
    return checkRatio(state, 4) ? total.toDouble() / 7.0 : -1.0
}

// Sample grid from a BitMatrix using nearest-neighbor (ZXing-style).
function sampleGridFromBitMatrix(matrix: BitMatrix, transform: PerspectiveTransform, dimension: int): boolean[][] {
    const grid: boolean[][] = []
    const out: double[] = [0.0, 0.0]
    for (let y: int = 0; y < dimension; y++) {
        const row: boolean[] = []
        for (let x: int = 0; x < dimension; x++) {
            transform.transformPoint((x + 0.5).toDouble(), (y + 0.5).toDouble(), out)
            const px: int = Math.floor(out[0]).toInt()
            const py: int = Math.floor(out[1]).toInt()
            row.push(px >= 0 && px < matrix.width && py >= 0 && py < matrix.height ? matrix.get(px, py) : false)
        }
        grid.push(row)
    }
    return grid
}

// Compute a local threshold from pixel values in a region.
// Uses the mean of pixels in a square window — adapts to local brightness/contrast.
function computeLocalThreshold(buffer: DirectBuffer, width: int, height: int, stride: int,
    cx: double, cy: double, radius: int): int {
    const bufferLen: int = buffer.length()
    let sum: int = 0
    let count: int = 0
    const icx: int = Math.round(cx).toInt()
    const icy: int = Math.round(cy).toInt()
    for (let dy: int = -radius; dy <= radius; dy++) {
        const py: int = icy + dy
        if (py < 0 || py >= height) continue
        const rowOff: int = py * stride
        for (let dx: int = -radius; dx <= radius; dx++) {
            const px: int = icx + dx
            if (px < 0 || px >= width) continue
            const off: int = rowOff + px
            if (off >= 0 && off < bufferLen) {
                sum += readPixel(buffer, off)
                count++
            }
        }
    }
    return count > 0 ? (sum + count / 2) / count : 128
}

// ---------------------------------------------------------------------------
// Pixel-level finder pattern detection
// (operates directly on grayscale buffers for performance)
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Pixel-level finder pattern detection
// Key design: row skip, horizontal+vertical+diagonal cross-check, quorum, candidate cap
// ---------------------------------------------------------------------------

// Confirmed finder pattern with quorum count.
class PixelFinderPattern {
    x: double = 0.0
    y: double = 0.0
    moduleSize: double = 0.0
    count: int = 1  // quorum: how many times this pattern was independently detected
    strict: boolean = true  // true = all cross-checks passed, false = horizontal only
}

const MAX_FINDER_CANDIDATES: int = 25
const CENTER_QUORUM: int = 2
const MIN_MODULE_SIZE: double = 3.0

function checkRatio(state: int[], countState: int): boolean {
    let totalSize: int = 0
    for (let i: int = 0; i <= countState; i++)
        totalSize += state[i]
    if (totalSize < 7) return false
    const moduleSize: double = totalSize.toDouble() / 7.0
    const maxVariance: double = moduleSize / 2.0
    return Math.abs(state[0].toDouble() - moduleSize) <= maxVariance &&
        Math.abs(state[1].toDouble() - moduleSize) <= maxVariance &&
        Math.abs(state[2].toDouble() - 3.0 * moduleSize) <= 3.0 * maxVariance &&
        Math.abs(state[3].toDouble() - moduleSize) <= maxVariance &&
        Math.abs(state[4].toDouble() - moduleSize) <= maxVariance
}

function crossCheckHorizontal(buffer: DirectBuffer, width: int, stride: int, thresh: int,
    y: int, centerX: double, maxCount: int, originalTotal: int): double {
    let state: int[] = [0, 0, 0, 0, 0]
    const bufferLen: int = buffer.length()
    const rowOff: int = y * stride

    let x: int = Math.floor(centerX).toInt()
    while (x >= 0) {
        const off: int = rowOff + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; x-- } else break
    }
    if (x < 0) return -1.0

    while (x >= 0) {
        const off: int = rowOff + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[1]++; x-- } else break
    }
    if (x < 0 || state[1] > maxCount) return -1.0

    while (x >= 0) {
        const off: int = rowOff + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[0]++; x-- } else break
    }
    if (state[0] > maxCount) return -1.0

    x = Math.floor(centerX).toInt() + 1
    while (x < width) {
        const off: int = rowOff + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; x++ } else break
    }
    if (x >= width) return -1.0

    while (x < width) {
        const off: int = rowOff + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[3]++; x++ } else break
    }
    if (x >= width || state[3] > maxCount) return -1.0

    while (x < width) {
        const off: int = rowOff + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[4]++; x++ } else break
    }
    if (state[4] > maxCount) return -1.0

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    if (5 * Math.abs(total - originalTotal) >= 2 * originalTotal) return -1.0
    return checkRatio(state, 4) ? x.toDouble() - state[4].toDouble() - state[3].toDouble() - state[2].toDouble() / 2.0 : -1.0
}

function crossCheckVertical(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    x: double, centerY: double, maxCount: int, originalTotal: int): double {
    let state: int[] = [0, 0, 0, 0, 0]
    const bufferLen: int = buffer.length()
    const xi: int = Math.floor(x).toInt()

    let y: int = Math.floor(centerY).toInt()
    while (y >= 0) {
        const off: int = y * stride + xi
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; y-- } else break
    }
    if (y < 0) return -1.0

    while (y >= 0) {
        const off: int = y * stride + xi
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[1]++; y-- } else break
    }
    if (y < 0 || state[1] > maxCount) return -1.0

    while (y >= 0) {
        const off: int = y * stride + xi
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[0]++; y-- } else break
    }
    if (state[0] > maxCount) return -1.0

    y = Math.floor(centerY).toInt() + 1
    while (y < height) {
        const off: int = y * stride + xi
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; y++ } else break
    }
    if (y >= height) return -1.0

    while (y < height) {
        const off: int = y * stride + xi
        if (off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[3]++; y++ } else break
    }
    if (y >= height || state[3] > maxCount) return -1.0

    while (y < height) {
        const off: int = y * stride + xi
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[4]++; y++ } else break
    }
    if (state[4] > maxCount) return -1.0

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    if (5 * Math.abs(total - originalTotal) >= 2 * originalTotal) return -1.0
    return checkRatio(state, 4) ? y.toDouble() - state[4].toDouble() - state[3].toDouble() - state[2].toDouble() / 2.0 : -1.0
}

// Diagonal cross-check with 75% variance tolerance (more relaxed than H/V).
function crossCheckDiagonal(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    centerX: double, centerY: double, maxCount: int, originalTotal: int): boolean {
    const bufferLen: int = buffer.length()
    let state: int[] = [0, 0, 0, 0, 0]

    // Start from center, go up-left
    let y: int = Math.floor(centerY).toInt()
    let x: int = Math.floor(centerX).toInt()
    while (y >= 0 && x >= 0) {
        const off: int = y * stride + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; y--; x-- } else break
    }
    if (y < 0 || x < 0) return false

    while (y >= 0 && x >= 0) {
        const off: int = y * stride + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[1]++; y--; x-- } else break
    }
    if (y < 0 || x < 0 || state[1] > maxCount) return false

    while (y >= 0 && x >= 0) {
        const off: int = y * stride + x
        if (off < 0 || off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[0]++; y--; x-- } else break
    }
    if (state[0] > maxCount) return false

    // Start from center+1, go down-right
    y = Math.floor(centerY).toInt() + 1
    x = Math.floor(centerX).toInt() + 1
    while (y < height && x < width) {
        const off: int = y * stride + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[2]++; y++; x++ } else break
    }
    if (y >= height || x >= width) return false

    while (y < height && x < width) {
        const off: int = y * stride + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) > thresh) { state[3]++; y++; x++ } else break
    }
    if (y >= height || x >= width || state[3] > maxCount) return false

    while (y < height && x < width) {
        const off: int = y * stride + x
        if (off >= bufferLen) break
        if (readPixel(buffer, off) <= thresh) { state[4]++; y++; x++ } else break
    }
    if (state[4] > maxCount) return false

    const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
    if (5 * Math.abs(total - originalTotal) >= 2 * originalTotal) return false

    // Relaxed ratio check (75% tolerance for diagonal)
    const moduleSize: double = total.toDouble() / 7.0
    const maxV: double = moduleSize * 0.75
    return Math.abs(state[0].toDouble() - moduleSize) <= maxV &&
        Math.abs(state[1].toDouble() - moduleSize) <= maxV &&
        Math.abs(state[2].toDouble() - 3.0 * moduleSize) <= 3.0 * maxV &&
        Math.abs(state[3].toDouble() - moduleSize) <= maxV &&
        Math.abs(state[4].toDouble() - moduleSize) <= maxV
}

// ---------------------------------------------------------------------------
// Sub-pixel edge interpolation for finder center refinement
// ---------------------------------------------------------------------------

// Find dark/light transition edges along a scan line at sub-pixel accuracy.
// If horizontal: fixedCoord = row (y), scan along x. If vertical: fixedCoord = column (x), scan along y.
// Returns array of sub-pixel positions where transitions occur (dark→light or light→dark).
function findSubpixelEdges1D(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    fixedCoord: int, center: double, scanLen: int, horizontal: boolean): double[] {
    const bufferLen: int = buffer.length()
    const halfScan: int = scanLen / 2
    const start: int = Math.max(0, Math.floor(center).toInt() - halfScan).toInt()
    const limit: int = horizontal ? width : height

    let edges: double[] = []
    let wasDark: boolean = true

    const firstStart: int = Math.min(start, limit - 1).toInt()
    const firstOff: int = horizontal
        ? fixedCoord * stride + firstStart
        : firstStart * stride + fixedCoord
    if (firstOff < 0 || firstOff >= bufferLen) return edges
    wasDark = readPixel(buffer, firstOff) <= thresh

    for (let i: int = start + 1; i < limit && i < start + scanLen; i++) {
        const off: int = horizontal
            ? fixedCoord * stride + i
            : i * stride + fixedCoord
        if (off < 0 || off >= bufferLen) break
        const val: int = readPixel(buffer, off)
        const isDark: boolean = val <= thresh

        if (isDark !== wasDark) {
            // Transition detected between pixel (i-1) and pixel i
            const prevOff: int = horizontal
                ? fixedCoord * stride + (i - 1)
                : (i - 1) * stride + fixedCoord
            if (prevOff >= 0 && prevOff < bufferLen) {
                const prevVal: int = readPixel(buffer, prevOff)
                const darkVal: double = isDark ? val.toDouble() : prevVal.toDouble()
                const lightVal: double = isDark ? prevVal.toDouble() : val.toDouble()
                const diff: double = lightVal - darkVal
                if (Math.abs(diff) > 0.001) {
                    const edge: double = (i - 1).toDouble() + (thresh.toDouble() - darkVal) / diff
                    edges.push(edge)
                } else {
                    edges.push((i - 0.5).toDouble())
                }
            }
            wasDark = isDark
        }
    }
    return edges
}

// Refine finder pattern center using sub-pixel edge interpolation.
// Returns [refinedX, refinedY], or falls back to original if validation fails.
function refineFinderCenter(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    approxX: double, approxY: double, moduleSize: double): double[] {
    const scanLen: int = Math.max(21, Math.ceil(moduleSize * 9.0).toInt()).toInt()
    const row: int = Math.max(0, Math.min(height - 1, Math.floor(approxY).toInt())).toInt()
    const col: int = Math.max(0, Math.min(width - 1, Math.floor(approxX).toInt())).toInt()

    // Horizontal scan: refine X
    const hEdges: double[] = findSubpixelEdges1D(buffer, width, height, stride, thresh,
        row, approxX, scanLen, true)

    // For a finder pattern, expect 6 edges: light→dark, dark→light, light→dark, dark→light, light→dark, dark→light
    // Center of the dark core is between edges[2] and edges[3] (entering and leaving the 3-wide center bar)
    // Or center of full pattern is (edges[0] + edges[5]) / 2
    let refinedX: double = approxX
    if (hEdges.length >= 6) {
        // Use edges of center dark bar (edges 2 and 3) for X refinement
        const centerFromCore: double = (hEdges[2] + hEdges[3]) / 2.0
        // Validate: edges[3]-edges[2] should be ~3*moduleSize, edges[1]-edges[0] ~1*moduleSize
        const coreWidth: double = hEdges[3] - hEdges[2]
        const expectedCore: double = 3.0 * moduleSize
        if (coreWidth > expectedCore * 0.4 && coreWidth < expectedCore * 2.5) {
            refinedX = centerFromCore
        } else {
            // Fall back to full-pattern center
            refinedX = (hEdges[0] + hEdges[hEdges.length - 1]) / 2.0
        }
    }

    // Vertical scan: refine Y using the refined X
    const colForV: int = Math.max(0, Math.min(width - 1, Math.floor(refinedX).toInt())).toInt()
    const vEdges: double[] = findSubpixelEdges1D(buffer, width, height, stride, thresh,
        colForV, approxY, scanLen, false)

    let refinedY: double = approxY
    if (vEdges.length >= 6) {
        const centerFromCore: double = (vEdges[2] + vEdges[3]) / 2.0
        const coreWidth: double = vEdges[3] - vEdges[2]
        const expectedCore: double = 3.0 * moduleSize
        if (coreWidth > expectedCore * 0.4 && coreWidth < expectedCore * 2.5) {
            refinedY = centerFromCore
        } else {
            refinedY = (vEdges[0] + vEdges[vEdges.length - 1]) / 2.0
        }
    }

    return [refinedX, refinedY]
}

function findPixelFinderPatterns(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    softPatterns: PixelFinderPattern[]): PixelFinderPattern[] {
    const bufferLen: int = buffer.length()
    const maxModuleSize: int = Math.floor(Math.max(width.toDouble(), height.toDouble()) / 7.0).toInt()

    // Row skip: start at 3, reduce to 2 after first confirmed pattern
    let iSkip: int = 3
    let confirmed: PixelFinderPattern[] = []

    let y: int = 0
    while (y < height) {
        const rowOff: int = y * stride
        if (rowOff >= bufferLen) break
        let state: int[] = [0, 0, 0, 0, 0]
        let currentState: int = 0

        for (let x: int = 0; x < width; x++) {
            const off: int = rowOff + x
            if (off >= bufferLen) break
            const isDark: boolean = readPixel(buffer, off) <= thresh

            if (isDark) {
                if (currentState % 2 === 1) currentState++
                if (currentState <= 4) state[currentState]++
            } else {
                if (currentState === 0 && state[0] === 0) {
                    // Skip leading whitespace
                } else if (currentState % 2 === 0) {
                    if (currentState === 4) {
                        if (checkRatio(state, 4)) {
                            const centerX: double = x.toDouble() - state[4].toDouble() - state[3].toDouble() - state[2].toDouble() / 2.0
                            const centerY: double = y.toDouble()
                            const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
                            if (tryConfirmPixelPattern(buffer, width, height, stride, thresh,
                                centerX, centerY, total, maxModuleSize, confirmed, softPatterns)) {
                                // Found a confirmed pattern — reduce row skip
                                iSkip = 2
                            }
                        }
                        state = [state[2], state[3], state[4], 1, 0]
                        currentState = 3
                    } else {
                        currentState++
                        state[currentState]++
                    }
                } else {
                    state[currentState]++
                }
            }
        }

        // Cap candidates
        if (confirmed.length > MAX_FINDER_CANDIDATES) break
        y += iSkip
    }

    // Filter: only keep patterns that meet quorum
    let quorumPatterns: PixelFinderPattern[] = []
    for (let i: int = 0; i < confirmed.length; i++) {
        if (confirmed[i].count >= CENTER_QUORUM) {
            quorumPatterns.push(confirmed[i])
        }
    }

    // If fewer than 3 meet quorum, fall back to all confirmed
    if (quorumPatterns.length < 3) {
        quorumPatterns = confirmed
    }

    if (quorumPatterns.length < 3) {
        let softInfo: string = ""
        for (let i: int = 0; i < softPatterns.length; i++) {
            if (i > 0) softInfo += " "
            softInfo += "(" + softPatterns[i].x.toFixed(0) + "," + softPatterns[i].y.toFixed(0) + " ms=" + softPatterns[i].moduleSize.toFixed(1) + ")"
        }
        console.log("[QR-FP] RESULT: " + confirmed.length.toString() + " strict + " + softPatterns.length.toString() + " soft: " + softInfo)
        throw new Error("Found " + quorumPatterns.length.toString() + " finder patterns, need 3")
    }
    return quorumPatterns
}

// Returns true if a new pattern was confirmed (strict or soft).
function tryConfirmPixelPattern(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    centerX: double, centerY: double, total: int, maxModuleSize: int,
    confirmed: PixelFinderPattern[], softPatterns: PixelFinderPattern[]): boolean {
    const moduleSize: double = total.toDouble() / 7.0

    // Minimum module size filter
    if (moduleSize < MIN_MODULE_SIZE) return false

    // Must pass horizontal cross-check
    const hCenter: double = crossCheckHorizontal(buffer, width, stride, thresh,
        Math.floor(centerY).toInt(), centerX, maxModuleSize, total)
    if (hCenter < 0.0) {
        return false
    }

    // Vertical cross-check — retry with local threshold if global fails
    let vCenter: double = crossCheckVertical(buffer, width, height, stride, thresh,
        hCenter, centerY, maxModuleSize, total)
    let usedLocalThresh: boolean = false
    if (vCenter < 0.0) {
        // Global threshold failed — try with local threshold from FP region
        const localThresh: int = computeLocalThreshold(buffer, width, height, stride,
            hCenter, centerY, Math.ceil(moduleSize * 4).toInt())
        if (localThresh !== thresh) {
            vCenter = crossCheckVertical(buffer, width, height, stride, localThresh,
                hCenter, centerY, maxModuleSize, total)
            if (vCenter >= 0.0) usedLocalThresh = true
        }
    }
    if (vCenter < 0.0) {
        // Horizontal passed but vertical failed — add as soft pattern
        addSoftPattern(softPatterns, confirmed, hCenter, centerY, moduleSize)
        return false
    }

    // Diagonal cross-check — use same threshold (global or local)
    const diagThresh: int = usedLocalThresh
        ? computeLocalThreshold(buffer, width, height, stride, hCenter, vCenter, Math.ceil(moduleSize * 4).toInt())
        : thresh
    if (!crossCheckDiagonal(buffer, width, height, stride, diagThresh,
        hCenter, vCenter, maxModuleSize, total)) {
        // If diagonal fails with global, try local
        if (!usedLocalThresh) {
            const localDiagThresh: int = computeLocalThreshold(buffer, width, height, stride,
                hCenter, vCenter, Math.ceil(moduleSize * 4).toInt())
            if (!crossCheckDiagonal(buffer, width, height, stride, localDiagThresh,
                hCenter, vCenter, maxModuleSize, total)) {
                addSoftPattern(softPatterns, confirmed, hCenter, vCenter, moduleSize)
                return false
            }
        } else {
            addSoftPattern(softPatterns, confirmed, hCenter, vCenter, moduleSize)
            return false
        }
    }

    // Sub-pixel refinement using edge interpolation
    // Only accept if refinement stays close to original (within half a module)
    const refined: double[] = refineFinderCenter(buffer, width, height, stride, thresh,
        hCenter, vCenter, moduleSize)
    let finalX: double = hCenter
    let finalY: double = vCenter
    const maxShift: double = moduleSize * 0.5
    if (Math.abs(refined[0] - hCenter) <= maxShift && Math.abs(refined[1] - vCenter) <= maxShift) {
        finalX = refined[0]
        finalY = refined[1]
    }

    // Context validation: 7x7 area around FP center should match expected pattern.
    // Rejects false FPs in the data area (score ~25/49) while accepting real FPs (score 40+/49).
    const fpMatch: int = scorePixelFPMatch(buffer, width, height, stride, thresh, finalX, finalY, moduleSize)
    if (fpMatch < 35) {
        console.log("[QR-FP] REJECT score=" + fpMatch.toString() + "/49 at (" + finalX.toFixed(1) + "," + finalY.toFixed(1) + ") ms=" + moduleSize.toFixed(1))
        return false
    }
    console.log("[QR-FP] OK score=" + fpMatch.toString() + "/49 at (" + finalX.toFixed(1) + "," + finalY.toFixed(1) + ") ms=" + moduleSize.toFixed(1))

    // Check if this is a repeat detection of an existing pattern (quorum)
    for (let i: int = 0; i < confirmed.length; i++) {
        const p: PixelFinderPattern = confirmed[i]
        if (Math.abs(p.x - finalX) <= moduleSize && Math.abs(p.y - finalY) <= moduleSize) {
            // Weighted average: combine with existing, increment count
            const newCount: int = p.count + 1
            p.x = (p.x * p.count + finalX) / newCount.toDouble()
            p.y = (p.y * p.count + finalY) / newCount.toDouble()
            p.moduleSize = (p.moduleSize * p.count + moduleSize) / newCount.toDouble()
            p.count = newCount
            return true
        }
    }

    confirmed.push({ x: finalX, y: finalY, moduleSize: moduleSize, count: 1, strict: true } as PixelFinderPattern)
    return true
}

// Add a "soft" finder pattern candidate (passed horizontal cross-check but not vertical/diagonal).
// Uses quorum counting: if a similar position was already added, merges with weighted average.
// Skips if a strict pattern already exists at this position.
function addSoftPattern(softPatterns: PixelFinderPattern[], strictPatterns: PixelFinderPattern[],
    x: double, y: double, moduleSize: double): void {
    // Don't add if a strict pattern is already at this position
    for (let i: int = 0; i < strictPatterns.length; i++) {
        const p: PixelFinderPattern = strictPatterns[i]
        if (Math.abs(p.x - x) <= moduleSize && Math.abs(p.y - y) <= moduleSize) return
    }
    // Merge with existing soft pattern if close
    for (let i: int = 0; i < softPatterns.length; i++) {
        const p: PixelFinderPattern = softPatterns[i]
        if (Math.abs(p.x - x) <= moduleSize && Math.abs(p.y - y) <= moduleSize) {
            const newCount: int = p.count + 1
            p.x = (p.x * p.count + x) / newCount.toDouble()
            p.y = (p.y * p.count + y) / newCount.toDouble()
            p.moduleSize = (p.moduleSize * p.count + moduleSize) / newCount.toDouble()
            p.count = newCount
            return
        }
    }
    softPatterns.push({ x: x, y: y, moduleSize: moduleSize, count: 1, strict: false } as PixelFinderPattern)
}

// ---------------------------------------------------------------------------
// Triple scoring, selection, and ordering
// ---------------------------------------------------------------------------

// Check if three patterns form a plausible QR finder pattern triangle.
// QR finder patterns always form an approximately isosceles right triangle
// with the right angle at the top-left corner.
function isValidTriple(p0: PixelFinderPattern, p1: PixelFinderPattern, p2: PixelFinderPattern): boolean {
    // Module sizes must be consistent (within 2x of each other)
    const ms1: double = p0.moduleSize
    const ms2: double = p1.moduleSize
    const ms3: double = p2.moduleSize
    const maxMs: double = Math.max(ms1, Math.max(ms2, ms3))
    const minMs: double = Math.min(ms1, Math.min(ms2, ms3))
    if (maxMs > minMs * 2.0) return false

    // Distances between all pairs
    const d01: double = Math.sqrt((p0.x - p1.x) * (p0.x - p1.x) + (p0.y - p1.y) * (p0.y - p1.y))
    const d02: double = Math.sqrt((p0.x - p2.x) * (p0.x - p2.x) + (p0.y - p2.y) * (p0.y - p2.y))
    const d12: double = Math.sqrt((p1.x - p2.x) * (p1.x - p2.x) + (p1.y - p2.y) * (p1.y - p2.y))
    if (d01 <= 0.0 || d02 <= 0.0 || d12 <= 0.0) return false

    // The longest side is the hypotenuse, the other two should be similar length
    // Manual numeric sort (Array.sort() is lexicographic in JS/ArkTS)
    let sa: double = d01
    let sb: double = d02
    let sc: double = d12
    if (sa > sb) { const t: double = sa; sa = sb; sb = t }
    if (sb > sc) { const t: double = sb; sb = sc; sc = t }
    if (sa > sb) { const t: double = sa; sa = sb; sb = t }
    // legs / legs ratio should be close to 1 (within 2x)
    if (sa * 2.0 < sb) return false

    // For a right triangle, hypotenuse² ≈ leg1² + leg2²
    // Check Pythagorean: sc² / (sa² + sb²) should be near 1.0
    const pythRatio: double = (sc * sc) / (sa * sa + sb * sb)
    if (pythRatio < 0.5 || pythRatio > 2.0) return false

    return true
}

function scoreTriple(p0: PixelFinderPattern, p1: PixelFinderPattern, p2: PixelFinderPattern): double {
    const area: double = Math.abs((p0.x * (p1.y - p2.y) +
        p1.x * (p2.y - p0.y) +
        p2.x * (p0.y - p1.y)) / 2.0)
    const d01: double = Math.sqrt(Math.pow(p0.x - p1.x, 2.0) + Math.pow(p0.y - p1.y, 2.0))
    const d02: double = Math.sqrt(Math.pow(p0.x - p2.x, 2.0) + Math.pow(p0.y - p2.y, 2.0))
    const d12: double = Math.sqrt(Math.pow(p1.x - p2.x, 2.0) + Math.pow(p1.y - p2.y, 2.0))
    // Manual numeric sort for 3-element array
    let sa: double = d01
    let sb: double = d02
    let sc: double = d12
    if (sa > sb) { const t: double = sa; sa = sb; sb = t }
    if (sb > sc) { const t: double = sb; sb = sc; sc = t }
    if (sa > sb) { const t: double = sa; sa = sb; sb = t }
    const ratioPenalty: double = sa > 0.0 ? Math.abs(sa / sb - 1.0) : 10.0
    const ms1: double = p0.moduleSize
    const ms2: double = p1.moduleSize
    const ms3: double = p2.moduleSize
    const avgMs: double = (ms1 + ms2 + ms3) / 3.0
    const msPenalty: double = avgMs > 0.0 ?
        (Math.abs(ms1 - avgMs) + Math.abs(ms2 - avgMs) + Math.abs(ms3 - avgMs)) / avgMs : 10.0
    return area / (1.0 + ratioPenalty * 5.0 + msPenalty * 3.0)
}

function getCandidateTriples(patterns: PixelFinderPattern[], maxCount: int): PixelFinderPattern[][] {
    if (patterns.length <= 3) {
        if (patterns.length === 3 && !isValidTriple(patterns[0], patterns[1], patterns[2])) return []
        return [patterns]
    }
    const n: int = patterns.length
    const scores: double[] = []
    const tripleIndices: int[] = []
    for (let i: int = 0; i < n - 2; i++) {
        for (let j: int = i + 1; j < n - 1; j++) {
            for (let k: int = j + 1; k < n; k++) {
                if (!isValidTriple(patterns[i], patterns[j], patterns[k])) continue
                scores.push(scoreTriple(patterns[i], patterns[j], patterns[k]))
                tripleIndices.push(i * n * n + j * n + k)
            }
        }
    }
    let result: PixelFinderPattern[][] = []
    let used: boolean[] = []
    for (let s: int = 0; s < scores.length; s++) used.push(false)
    const limit: int = Math.min(maxCount.toDouble(), scores.length.toDouble()).toInt()
    for (let m: int = 0; m < limit; m++) {
        let bestIdx: int = -1
        let bestScore: double = -1e30
        for (let s: int = 0; s < scores.length; s++) {
            if (!used[s] && scores[s] > bestScore) {
                bestScore = scores[s]
                bestIdx = s
            }
        }
        if (bestIdx < 0) break
        used[bestIdx] = true
        const packed: int = tripleIndices[bestIdx]
        const ki: int = packed / (n * n)
        const kj: int = (packed % (n * n)) / n
        const kk: int = packed % n
        result.push([patterns[ki], patterns[kj], patterns[kk]])
    }
    return result
}

// Order three finder patterns into [topLeft, topRight, bottomLeft] using
// cross-product approach. Works correctly for any QR orientation.
function orderPixelFinderPatterns(patterns: PixelFinderPattern[]): PixelFinderPattern[] {
    const p0: PixelFinderPattern = patterns[0]
    const p1: PixelFinderPattern = patterns[1]
    const p2: PixelFinderPattern = patterns[2]

    const d01: double = Math.sqrt((p0.x - p1.x) * (p0.x - p1.x) + (p0.y - p1.y) * (p0.y - p1.y))
    const d12: double = Math.sqrt((p1.x - p2.x) * (p1.x - p2.x) + (p1.y - p2.y) * (p1.y - p2.y))
    const d02: double = Math.sqrt((p0.x - p2.x) * (p0.x - p2.x) + (p0.y - p2.y) * (p0.y - p2.y))

    // pointB = the point NOT on the longest side (i.e., at the right angle)
    let pointA: PixelFinderPattern
    let pointB: PixelFinderPattern
    let pointC: PixelFinderPattern

    if (d12 >= d01 && d12 >= d02) {
        pointB = p0; pointA = p1; pointC = p2
    } else if (d02 >= d01 && d02 >= d12) {
        pointB = p1; pointA = p0; pointC = p2
    } else {
        pointB = p2; pointA = p0; pointC = p1
    }

    // Cross product to determine orientation: (B→A) × (B→C)
    const crossZ: double = (pointA.x - pointB.x) * (pointC.y - pointB.y) -
        (pointA.y - pointB.y) * (pointC.x - pointB.x)
    if (crossZ > 0.0) {
        const temp: PixelFinderPattern = pointA
        pointA = pointC
        pointC = temp
    }

    // Convention: pointA = bottomLeft, pointB = topLeft, pointC = topRight
    // Our return: [topLeft, topRight, bottomLeft]
    return [pointB, pointC, pointA]
}

// ---------------------------------------------------------------------------
// Grid quality gate: skip expensive RS decode on clearly wrong grids.
// Real QR grids score 135+/147 at the 3 finder-pattern corners.
// Wrong versions or misaligned grids score <100/147 — decoding would just fail.
// ---------------------------------------------------------------------------

const MIN_FP_MATCH_FOR_DECODE: int = 100  // ~33/49 per corner average

function tryDecodeGrid(grid: boolean[][], dimension: int): QrDecoderResult {
    if (dimension >= 14) {
        const fp: int = scoreFinderPatternMatch(grid, 0, 0) +
            scoreFinderPatternMatch(grid, 0, dimension - 7) +
            scoreFinderPatternMatch(grid, dimension - 7, 0)
        if (fp < MIN_FP_MATCH_FOR_DECODE) {
            throw new Error("FP match " + fp.toString() + "/147 too low")
        }
    }
    return QrDecoder.decode(grid)
}

// ---------------------------------------------------------------------------
// Module sampling from grayscale buffer through perspective transform
// ---------------------------------------------------------------------------

// Bilinear interpolation sampling: reads sub-pixel grayscale value and thresholds.
function sampleModuleBilinear(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    px: double, py: double): boolean {
    const bufferLen: int = buffer.length()
    const x0: int = Math.floor(px).toInt()
    const y0: int = Math.floor(py).toInt()
    if (x0 < 0 || x0 + 1 >= width || y0 < 0 || y0 + 1 >= height) {
        // Fallback to nearest pixel at boundary
        const ix: int = Math.round(px).toInt()
        const iy: int = Math.round(py).toInt()
        if (ix < 0 || ix >= width || iy < 0 || iy >= height) return false
        const off: int = iy * stride + ix
        if (off < 0 || off >= bufferLen) return false
        return readPixel(buffer, off) <= thresh
    }
    const fx: double = px - x0.toDouble()
    const fy: double = py - y0.toDouble()
    const wfx: double = 1.0 - fx
    const wfy: double = 1.0 - fy
    const off00: int = y0 * stride + x0
    const off10: int = off00 + 1
    const off01: int = off00 + stride
    const off11: int = off01 + 1
    if (off00 < 0 || off11 >= bufferLen) {
        const ix: int = Math.round(px).toInt()
        const iy: int = Math.round(py).toInt()
        if (ix < 0 || ix >= width || iy < 0 || iy >= height) return false
        const off: int = iy * stride + ix
        if (off < 0 || off >= bufferLen) return false
        return readPixel(buffer, off) <= thresh
    }
    const v00: double = (readPixel(buffer, off00)).toDouble()
    const v10: double = (readPixel(buffer, off10)).toDouble()
    const v01: double = (readPixel(buffer, off01)).toDouble()
    const v11: double = (readPixel(buffer, off11)).toDouble()
    const value: double = v00 * wfx * wfy + v10 * fx * wfy + v01 * wfx * fy + v11 * fx * fy
    return value <= thresh.toDouble()
}

// Nearest-neighbor sampling: reads single pixel at the sample point (like ZXing).
// ZXing uses truncation (C-style float-to-int cast), not rounding.
// The +0.5 offset in source coordinates already centers the module.
function sampleModuleNearest(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    px: double, py: double): boolean {
    const bufferLen: int = buffer.length()
    const ix: int = Math.floor(px).toInt()
    const iy: int = Math.floor(py).toInt()
    if (ix < 0 || ix >= width || iy < 0 || iy >= height) return false
    const off: int = iy * stride + ix
    if (off < 0 || off >= bufferLen) return false
    return readPixel(buffer, off) <= thresh
}

function sampleModule(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    px: double, py: double, moduleSize: double): boolean {
    const bufferLen: int = buffer.length()
    const radius: int = moduleSize >= 4.0
        ? Math.floor(moduleSize * 0.375).toInt()
        : 1
    let darkCount: int = 0
    let totalCount: int = 0
    for (let dy: int = -radius; dy <= radius; dy++) {
        for (let dx: int = -radius; dx <= radius; dx++) {
            const ix: int = Math.round(px + dx.toDouble()).toInt()
            const iy: int = Math.round(py + dy.toDouble()).toInt()
            if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                const off: int = iy * stride + ix
                if (off >= 0 && off < bufferLen) {
                    if (readPixel(buffer, off) <= thresh) darkCount++
                    totalCount++
                }
            }
        }
    }
    return totalCount > 0 && darkCount * 2 > totalCount
}

// ---------------------------------------------------------------------------
// Alignment pattern search
// ---------------------------------------------------------------------------

function findAlignmentPattern(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    tl: PixelFinderPattern, tr: PixelFinderPattern, bl: PixelFinderPattern,
    moduleSize: double, dimension: int, apModule: int): PixelFinderPattern {
    const brX: double = tr.x + bl.x - tl.x
    const brY: double = tr.y + bl.y - tl.y
    const correction: double = 1.0 - 3.0 / (dimension - 7).toDouble()
    const estX: double = tl.x + correction * (brX - tl.x)
    const estY: double = tl.y + correction * (brY - tl.y)

    const searchRadius: int = Math.ceil(moduleSize * 4).toInt()
    const bufferLen: int = buffer.length()
    const iEstX: int = Math.round(estX).toInt()
    const iEstY: int = Math.round(estY).toInt()

    // Use local threshold at the estimated AP position, not global Otsu.
    // The AP is at bottom-right where global threshold may misclassify pixels.
    const localThresh: int = computeLocalThreshold(buffer, width, height, stride,
        estX, estY, Math.round(moduleSize * 3).toInt())

    let bestX: double = estX
    let bestY: double = estY
    let bestScore: int = 0

    for (let dy: int = -searchRadius; dy <= searchRadius; dy++) {
        const cy: int = iEstY + dy
        if (cy < 0 || cy >= height) continue
        const rowOff: int = cy * stride
        for (let dx: int = -searchRadius; dx <= searchRadius; dx++) {
            const cx: int = iEstX + dx
            if (cx < 0 || cx >= width) continue

            let score: int = 0
            for (let sy: int = -2; sy <= 2; sy++) {
                for (let sx: int = -2; sx <= 2; sx++) {
                    const px: int = Math.floor(cx.toDouble() + sx.toDouble() * moduleSize).toInt()
                    const py: int = Math.floor(cy.toDouble() + sy.toDouble() * moduleSize).toInt()
                    if (px < 0 || px >= width || py < 0 || py >= height) { score = -1; break }
                    const off: int = py * stride + px
                    if (off < 0 || off >= bufferLen) { score = -1; break }
                    const dark: boolean = readPixel(buffer, off) <= localThresh
                    const absSx: int = sx < 0 ? -sx : sx
                    const absSy: int = sy < 0 ? -sy : sy
                    const ring: int = absSx > absSy ? absSx : absSy
                    const expectedDark: boolean = ring === 0 || ring === 2
                    if (dark === expectedDark) score++
                }
                if (score < 0) break
            }
            if (score > bestScore) {
                bestScore = score
                bestX = cx.toDouble()
                bestY = cy.toDouble()
            }
        }
    }

    // Require at least 15/25 match to consider this a real alignment pattern.
    // Max possible score is 25 (5x5 grid). Random noise scores ~12-13.
    if (bestScore < 15) {
        return { x: -1.0, y: -1.0, moduleSize: moduleSize } as PixelFinderPattern
    }

    // Sub-pixel refinement of AP center using edge interpolation
    // Only accept if refinement stays close to original (within half a module)
    const refinedAp: double[] = refineFinderCenter(buffer, width, height, stride, thresh,
        bestX, bestY, moduleSize)
    const apMaxShift: double = moduleSize * 0.5
    if (Math.abs(refinedAp[0] - bestX) <= apMaxShift && Math.abs(refinedAp[1] - bestY) <= apMaxShift) {
        return { x: refinedAp[0], y: refinedAp[1], moduleSize: moduleSize } as PixelFinderPattern
    }
    return { x: bestX, y: bestY, moduleSize: moduleSize } as PixelFinderPattern
}

// ---------------------------------------------------------------------------
// Version candidate estimation
// ---------------------------------------------------------------------------

function estimateVersionCandidates(topLeft: PixelFinderPattern, topRight: PixelFinderPattern,
    bottomLeft: PixelFinderPattern, moduleSize: double): int[] {
    const ddx: double = topRight.x - topLeft.x
    const ddy: double = topRight.y - topLeft.y
    const distTR: double = Math.sqrt(ddx * ddx + ddy * ddy)
    const dbx: double = bottomLeft.x - topLeft.x
    const dby: double = bottomLeft.y - topLeft.y
    const distBL: double = Math.sqrt(dbx * dbx + dby * dby)
    const tltrModules: int = Math.round(distTR / moduleSize).toInt()
    const tlblModules: int = Math.round(distBL / moduleSize).toInt()
    let estimatedDim: int = (tltrModules + tlblModules) / 2 + 7
    const mod4: int = estimatedDim % 4
    if (mod4 === 0) estimatedDim++
    else if (mod4 === 2) estimatedDim--
    else if (mod4 === 3) estimatedDim += 2

    let baseVersion: int = (estimatedDim - 17) / 4
    if (baseVersion < 1) baseVersion = 1
    if (baseVersion > 40) baseVersion = 40

    const candidates: int[] = []
    // Try estimated version first, then expand outward ±1, ±2
    if (baseVersion >= 1 && baseVersion <= 40) candidates.push(baseVersion)
    for (let dv: int = 1; dv <= 2; dv++) {
        const lo: int = baseVersion - dv
        const hi: int = baseVersion + dv
        if (lo >= 1 && lo <= 40) candidates.push(lo)
        if (hi >= 1 && hi <= 40) candidates.push(hi)
    }
    return candidates
}

// ---------------------------------------------------------------------------
// Core decode attempts
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Finder pattern verification (7x7 expected pattern)
// ---------------------------------------------------------------------------

// Expected finder pattern: dark ring, light ring, dark core
const FINDER_PATTERN: boolean[][] = [
    [true,  true,  true,  true,  true,  true,  true],
    [true,  false, false, false, false, false, true],
    [true,  false, true,  true,  true,  false, true],
    [true,  false, true,  true,  true,  false, true],
    [true,  false, true,  true,  true,  false, true],
    [true,  false, false, false, false, false, true],
    [true,  true,  true,  true,  true,  true,  true],
]

function scoreFinderPatternMatch(grid: boolean[][], startRow: int, startCol: int): int {
    let match: int = 0
    for (let r: int = 0; r < 7; r++) {
        for (let c: int = 0; c < 7; c++) {
            const gr: int = startRow + r
            const gc: int = startCol + c
            if (gr >= 0 && gr < grid.length && gc >= 0 && gc < grid[0].length) {
                if (grid[gr][gc] === FINDER_PATTERN[r][c]) match++
            }
        }
    }
    return match
}

// Score 7x7 FP pattern match directly from the grayscale buffer.
// Samples pixels at module positions around the FP center and compares to FINDER_PATTERN.
// Real FPs score 40+/49, false FPs in the data area score ~25/49 (random).
function scorePixelFPMatch(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    cx: double, cy: double, moduleSize: double): int {
    const bufferLen: int = buffer.length()
    let match: int = 0
    for (let r: int = 0; r < 7; r++) {
        for (let c: int = 0; c < 7; c++) {
            const px: int = Math.round(cx + (c - 3).toDouble() * moduleSize).toInt()
            const py: int = Math.round(cy + (r - 3).toDouble() * moduleSize).toInt()
            if (px >= 0 && px < width && py >= 0 && py < height) {
                const off: int = py * stride + px
                if (off >= 0 && off < bufferLen) {
                    const dark: boolean = readPixel(buffer, off) <= thresh
                    if (dark === FINDER_PATTERN[r][c]) match++
                }
            }
        }
    }
    return match
}

// Score timing pattern match. Returns number of correctly alternating bits.
// Horizontal timing: row 6, cols 8 to (dimension-9), alternating dark/light starting with dark.
// Vertical timing: col 6, rows 8 to (dimension-9), alternating dark/light starting with dark.
// Max score = 2 * (dimension - 16) for both horizontal and vertical.
function scoreTimingPattern(grid: boolean[][], dimension: int): int {
    let match: int = 0
    const timingEnd: int = dimension - 8
    // Horizontal timing at row 6
    for (let c: int = 8; c < timingEnd; c++) {
        const expected: boolean = (c % 2) === 0
        if (grid[6][c] === expected) match++
    }
    // Vertical timing at col 6
    for (let r: int = 8; r < timingEnd; r++) {
        const expected: boolean = (r % 2) === 0
        if (grid[r][6] === expected) match++
    }
    return match
}

// Score alignment pattern match at the expected position.
// The AP is a 5x5 concentric square: dark border, light ring, dark center.
// Returns number of matching bits out of 25.
function scoreAlignmentPattern(grid: boolean[][], dimension: int, apModule: int): int {
    if (apModule < 2 || apModule + 2 >= dimension) return 0
    const AP: boolean[][] = [
        [true,  true,  true,  true,  true],
        [true,  false, false, false, true],
        [true,  false, true,  false, true],
        [true,  false, false, false, true],
        [true,  true,  true,  true,  true],
    ]
    let match: int = 0
    for (let r: int = 0; r < 5; r++) {
        for (let c: int = 0; c < 5; c++) {
            const gr: int = apModule - 2 + r
            const gc: int = apModule - 2 + c
            if (grid[gr][gc] === AP[r][c]) match++
        }
    }
    return match
}

// Sample a grid using a perspective transform with a given sub-pixel offset.
// For small module sizes (< 5px), uses area-based sampling for robustness.
// For larger modules, uses bilinear interpolation for accuracy.
function sampleGridWithTransform(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    transform: PerspectiveTransform, dimension: int, moduleSize: double,
    dx: double, dy: double): boolean[][] {
    const pt: double[] = [0.0, 0.0]
    const grid: boolean[][] = []
    for (let row: int = 0; row < dimension; row++) {
        const gridRow: boolean[] = []
        for (let col: int = 0; col < dimension; col++) {
            transform.transformPoint(col.toDouble() + 0.5 + dx, row.toDouble() + 0.5 + dy, pt)
            gridRow.push(sampleModuleNearest(buffer, width, height, stride, thresh, pt[0], pt[1]))
        }
        grid.push(gridRow)
    }
    return grid
}

// Combined grid quality score: FP match + timing pattern match.
// FP match max = 147 (3 * 49). Timing max = 2 * (dimension - 16).
// Timing is weighted 3x because it's a much more sensitive alignment indicator.
function combinedGridScore(grid: boolean[][], dimension: int): int {
    const fp: int = scoreFinderPatternMatch(grid, 0, 0) +
        scoreFinderPatternMatch(grid, 0, dimension - 7) +
        scoreFinderPatternMatch(grid, dimension - 7, 0)
    const timing: int = scoreTimingPattern(grid, dimension)
    return fp + timing * 3
}

// Sample grid at multiple thresholds and take majority vote per module.
// JPEG compression artifacts cause threshold-dependent flips in the data area.
// By sampling at several thresholds and voting, ambiguous modules are resolved correctly.
function sampleGridWithConsensus(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    transform: PerspectiveTransform, dimension: int, moduleSize: double): boolean[][] {
    const offsets: int[] = [-25, -15, -10, 0, 10, 15, 25]
    const grids: boolean[][][] = []
    for (let oi: int = 0; oi < offsets.length; oi++) {
        const t: int = thresh + offsets[oi]
        if (t < 1 || t > 254) continue
        grids.push(sampleGridWithTransform(buffer, width, height, stride, t,
            transform, dimension, moduleSize, 0.0, 0.0))
    }
    if (grids.length <= 1) return grids.length === 1 ? grids[0] : sampleGridWithTransform(
        buffer, width, height, stride, thresh, transform, dimension, moduleSize, 0.0, 0.0)
    const half: int = grids.length / 2
    const result: boolean[][] = []
    for (let row: int = 0; row < dimension; row++) {
        const resultRow: boolean[] = []
        for (let col: int = 0; col < dimension; col++) {
            let count: int = 0
            for (let gi: int = 0; gi < grids.length; gi++) {
                if (grids[gi][row][col]) count++
            }
            resultRow.push(count > half)
        }
        result.push(resultRow)
    }
    return result
}

// Try multiple sub-pixel offsets and return the grid with the best combined score.
// Uses both FP match and timing pattern match for more sensitive alignment detection.
function sampleGridWithBestAlignment(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    transform: PerspectiveTransform, dimension: int, moduleSize: double): boolean[][] {
    const PERFECT_FP: int = 147  // 3 finder patterns * 49 pixels each
    const PERFECT_TIMING: int = 2 * (dimension - 16)  // horizontal + vertical
    const PERFECT_SCORE: int = PERFECT_FP + PERFECT_TIMING * 3
    // First try with no offset
    let bestGrid: boolean[][] = sampleGridWithTransform(buffer, width, height, stride, thresh,
        transform, dimension, moduleSize, 0.0, 0.0)
    let bestScore: int = combinedGridScore(bestGrid, dimension)
    if (bestScore >= PERFECT_SCORE) return bestGrid
    // Grid already very good (>90%) — sub-pixel search unlikely to help
    if (bestScore * 10 >= PERFECT_SCORE * 9) return bestGrid

    // Try sub-pixel offsets to find better alignment.
    // With nearest-neighbor sampling, offsets of ±0.5 pixel matter most.
    const offsets: double[] = [-1.0, -0.5, 0.5, 1.0]
    for (let oi: int = 0; oi < offsets.length; oi++) {
        for (let oj: int = 0; oj < offsets.length; oj++) {
            const grid: boolean[][] = sampleGridWithTransform(buffer, width, height, stride, thresh,
                transform, dimension, moduleSize, offsets[oi], offsets[oj])
            const score: int = combinedGridScore(grid, dimension)
            if (score > bestScore) {
                bestScore = score
                bestGrid = grid
                if (bestScore >= PERFECT_SCORE) return bestGrid
            }
        }
    }

    return bestGrid
}

// Find optimal FP positions by searching for minimum format info Hamming distance.
// FP centers can be 2-4 pixels off in low-resolution images. This search compensates
// by trying small adjustments to TL and TR positions, scoring by format info validity.
// Uses an affine approximation (no PerspectiveTransform allocation) for speed.
function findBestFPPositionsByFormatInfo(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    tl: PixelFinderPattern, tr: PixelFinderPattern, bl: PixelFinderPattern,
    dimension: int): double[] {
    // Precompute all 32 valid format info codewords (BCH-encoded, XOR-masked)
    const validCW: int[] = []
    for (let data: int = 0; data < 32; data++) {
        let rem: int = data
        for (let i: int = 0; i < 10; i++)
            rem = (rem << 1) ^ ((rem >>> 9) * 0x537)
        validCW.push(((data << 10) | rem) ^ 0x5412)
    }

    const invDimMinus7: double = 1.0 / (dimension - 7).toDouble()

    // Module coordinate fractions for 15 format info positions (relative to TL FP center at module 3).
    // Grid indexing: grid[row][col]. Format info from decodeFormatInfo:
    //   bits 0-5: grid[i][8]    → col=8, row=0..5
    //   bit  6:   grid[7][8]    → col=8, row=7
    //   bit  7:   grid[8][8]    → col=8, row=8
    //   bit  8:   grid[8][7]    → col=7, row=8
    //   bits 9-14: grid[8][14-i] → col=5..0, row=8
    // colFrac = (col+0.5-3.5)/dim7, rowFrac = (row+0.5-3.5)/dim7
    const colF: double[] = [5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 4.0, 2.0, 1.0, 0.0, -1.0, -2.0, -3.0]
    const rowF: double[] = [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 4.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0]

    const dimMinus3: double = dimension - 3.5
    const searchRange: int = 5
    let bestDist: int = 100
    let bestTLx: double = tl.x
    let bestTLy: double = tl.y
    let bestTRx: double = tr.x
    let bestTRy: double = tr.y
    let foundPerfect: boolean = false

    // Reusable transform point buffer (function-scoped, reused across all nested loop iterations)
    let pt: double[] = [0.0, 0.0]

    for (let dxTL: int = -searchRange; dxTL <= searchRange && !foundPerfect; dxTL++) {
        const tlX: double = tl.x + dxTL.toDouble()
        const dxV: double = bl.x - tlX
        for (let dyTL: int = -searchRange; dyTL <= searchRange; dyTL++) {
            const tlY: double = tl.y + dyTL.toDouble()
            const dyV: double = bl.y - tlY
            for (let dxTR: int = -searchRange; dxTR <= searchRange; dxTR++) {
                const trX: double = tr.x + dxTR.toDouble()
                const dxH: double = trX - tlX
                for (let dyTR: int = -searchRange; dyTR <= searchRange; dyTR++) {
                    const trY: double = tr.y + dyTR.toDouble()
                    const dyH: double = trY - tlY

                    // Sample 15 format info bits using full perspective transform (matches actual grid sampling).
                    // The affine approximation is fast but causes 1-2 pixel errors far from TL.
                    const brX_t: double = trX + bl.x - tlX
                    const brY_t: double = trY + bl.y - tlY
                    const t: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                        3.5, 3.5, dimMinus3, 3.5, dimMinus3, dimMinus3, 3.5, dimMinus3,
                        tlX, tlY, trX, trY, brX_t, brY_t, bl.x, bl.y)
                    let bits: int = 0
                    for (let bi: int = 0; bi < 15; bi++) {
                        t.transformPoint(colF[bi] + 3.5, rowF[bi] + 3.5, pt)
                        const ix: int = Math.floor(pt[0]).toInt()
                        const iy: int = Math.floor(pt[1]).toInt()
                        if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                            if (readPixel(buffer, iy * stride + ix) <= thresh)
                                bits |= 1 << bi
                        }
                    }

                    // Min Hamming distance to any valid codeword
                    let minDist: int = 100
                    for (let ci: int = 0; ci < 32; ci++) {
                        let xor: int = bits ^ validCW[ci]
                        let dist: int = 0
                        for (let b: int = 0; b < 15; b++) {
                            if ((xor & 1) != 0) dist++
                            xor >>= 1
                        }
                        if (dist < minDist) minDist = dist
                    }

                    if (minDist < bestDist) {
                        bestDist = minDist
                        bestTLx = tlX
                        bestTLy = tlY
                        bestTRx = trX
                        bestTRy = trY
                        if (minDist == 0) {
                            // Found perfect format info for bits1. Now search BL independently
                            // using bits2 (near BL side) for additional refinement.
                            foundPerfect = true
                        }
                    }
                }
            }
        }
    }

    // Stage 2: With best TL+TR fixed, search BL independently for best bits2 match.
    // This handles BL position errors that cause data area misalignment.
    let blBestDist: int = 100
    let blBestX: double = bl.x
    let blBestY: double = bl.y
    const blSearchRange: int = 4
    const brX_stage2: double = bestTRx + bl.x - bestTLx
    const brY_stage2: double = bestTRy + bl.y - bestTLy
    for (let dxBL: int = -blSearchRange; dxBL <= blSearchRange; dxBL++) {
        for (let dyBL: int = -blSearchRange; dyBL <= blSearchRange; dyBL++) {
            const blX: double = bl.x + dxBL.toDouble()
            const blY: double = bl.y + dyBL.toDouble()
            const brX: double = bestTRx + blX - bestTLx
            const brY: double = bestTRy + blY - bestTLy
            // Create perspective transform with best TL, TR, candidate BL
            const t: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                3.5, 3.5, dimMinus3, 3.5, dimMinus3, dimMinus3, 3.5, dimMinus3,
                bestTLx, bestTLy, bestTRx, bestTRy, brX, brY, blX, blY)
            // Sample bits2: 8 horizontal + 7 vertical at TR/BL side
            let bits2: int = 0
            // Horizontal: row 8, columns dim-1..dim-8 (grid[8][dim-1-i] for i=0..7)
            for (let i: int = 0; i <= 7; i++) {
                t.transformPoint((dimension - 1 - i).toDouble() + 0.5, 8.5, pt)
                const ix: int = Math.floor(pt[0]).toInt()
                const iy: int = Math.floor(pt[1]).toInt()
                if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                    if (readPixel(buffer, iy * stride + ix) <= thresh)
                        bits2 |= 1 << i
                }
            }
            // Vertical: column 8, rows dim-15..dim-1 (grid[dim-15+i][8] for i=8..14)
            for (let i: int = 8; i <= 14; i++) {
                t.transformPoint(8.5, (dimension - 15 + i).toDouble() + 0.5, pt)
                const ix: int = Math.floor(pt[0]).toInt()
                const iy: int = Math.floor(pt[1]).toInt()
                if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                    if (readPixel(buffer, iy * stride + ix) <= thresh)
                        bits2 |= 1 << i
                }
            }
            // Min Hamming distance for bits2
            let minDist2: int = 100
            for (let ci: int = 0; ci < 32; ci++) {
                let xor: int = bits2 ^ validCW[ci]
                let dist: int = 0
                for (let b: int = 0; b < 15; b++) {
                    if ((xor & 1) != 0) dist++
                    xor >>= 1
                }
                if (dist < minDist2) minDist2 = dist
            }
            if (minDist2 < blBestDist) {
                blBestDist = minDist2
                blBestX = blX
                blBestY = blY
            }
        }
    }
    if (blBestDist < 100 && (blBestX !== bl.x || blBestY !== bl.y)) {
        if (QR_DEBUG) {
            console.log("[QR-DECODE] Format-info BL search: best dist2=" + blBestDist.toString() + " at BL=(" + blBestX.toFixed(1) + "," + blBestY.toFixed(1) + ")")
        }
    }

    // Stage 3: Refine TL position by maximizing timing pattern match.
    // Timing pattern covers the full grid and is the best overall alignment indicator.
    let timingBestScore: int = -1
    let timingBestTLx: double = bestTLx
    let timingBestTLy: double = bestTLy
    for (let dxTL: int = -2; dxTL <= 2; dxTL++) {
        for (let dyTL: int = -2; dyTL <= 2; dyTL++) {
            const tlx: double = bestTLx + dxTL.toDouble()
            const tly: double = bestTLy + dyTL.toDouble()
            const brx: double = bestTRx + blBestX - tlx
            const bry: double = bestTRy + blBestY - tly
            const t: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                3.5, 3.5, dimMinus3, 3.5, dimMinus3, dimMinus3, 3.5, dimMinus3,
                tlx, tly, bestTRx, bestTRy, brx, bry, blBestX, blBestY)
            // Score timing at row 6 and column 6
            let score: int = 0
            for (let c: int = 0; c < dimension; c++) {
                t.transformPoint(c.toDouble() + 0.5, 6.5, pt)
                const ix: int = Math.floor(pt[0]).toInt()
                const iy: int = Math.floor(pt[1]).toInt()
                if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                    const expected: boolean = (c & 1) === 1
                    if ((readPixel(buffer, iy * stride + ix) <= thresh) === expected) score++
                }
            }
            for (let r: int = 0; r < dimension; r++) {
                t.transformPoint(6.5, r.toDouble() + 0.5, pt)
                const ix: int = Math.floor(pt[0]).toInt()
                const iy: int = Math.floor(pt[1]).toInt()
                if (ix >= 0 && ix < width && iy >= 0 && iy < height) {
                    const expected: boolean = (r & 1) === 1
                    if ((readPixel(buffer, iy * stride + ix) <= thresh) === expected) score++
                }
            }
            if (score > timingBestScore) {
                timingBestScore = score
                timingBestTLx = tlx
                timingBestTLy = tly
            }
        }
    }
    if (timingBestScore >= 0 && (timingBestTLx !== bestTLx || timingBestTLy !== bestTLy)) {
        if (QR_DEBUG) {
            console.log("[QR-DECODE] Format-info timing refinement: TL=(" + bestTLx.toFixed(1) + "," + bestTLy.toFixed(1) + ")->(" + timingBestTLx.toFixed(1) + "," + timingBestTLy.toFixed(1) + ") timing=" + timingBestScore.toString() + "/" + (dimension * 2).toString())
        }
        bestTLx = timingBestTLx
        bestTLy = timingBestTLy
    }

    if (QR_DEBUG) {
        console.log("[QR-DECODE] Format-info search: best dist=" + bestDist.toString() + " at TL=(" + bestTLx.toFixed(1) + "," + bestTLy.toFixed(1) + ") TR=(" + bestTRx.toFixed(1) + "," + bestTRy.toFixed(1) + ") BL=(" + blBestX.toFixed(1) + "," + blBestY.toFixed(1) + ")")
    }
    return [bestTLx, bestTLy, bestTRx, bestTRy, blBestX, blBestY]
}

// Dump grid for diagnostics. Full dump for small grids or high FP match.
function dumpGridDiagnostic(grid: boolean[][], label: string): void {
    const dim: int = grid.length
    const tl: int = scoreFinderPatternMatch(grid, 0, 0)
    const tr: int = dim >= 14 ? scoreFinderPatternMatch(grid, 0, dim - 7) : -1
    const bl: int = dim >= 14 ? scoreFinderPatternMatch(grid, dim - 7, 0) : -1
    const totalFP: int = tl + (tr >= 0 ? tr : 0) + (bl >= 0 ? bl : 0)
    const timing: int = scoreTimingPattern(grid, dim)
    const timingMax: int = dim >= 14 ? 2 * (dim - 16) : 0
    // Full dump when FP match is high (likely correct version) or grid is small
    const fullDump: boolean = dim <= 30 || totalFP >= 140
    const rows: int = fullDump ? dim : (dim > 9 ? 9 : dim)
    const cols: int = fullDump ? dim : (grid[0].length > 9 ? 9 : grid[0].length)
    let dump: string = label + " (" + rows.toString() + "x" + cols.toString() + "):\n"
    for (let r: int = 0; r < rows; r++) {
        let row: string = ""
        for (let c: int = 0; c < cols; c++) {
            row += grid[r][c] ? "1" : "0"
        }
        dump += row + "\n"
    }
    dump += "FP match: TL=" + tl.toString() + "/49 TR=" + tr.toString() + "/49 BL=" + bl.toString() + "/49"
    if (timingMax > 0) dump += " timing=" + timing.toString() + "/" + timingMax.toString()
    if (QR_DEBUG) {
        console.log("[QR-DECODE] " + dump)
    }
}

// Decode using hybrid-binarized BitMatrix (ZXing-style pipeline).
function tryDecodeWithBitMatrix(matrix: BitMatrix, maxTriples: int): QrDecoderResult {
    const softPatterns: PixelFinderPattern[] = []
    const patterns: PixelFinderPattern[] = findFinderPatternsFromBitMatrix(matrix, softPatterns)
    console.log("[QR-HYBRID] found " + patterns.length.toString() + " strict + " + softPatterns.length.toString() + " soft patterns in " + matrix.width.toString() + "x" + matrix.height.toString())

    if (patterns.length < 3) {
        throw new Error("Found " + patterns.length.toString() + " finder patterns, need 3")
    }

    const triples: PixelFinderPattern[][] = getCandidateTriples(patterns, maxTriples)
    let lastError: Error = new Error("no triples")
    for (let ti: int = 0; ti < triples.length; ti++) {
        try {
            return tryDecodeTripleFromBitMatrix(matrix, triples[ti])
        } catch (e) {
            lastError = e
        }
    }
    throw lastError
}

// Decode a specific triple from a BitMatrix using nearest-neighbor sampling.
function tryDecodeTripleFromBitMatrix(matrix: BitMatrix, triple: PixelFinderPattern[]): QrDecoderResult {
    const ordered: PixelFinderPattern[] = orderPixelFinderPatterns(triple)
    const topLeft: PixelFinderPattern = ordered[0]
    const topRight: PixelFinderPattern = ordered[1]
    const bottomLeft: PixelFinderPattern = ordered[2]

    const msDetected: double = (topLeft.moduleSize + topRight.moduleSize + bottomLeft.moduleSize) / 3.0
    const candidates: int[] = estimateVersionCandidates(topLeft, topRight, bottomLeft, msDetected)

    const ddxTR: double = topRight.x - topLeft.x
    const ddyTR: double = topRight.y - topLeft.y
    const distTR: double = Math.sqrt(ddxTR * ddxTR + ddyTR * ddyTR)
    const ddxBL: double = bottomLeft.x - topLeft.x
    const ddyBL: double = bottomLeft.y - topLeft.y
    const distBL: double = Math.sqrt(ddxBL * ddxBL + ddyBL * ddyBL)

    const brX: double = topRight.x + bottomLeft.x - topLeft.x
    const brY: double = topRight.y + bottomLeft.y - topLeft.y

    console.log("[QR-HYBRID] TL=(" + topLeft.x.toFixed(1) + "," + topLeft.y.toFixed(1) +
        ") TR=(" + topRight.x.toFixed(1) + "," + topRight.y.toFixed(1) +
        ") BL=(" + bottomLeft.x.toFixed(1) + "," + bottomLeft.y.toFixed(1) +
        ") ms=" + msDetected.toFixed(2) + " candidates=V" + candidates.join(",V"))

    let lastError: Error = new Error("no candidates")
    for (let ci: int = 0; ci < candidates.length; ci++) {
        const version: int = candidates[ci]
        const dimension: int = version * 4 + 17

        // ZXing order: try AP transform FIRST for V2+, then no-AP fallback.
        if (version >= 2) {
            const alignPos: int[] = getAlignmentPatternPositions(version)
            const apModule: int = alignPos[alignPos.length - 1]
            const msFromDist: double = ((distTR + distBL) / 2.0) / (dimension - 7).toDouble()

            const apEstX: double = topLeft.x + (topRight.x - topLeft.x) * apModule.toDouble() / (dimension - 1).toDouble() +
                (bottomLeft.x - topLeft.x) * apModule.toDouble() / (dimension - 1).toDouble()
            const apEstY: double = topLeft.y + (topRight.y - topLeft.y) * apModule.toDouble() / (dimension - 1).toDouble() +
                (bottomLeft.y - topLeft.y) * apModule.toDouble() / (dimension - 1).toDouble()

            const ap: double[] = findAlignmentInBitMatrix(matrix, apEstX, apEstY, msFromDist)
            if (ap[0] >= 0) {
                const dimMinusThree: double = dimension - 3.5
                const apSourceCoord: double = dimMinusThree - 3.0
                const apXform: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                    3.5, 3.5, dimMinusThree, 3.5, apSourceCoord, apSourceCoord, 3.5, dimMinusThree,
                    topLeft.x, topLeft.y, topRight.x, topRight.y, ap[0], ap[1], bottomLeft.x, bottomLeft.y
                )
                try {
                    const grid: boolean[][] = sampleGridFromBitMatrix(matrix, apXform, dimension)
                    dumpGridDiagnostic(grid, "HYBRID V" + version.toString() + "+AP")
                    const result: QrDecoderResult = tryDecodeGrid(grid, dimension)
                    if (result.text.length > 0) return result
                } catch (e) { lastError = e }
            }
        }

                // BR search: try 25 positions, decode each (compensates for perspective).
        const brRange: int = (matrix.width < 400 ? 6 : Math.round(matrix.width.toDouble() / 40.0).toInt()).toInt()
        for (let brDx: int = -brRange; brDx <= brRange; brDx += Math.max(3, brRange / 2).toInt()) {
            for (let brDy: int = -brRange; brDy <= brRange; brDy += Math.max(3, brRange / 2).toInt()) {
                const tryBrX: double = brX + brDx.toDouble()
                const tryBrY: double = brY + brDy.toDouble()
                const t: PerspectiveTransform = PerspectiveTransform.quadToQuad(3.5, 3.5,
                    dimension - 3.5, 3.5, dimension - 3.5, dimension - 3.5, 3.5, dimension - 3.5,
                    topLeft.x, topLeft.y, topRight.x, topRight.y, tryBrX, tryBrY, bottomLeft.x, bottomLeft.y)
                const g: boolean[][] = sampleGridFromBitMatrix(matrix, t, dimension)
                try {
                    const r: QrDecoderResult = tryDecodeGrid(g, dimension)
                    if (r.text.length > 0) {
                        dumpGridDiagnostic(g, "HYBRID V" + version.toString() + " BR=" + tryBrX.toFixed(1) + "," + tryBrY.toFixed(1) + ")")
                        return r
                    }
                } catch (e2) { lastError = e2 }
            }
        }
        // Fallback: try default BR position
    }
    throw lastError
}

// Find alignment pattern in BitMatrix using ZXing-style cross-based search.
function findAlignmentInBitMatrix(matrix: BitMatrix, estX: double, estY: double, moduleSize: double): double[] {
    const sr: int = Math.round(moduleSize * 4).toInt()
    const ix: int = Math.round(estX).toInt()
    const iy: int = Math.round(estY).toInt()
    const maxAPSize: int = Math.round(moduleSize * 5).toInt()
    let bestX: double = -1.0, bestY: double = -1.0, bestScore: int = 0
    for (let dy: int = -sr; dy <= sr; dy++) {
        const cy: int = iy + dy
        if (cy < 0 || cy >= matrix.height) continue
        let st: int[] = [0, 0, 0, 0, 0], cs: int = 0
        let xLo: int = (ix - sr > 0 ? ix - sr : 0)
        let xHi: int = (ix + sr + 1 < matrix.width ? ix + sr + 1 : matrix.width)
        for (let x: int = xLo; x < xHi; x++) {
            const d: boolean = matrix.get(x, cy)
            if (d) { if (cs % 2 === 1) cs++; if (cs <= 4) st[cs]++ }
            else {
                if (cs === 0 && st[0] === 0) continue
                if (cs % 2 === 0) {
                    if (cs === 4) {
                        const tot: int = st[0] + st[1] + st[2] + st[3] + st[4]
                        if (tot >= 5 && tot <= maxAPSize) {
                            const ms: double = tot.toDouble() / 5.0
                            const mv: double = ms / 2.0
                            if (Math.abs(ms - st[0].toDouble()) <= mv && Math.abs(ms - st[1].toDouble()) <= mv &&
                                Math.abs(ms - st[2].toDouble()) <= mv && Math.abs(ms - st[3].toDouble()) <= mv &&
                                Math.abs(ms - st[4].toDouble()) <= mv) {
                                const cx: double = x.toDouble() - st[4] - st[3] - st[2] / 2.0
                                // Vertical cross-check
                                let vst: int[] = [0, 0, 0, 0, 0], vcs: int = 0
                                const acx: int = Math.round(cx).toInt()
                                let vsr: int = Math.round(moduleSize * 2.0).toInt()
                                let yLo: int = (cy - vsr > 0 ? cy - vsr : 0)
                                let yHi: int = (cy + vsr + 1 < matrix.height ? cy + vsr + 1 : matrix.height)
                                for (let y2: int = yLo; y2 < yHi; y2++) {
                                    const vd: boolean = matrix.get(acx, y2)
                                    if (vd) { if (vcs % 2 === 1) vcs++; if (vcs <= 4) vst[vcs]++ }
                                    else {
                                        if (vcs === 0 && vst[0] === 0) continue
                                        if (vcs % 2 === 0) {
                                            if (vcs === 4) {
                                                const vtot: int = vst[0] + vst[1] + vst[2] + vst[3] + vst[4]
                                                if (vtot >= 5 && vtot <= maxAPSize) {
                                                    const vms: double = vtot.toDouble() / 5.0
                                                    const vmv: double = vms / 2.0
                                                    if (Math.abs(vms - vst[0].toDouble()) <= vmv && Math.abs(vms - vst[1].toDouble()) <= vmv &&
                                                        Math.abs(vms - vst[2].toDouble()) <= vmv && Math.abs(vms - vst[3].toDouble()) <= vmv &&
                                                        Math.abs(vms - vst[4].toDouble()) <= vmv) {
                                                        const cy2: double = y2.toDouble() - vst[4] - vst[3] - vst[2] / 2.0
                                                        const score: int = Math.round(5.0 - Math.abs(cx - estX) / (ms / 2.0)).toInt() + Math.round(5.0 - Math.abs(cy2 - estY) / (ms / 2.0)).toInt()
                                                        if (score > bestScore) {
                                                            bestScore = score; bestX = (cx + acx.toDouble()) / 2.0; bestY = (cy2 + cy.toDouble()) / 2.0
                                                        }
                                                        break
                                                    }
                                                }
                                            }
                                            vst = [vst[2], vst[3], vst[4], 1, 0]; vcs = 3
                                        } else { vst[vcs]++ }
                                    }
                                }
                            }
                        }
                        st = [st[2], st[3], st[4], 1, 0]; cs = 3
                    } else { cs++; st[cs]++ }
                } else { st[cs]++ }
            }
        }
    }
    if (QR_DEBUG) {
        console.log("[QR-AP] res=(" + bestX.toFixed(1) + "," + bestY.toFixed(1) + ") score=" + bestScore.toString())
    }
    return bestScore > 0 ? [bestX, bestY] : [-1.0, -1.0]
}

// Score a potential AP center in a BitMatrix (5x5 concentric pattern).
function scoreAPInBitMatrix(matrix: BitMatrix, cx: int, cy: int, moduleSize: double): int {
    if (moduleSize < 2.0) return 0
    let score: int = 0
    const step: double = moduleSize / 2.0
    for (let dy: int = -2; dy <= 2; dy++) {
        for (let dx: int = -2; dx <= 2; dx++) {
            const px: int = Math.round(cx.toDouble() + dx.toDouble() * step).toInt()
            const py: int = Math.round(cy.toDouble() + dy.toDouble() * step).toInt()
            if (px < 0 || py < 0 || px >= matrix.width || py >= matrix.height) return 0
            const isDark: boolean = matrix.get(px, py)
            const absDx: int = dx < 0 ? -dx : dx
            const absDy: int = dy < 0 ? -dy : dy
            const maxD: int = absDx > absDy ? absDx : absDy
            const expectDark: boolean = maxD === 0 || maxD === 2
            if (isDark === expectDark) score++
        }
    }
    return score
}

// Attempt to decode using a specific triple of finder patterns and version.
function tryDecodeWithTriple(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    triple: PixelFinderPattern[], interrupter: Interrupter | undefined): QrDecoderResult {
    const ordered: PixelFinderPattern[] = orderPixelFinderPatterns(triple)
    const topLeft: PixelFinderPattern = ordered[0]
    const topRight: PixelFinderPattern = ordered[1]
    const bottomLeft: PixelFinderPattern = ordered[2]

    const msDetected: double = (topLeft.moduleSize + topRight.moduleSize + bottomLeft.moduleSize) / 3.0
    const candidates: int[] = estimateVersionCandidates(topLeft, topRight, bottomLeft, msDetected)

    // Compute finder distances for distance-based module size
    const ddxTR: double = topRight.x - topLeft.x
    const ddyTR: double = topRight.y - topLeft.y
    const distTR: double = Math.sqrt(ddxTR * ddxTR + ddyTR * ddyTR)
    const ddxBL: double = bottomLeft.x - topLeft.x
    const ddyBL: double = bottomLeft.y - topLeft.y
    const distBL: double = Math.sqrt(ddxBL * ddxBL + ddyBL * ddyBL)

    if (QR_DEBUG) {
        console.log("[QR-DECODE] TL=(" + topLeft.x.toFixed(1) + "," + topLeft.y.toFixed(1) + ") TR=(" + topRight.x.toFixed(1) + "," + topRight.y.toFixed(1) + ") BL=(" + bottomLeft.x.toFixed(1) + "," + bottomLeft.y.toFixed(1) + ") ms=" + msDetected.toFixed(2) + " distTR=" + distTR.toFixed(1) + " distBL=" + distBL.toFixed(1) + " candidates=V" + candidates.join(",V"))
    }

    const brX: double = topRight.x + bottomLeft.x - topLeft.x
    const brY: double = topRight.y + bottomLeft.y - topLeft.y

    // Try grid sampling at the main threshold and shifted ones
    const threshOffsets: int[] = [0, 20, -20]

    let cachedHybridMatrix: BitMatrix | null = null
    let lastError: Error = new Error("no candidates")
    for (let ci: int = 0; ci < candidates.length; ci++) {
        if (shouldStop(interrupter)) throw new Error("interrupted")
        const version: int = candidates[ci]
        const dimension: int = version * 4 + 17
        // Use distance-based module size for this version — more accurate than local finder detection
        const msFromDist: double = ((distTR + distBL) / 2.0) / (dimension - 7).toDouble()

        // Try with alignment pattern (version 2+)
        if (version >= 2) {
            const alignPos: int[] = getAlignmentPatternPositions(version)
            const apModule: int = alignPos[alignPos.length - 1]
            const ap: PixelFinderPattern = findAlignmentPattern(buffer, width, height, stride, thresh,
                topLeft, topRight, bottomLeft, msFromDist, dimension, apModule)

            if (ap.x >= 0.0 && ap.y >= 0.0) {
                // Match ZXing Detector.createTransform: when AP found, source BR = dimension - 6.5 (= apModule + 0.5).
                // Source points: TL=(3.5,3.5), TR=(dim-3.5,3.5), BR=(apModule+0.5, apModule+0.5), BL=(3.5,dim-3.5)
                const dimMinusThree: double = dimension - 3.5
                const apSourceCoord: double = dimMinusThree - 3.0
                const transform: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                    3.5, 3.5, dimMinusThree, 3.5, apSourceCoord, apSourceCoord, 3.5, dimMinusThree,
                    topLeft.x, topLeft.y, topRight.x, topRight.y, ap.x, ap.y, bottomLeft.x, bottomLeft.y
                )

                for (let ti: int = 0; ti < threshOffsets.length; ti++) {
                    const t: int = thresh + threshOffsets[ti]
                    if (t < 0 || t > 255) continue

                    const qrGrid: boolean[][] = sampleGridWithBestAlignment(
                        buffer, width, height, stride, t, transform, dimension, msFromDist)

                    // Validate AP: if grid at AP position doesn't match perfectly, also try no-AP transform.
                    // AP scores < 25 indicate the found AP position may be slightly off, causing
                    // the perspective transform to misalign the data area.
                    const apScore: int = scoreAlignmentPattern(qrGrid, dimension, apModule)
                    if (apScore < 25) {
                        // AP pattern is wrong — the found AP position is likely incorrect.
                        // Try the no-AP transform instead (uses estimated BR = TR + BL - TL).
                        const noApTransform: PerspectiveTransform = PerspectiveTransform.quadToQuad(
                            3.5, 3.5, dimension - 3.5, 3.5, dimension - 3.5, dimension - 3.5, 3.5, dimension - 3.5,
                            topLeft.x, topLeft.y, topRight.x, topRight.y, brX, brY, bottomLeft.x, bottomLeft.y
                        )
                        const noApGrid: boolean[][] = sampleGridWithBestAlignment(
                            buffer, width, height, stride, t, noApTransform, dimension, msFromDist)
                        const noApScore: int = scoreAlignmentPattern(noApGrid, dimension, apModule)
                        // Use whichever grid has better AP match
                        if (noApScore > apScore) {
                            dumpGridDiagnostic(noApGrid, "V" + version.toString() + "+noAP ms=" + msFromDist.toFixed(2) + " t=" + t.toString())
                            try {
                                const result: QrDecoderResult = tryDecodeGrid(noApGrid, dimension)
                                if (result.text.length > 0) return result
                            } catch (e) {
                                lastError = e
                            }
                        }
                    }

                    dumpGridDiagnostic(qrGrid, "V" + version.toString() + "+AP ms=" + msFromDist.toFixed(2) + " t=" + t.toString())

                    try {
                        const result: QrDecoderResult = tryDecodeGrid(qrGrid, dimension)
                        if (result.text.length > 0) {
                            return result
                        }
                    } catch (e) {
                        lastError = e
                    }
                }
            }
        }

        // Try without alignment pattern (straight perspective)
        const transform: PerspectiveTransform = PerspectiveTransform.quadToQuad(
            3.5, 3.5, dimension - 3.5, 3.5, dimension - 3.5, dimension - 3.5, 3.5, dimension - 3.5,
            topLeft.x, topLeft.y, topRight.x, topRight.y, brX, brY, bottomLeft.x, bottomLeft.y
        )

        for (let ti: int = 0; ti < threshOffsets.length; ti++) {
            const t: int = thresh + threshOffsets[ti]
            if (t < 0 || t > 255) continue

            const qrGrid: boolean[][] = sampleGridWithBestAlignment(
                buffer, width, height, stride, t, transform, dimension, msFromDist)
            dumpGridDiagnostic(qrGrid, "V" + version.toString() + " ms=" + msFromDist.toFixed(2) + " t=" + t.toString())

            try {
                const result: QrDecoderResult = tryDecodeGrid(qrGrid, dimension)
                if (result.text.length > 0) {
                    return result
                }
            } catch (e) {
                lastError = e
            }

            // Also try hybrid-binarized BitMatrix sampling (ZXing-style local thresholds).
            if (ti === threshOffsets.length - 1) {
                // On last threshold, also try sampling from hybrid-binarized image
                try {
                    if (cachedHybridMatrix === null) {
                        cachedHybridMatrix = hybridBinarize(buffer, width, height, stride)
                    }
                    const hybridGrid: boolean[][] = sampleGridFromBitMatrix(cachedHybridMatrix, transform, dimension)
                    dumpGridDiagnostic(hybridGrid, "HYBRID V" + version.toString() + " ms=" + msFromDist.toFixed(2))
                    const hybridResult: QrDecoderResult = tryDecodeGrid(hybridGrid, dimension)
                    if (hybridResult.text.length > 0) return hybridResult
                } catch (e2) {
                    lastError = e2
                }
            }
        }
    }
    if (QR_DEBUG) {
        console.log("[QR-DECODE] All candidates failed, trying consensus sampling")
    }
    // Final fallback: multi-threshold consensus sampling.
    for (let ci: int = 0; ci < candidates.length; ci++) {
        if (shouldStop(interrupter)) throw new Error("interrupted")
        const version: int = candidates[ci]
        const dimension: int = version * 4 + 17
        const msFromDist: double = ((distTR + distBL) / 2.0) / (dimension - 7).toDouble()
        const transform: PerspectiveTransform = PerspectiveTransform.quadToQuad(
            3.5, 3.5, dimension - 3.5, 3.5, dimension - 3.5, dimension - 3.5, 3.5, dimension - 3.5,
            topLeft.x, topLeft.y, topRight.x, topRight.y, brX, brY, bottomLeft.x, bottomLeft.y)
        const consGrid: boolean[][] = sampleGridWithConsensus(
            buffer, width, height, stride, thresh, transform, dimension, msFromDist)
        const consScore: int = combinedGridScore(consGrid, dimension)
        if (consScore >= 195) {
            dumpGridDiagnostic(consGrid, "consensus V" + version.toString() + " ms=" + msFromDist.toFixed(2))
        }
        if (QR_DEBUG) {
            console.log("[QR-DECODE] consensus V" + version.toString() + " score=" + consScore.toString())
        }
        try {
            const result: QrDecoderResult = tryDecodeGrid(consGrid, dimension)
            if (result.text.length > 0) return result
        } catch (e) {
            lastError = e
        }
    }
    throw lastError
}

// Attempt to decode using a specific threshold.
function tryDecodeWithThreshold(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
    maxTriples: int, interrupter: Interrupter | undefined): QrDecoderResult {
    let softPatterns: PixelFinderPattern[] = []
    const patterns: PixelFinderPattern[] = findPixelFinderPatterns(buffer, width, height, stride, thresh, softPatterns)
    if (QR_DEBUG) {
        console.log("[QR-SCAN] thresh=" + thresh.toString() + " found " + patterns.length.toString() + " strict + " + softPatterns.length.toString() + " soft patterns in " + width.toString() + "x" + height.toString())
    }
    if (patterns.length >= 3) {
        const ms: double = (patterns[0].moduleSize + patterns[1].moduleSize + patterns[2].moduleSize) / 3.0
        if (QR_DEBUG) {
            console.log("[QR-SCAN] moduleSize=" + ms.toFixed(1) + " patterns at (" + patterns[0].x.toFixed(0) + "," + patterns[0].y.toFixed(0) + ") (" + patterns[1].x.toFixed(0) + "," + patterns[1].y.toFixed(0) + ") (" + patterns[2].x.toFixed(0) + "," + patterns[2].y.toFixed(0) + ")")
        }
    }

    // Try strict-only triples first
    const triples: PixelFinderPattern[][] = getCandidateTriples(patterns, maxTriples)
    let lastError: Error = new Error("no triples")
    for (let ti: int = 0; ti < triples.length; ti++) {
        try {
            return tryDecodeWithTriple(buffer, width, height, stride, thresh, triples[ti], interrupter)
        } catch (e) {
            lastError = e
        }
    }

    // Fallback: try triples that include soft patterns (FPs that passed horizontal
    // cross-check but failed vertical/diagonal due to image blur/artifacts).
    // Only try triples containing at least one soft pattern (strict-only already tried above).
    if (softPatterns.length > 0) {
        // Log soft pattern positions
        let softInfo: string = ""
        for (let i: int = 0; i < softPatterns.length; i++) {
            if (i > 0) softInfo += " "
            softInfo += "(" + softPatterns[i].x.toFixed(0) + "," + softPatterns[i].y.toFixed(0) +
                " ms=" + softPatterns[i].moduleSize.toFixed(1) + " cnt=" + softPatterns[i].count.toString() + ")"
        }
        if (QR_DEBUG) {
            console.log("[QR-SCAN] soft patterns: " + softInfo)
        }

        // Combine strict + soft patterns, keeping soft FPs with count >= 1
        const allPatterns: PixelFinderPattern[] = []
        for (let i: int = 0; i < patterns.length; i++) allPatterns.push(patterns[i])
        for (let i: int = 0; i < softPatterns.length; i++) {
            if (softPatterns[i].count >= 1) allPatterns.push(softPatterns[i])
        }
        if (allPatterns.length >= 3) {
            const mixedTriples: PixelFinderPattern[][] = getCandidateTriples(allPatterns, maxTriples)
            for (let ti: int = 0; ti < mixedTriples.length; ti++) {
                const triple: PixelFinderPattern[] = mixedTriples[ti]
                // Skip pure-strict triples (already tried above)
                if (triple[0].strict && triple[1].strict && triple[2].strict) continue
                try {
                    // Refine soft FP positions using geometric estimation from strict FPs
                    const refined: PixelFinderPattern[] = refineSoftTriple(triple)
                    if (QR_DEBUG) {
                        console.log("[QR-SCAN] trying mixed triple: (" + refined[0].x.toFixed(0) + "," + refined[0].y.toFixed(0) +
                            " s=" + refined[0].strict.toString() + ") (" + refined[1].x.toFixed(0) + "," + refined[1].y.toFixed(0) +
                            " s=" + refined[1].strict.toString() + ") (" + refined[2].x.toFixed(0) + "," + refined[2].y.toFixed(0) +
                            " s=" + refined[2].strict.toString() + ")")
                    }
                    return tryDecodeWithTriple(buffer, width, height, stride, thresh, refined, interrupter)
                } catch (e) {
                    lastError = e
                }
            }
        }
    }

    throw lastError
}

// Refine a triple that contains soft FPs using geometric estimation.
// When two strict FPs define a known edge, the third (soft) FP's position
// is estimated from the perpendicular direction of that edge.
// This corrects the inaccurate Y coordinate of soft FPs (which comes from
// the row scan position rather than the actual FP center).
function refineSoftTriple(triple: PixelFinderPattern[]): PixelFinderPattern[] {
    // Order the triple to identify TL, TR, BL
    const ordered: PixelFinderPattern[] = orderPixelFinderPatterns(triple)
    const tl: PixelFinderPattern = ordered[0]
    const tr: PixelFinderPattern = ordered[1]
    const bl: PixelFinderPattern = ordered[2]

    // If BL is soft and TL/TR are strict, refine BL from geometry
    if (!bl.strict && tl.strict && tr.strict) {
        const dx: double = tr.x - tl.x
        const dy: double = tr.y - tl.y
        const dist: double = Math.sqrt(dx * dx + dy * dy)
        if (dist > 0.0) {
            // Perpendicular direction (90° CCW from TL→TR)
            const perpX: double = -dy / dist
            const perpY: double = dx / dist
            // BL = TL + perpendicular * dist (QR is square)
            const geoX: double = tl.x + perpX * dist
            const geoY: double = tl.y + perpY * dist
            // Only use if geometric estimate is near the soft FP (within 3*moduleSize)
            const softDist: double = Math.sqrt((bl.x - geoX) * (bl.x - geoX) + (bl.y - geoY) * (bl.y - geoY))
            if (softDist < 3.0 * bl.moduleSize) {
                const refined: PixelFinderPattern = {
                    x: geoX, y: geoY, moduleSize: bl.moduleSize,
                    count: bl.count, strict: true
                } as PixelFinderPattern
                if (QR_DEBUG) {
                    console.log("[QR-SCAN] refined soft BL (" + bl.x.toFixed(0) + "," + bl.y.toFixed(0) +
                        ") -> geo (" + geoX.toFixed(1) + "," + geoY.toFixed(1) + ") dist=" + softDist.toFixed(1))
                }
                return [tl, tr, refined]
            }
        }
    }

    // If TR is soft and TL/BL are strict, refine TR from geometry
    if (!tr.strict && tl.strict && bl.strict) {
        const dx: double = bl.x - tl.x
        const dy: double = bl.y - tl.y
        const dist: double = Math.sqrt(dx * dx + dy * dy)
        if (dist > 0.0) {
            // Perpendicular direction (90° CW from TL→BL)
            const perpX: double = dy / dist
            const perpY: double = -dx / dist
            const geoX: double = tl.x + perpX * dist
            const geoY: double = tl.y + perpY * dist
            const softDist: double = Math.sqrt((tr.x - geoX) * (tr.x - geoX) + (tr.y - geoY) * (tr.y - geoY))
            if (softDist < 3.0 * tr.moduleSize) {
                const refined: PixelFinderPattern = {
                    x: geoX, y: geoY, moduleSize: tr.moduleSize,
                    count: tr.count, strict: true
                } as PixelFinderPattern
                return [tl, refined, bl]
            }
        }
    }

    // No refinement possible, return ordered triple
    return ordered
}

// ---------------------------------------------------------------------------
// Inverted image helper
// ---------------------------------------------------------------------------

function invertGrayscaleBuffer(buffer: DirectBuffer, width: int, height: int, stride: int): DirectBuffer {
    const size: int = width * height
    const inverted: DirectBuffer = new DirectBuffer(size)
    const bufferLen: int = buffer.length()
    for (let y: int = 0; y < height; y++) {
        const srcOff: int = y * stride
        const dstOff: int = y * width
        for (let x: int = 0; x < width; x++) {
            const off: int = srcOff + x
            if (off < bufferLen) {
                inverted.writeInt8(dstOff + x, 255 - readPixel(buffer, off))
            }
        }
    }
    return inverted
}

// ---------------------------------------------------------------------------
// Upscale a grayscale buffer by 2x using bilinear interpolation.
function upscaleGrayscale2x(buffer: DirectBuffer, width: int, height: int, stride: int): DirectBuffer {
    const newW: int = width * 2
    const newH: int = height * 2
    const result: DirectBuffer = new DirectBuffer(newW * newH)
    const bufferLen: int = buffer.length()
    for (let y: int = 0; y < newH; y++) {
        const srcY: double = y.toDouble() / 2.0
        const srcYfloor: int = Math.floor(srcY).toInt()
        const srcY0: int = srcYfloor < height - 2 ? srcYfloor : height - 2
        const srcY1: int = srcY0 + 1
        const fy: double = srcY - srcY0.toDouble()
        const wfy: double = 1.0 - fy
        const dstOff: int = y * newW
        const srcOff0: int = srcY0 * stride
        const srcOff1: int = srcY1 * stride
        for (let x: int = 0; x < newW; x++) {
            const srcX: double = x.toDouble() / 2.0
            const srcXfloor: int = Math.floor(srcX).toInt()
            const srcX0: int = srcXfloor < width - 2 ? srcXfloor : width - 2
            const fx: double = srcX - srcX0.toDouble()
            const wfx: double = 1.0 - fx
            const off00: int = srcOff0 + srcX0
            const off10: int = off00 + 1
            const off01: int = srcOff1 + srcX0
            const off11: int = off01 + 1
            let v: double = 0.0
            if (off00 >= 0 && off11 < bufferLen) {
                v = (readPixel(buffer, off00)).toDouble() * wfx * wfy +
                    (readPixel(buffer, off10)).toDouble() * fx * wfy +
                    (readPixel(buffer, off01)).toDouble() * wfx * fy +
                    (readPixel(buffer, off11)).toDouble() * fx * fy
            } else if (off00 >= 0 && off00 < bufferLen) {
                v = (readPixel(buffer, off00)).toDouble()
            }
            result.writeInt8(dstOff + x, Math.round(v).toInt())
        }
    }
    return result
}

// ---------------------------------------------------------------------------
// Core grayscale scanner with multi-strategy retry
// ---------------------------------------------------------------------------

function shouldStop(interrupter: Interrupter | undefined): boolean {
    return interrupter !== undefined && interrupter.shallStop()
}

function scanFromGrayscale(buffer: DirectBuffer, width: int, height: int, threshold: int,
    stride: int, hints: DecodeHints | undefined, interrupter: Interrupter | undefined): QrDecoderResult | undefined {
    const actualStride: int = stride > 0 ? stride : width
    const effectiveHints: DecodeHints = hints !== undefined ? hints : new DecodeHints()
    const tryHarder: boolean = effectiveHints.tryHarder
    const shouldInvert: boolean = effectiveHints.alsoInverted
    const maxTriples: int = effectiveHints.maxTriples
    const maxRotations: int = effectiveHints.maxRotations

    // Compute threshold candidates
    const thresh: int = threshold < 0
        ? computeOtsuThreshold(buffer, width, height, actualStride, 4)
        : threshold
    const thresholds: int[] = [thresh]
    // Standard QR scanners use single threshold; we add limited offsets for uneven lighting
    const spread: int = effectiveHints.thresholdSpread
    let thresholdOffsets: int[] = []
    if (spread >= 30) { thresholdOffsets = [10, -10, 20, -20, 30, -30] }
    else if (spread >= 20) { thresholdOffsets = [10, -10, 20, -20] }
    else if (spread >= 10) { thresholdOffsets = [10, -10] }
    for (let i: int = 0; i < thresholdOffsets.length; i++) {
        const t: int = thresh + thresholdOffsets[i]
        if (t > 0 && t < 255 && t !== thresh) thresholds.push(t)
    }

    let lastError: Error = new Error("no threshold succeeded")
    const scanStart: double = Date.now()

    // Strategy 1: Try each threshold with normal (non-inverted) image.
    let fpFoundButDecodeFailed: boolean = false

    for (let ti: int = 0; ti < thresholds.length; ti++) {
        if (shouldStop(interrupter)) {
            console.error("[QR-PROFILE] interrupted in S1 after " + (Date.now() - scanStart).toString() + "ms")
            return undefined
        }
        const currentThresh: int = thresholds[ti]
        try {
            const r: QrDecoderResult = tryDecodeWithThreshold(buffer, width, height, actualStride, currentThresh, maxTriples, interrupter)
            console.error("[QR-PROFILE] S1 decode OK in " + (Date.now() - scanStart).toString() + "ms (thresh=" + currentThresh.toString() + ")")
            return r
        } catch (e) {
            lastError = e
            if (e.message.indexOf("finder patterns, need 3") < 0) {
                fpFoundButDecodeFailed = true
            }
        }
    }

    // Fast bail: if no finder patterns were found in ANY threshold, the QR code
    // is not in the frame. No point trying expensive strategies.
    if (!fpFoundButDecodeFailed) {
        console.error("[QR-PROFILE] S1 no FPs found, bail in " + (Date.now() - scanStart).toString() + "ms")
        return undefined
    }
    console.error("[QR-PROFILE] S1 FPs found but decode failed after " + (Date.now() - scanStart).toString() + "ms, trying more strategies")

    if (shouldStop(interrupter)) {
        console.error("[QR-PROFILE] interrupted before S1b after " + (Date.now() - scanStart).toString() + "ms")
        return undefined
    }

    // Strategy 1b: Hybrid binarization (ZXing-style local block thresholding).
    try {
        const s1bt: double = Date.now()
        const hybridMatrix: BitMatrix = hybridBinarize(buffer, width, height, actualStride)
        const result: QrDecoderResult = tryDecodeWithBitMatrix(hybridMatrix, maxTriples)
        console.error("[QR-PROFILE] S1b hybrid OK in " + (Date.now() - s1bt).toString() + "ms")
        return result
    } catch (e) {
        if (QR_DEBUG) {
            console.log("[QR-SCAN] hybrid binarize FAILED: " + (e as Error).message)
        }
        lastError = e
    }

    // Strategy 1.5: Upscale for small images.
    // When the image is small (< 500px on shortest side), the module size is typically
    // too small for reliable sampling. Use upscaleFactor from DecodeHints (2 or 4).
    if (shouldStop(interrupter)) {
        console.error("[QR-PROFILE] interrupted before S1.5 after " + (Date.now() - scanStart).toString() + "ms")
        return undefined
    }
    const minDim: int = Math.min(width, height).toInt()
    const doUpscale: boolean = effectiveHints.allowUpscale && (fpFoundButDecodeFailed || minDim < 500)
    const upscaleFactor: int = effectiveHints.upscaleFactor

    if (doUpscale) {
        const s1t: double = Date.now()
        if (upscaleFactor >= 4) {
            // 4x upscale: two passes of 2x
            const scaled4xW: int = width * 4
            const scaled4xH: int = height * 4
            console.error("[QR-PROFILE] S1.5 4x upscale start " + width.toString() + "x" + height.toString())
            const pass1: DirectBuffer = upscaleGrayscale2x(buffer, width, height, actualStride)
            try {
                const pass2: DirectBuffer = upscaleGrayscale2x(pass1, width * 2, height * 2, width * 2)
                try {
                    for (let ti: int = 0; ti < thresholds.length; ti++) {
                        const currentThresh: int = thresholds[ti]
                        try {
                            const r: QrDecoderResult = tryDecodeWithThreshold(pass2, scaled4xW, scaled4xH, scaled4xW, currentThresh, maxTriples, interrupter)
                            console.error("[QR-PROFILE] S1.5 4x decode OK in " + (Date.now() - s1t).toString() + "ms")
                            return r
                        } catch (e) { lastError = e }
                    }
                    // Try hybrid binarizer on 4x image
                    try {
                        const hybridMatrix: BitMatrix = hybridBinarize(pass2, scaled4xW, scaled4xH, scaled4xW)
                        const hybridResult: QrDecoderResult = tryDecodeWithBitMatrix(hybridMatrix, maxTriples)
                        console.error("[QR-PROFILE] S1.5 4x hybrid OK in " + (Date.now() - s1t).toString() + "ms")
                        return hybridResult
                    } catch (e) { lastError = e }
                } finally { pass2.close() }
            } finally { pass1.close() }
            console.error("[QR-PROFILE] S1.5 4x failed in " + (Date.now() - s1t).toString() + "ms")
        } else {
            // 2x upscale: single pass
            const scaled2xW: int = width * 2
            const scaled2xH: int = height * 2
            console.error("[QR-PROFILE] S1.5 2x upscale start " + width.toString() + "x" + height.toString())
            const scaled2x: DirectBuffer = upscaleGrayscale2x(buffer, width, height, actualStride)
            try {
                for (let ti: int = 0; ti < thresholds.length; ti++) {
                    const currentThresh: int = thresholds[ti]
                    try {
                        const r: QrDecoderResult = tryDecodeWithThreshold(scaled2x, scaled2xW, scaled2xH, scaled2xW, currentThresh, maxTriples, interrupter)
                        console.error("[QR-PROFILE] S1.5 2x decode OK in " + (Date.now() - s1t).toString() + "ms")
                        return r
                    } catch (e) { lastError = e }
                }
            } finally { scaled2x.close() }
            console.error("[QR-PROFILE] S1.5 2x failed in " + (Date.now() - s1t).toString() + "ms")
        }
    }

    // Strategy 2: Rotation retry (0 already tried, try 90/180/270)
    if (shouldStop(interrupter)) {
        console.error("[QR-PROFILE] interrupted before S2 after " + (Date.now() - scanStart).toString() + "ms")
        return undefined
    }
    // First, find FPs in the original image for coordinate transformation.
    // In low-contrast images, FP detection may fail in rotated images because
    // contrast varies by direction. By transforming FP positions from the original
    // image, we avoid re-running FP detection in the rotated image.
    let origFPs: PixelFinderPattern[] | null = null
    if (maxRotations > 1) {
        try {
            origFPs = findPixelFinderPatterns(buffer, width, height, actualStride, thresh, [])
        } catch (e) {
            // FP detection failed in original image, skip transformed-FP approach
        }
    }

    if (maxRotations > 1) {
        console.error("[QR-PROFILE] S2 rotation start (maxRotations=" + maxRotations.toString() + ")")
        for (let rot: int = 1; rot < maxRotations; rot++) {
            if (shouldStop(interrupter)) break
            if (QR_DEBUG) {
                console.log("[QR-SCAN] Strategy 2: trying rotation " + rot.toString() +
                    " (" + width.toString() + "x" + height.toString() + " -> " +
                    ((rot % 2 === 1) ? height : width).toString() + "x" +
                    ((rot % 2 === 1) ? width : height).toString() + ")")
            }
            const rotated: DirectBuffer = rotateGrayscaleBuffer(buffer, width, height, actualStride, rot)
            const rotW: int = (rot % 2 === 1) ? height : width
            const rotH: int = (rot % 2 === 1) ? width : height
            try {
                // Strategy 2a: Try with FP positions from original image, transformed
                if (origFPs !== null && origFPs.length >= 3) {
                    const transformedFPs: PixelFinderPattern[] = []
                    for (let i: int = 0; i < origFPs.length; i++) {
                        const fp: PixelFinderPattern = origFPs[i]
                        const tx: double = rot === 1 ? fp.y
                            : rot === 2 ? (width - 1).toDouble() - fp.x
                            : (height - 1).toDouble() - fp.y
                        const ty: double = rot === 1 ? (width - 1).toDouble() - fp.x
                            : rot === 2 ? (height - 1).toDouble() - fp.y
                            : fp.x
                        const newFP: PixelFinderPattern = new PixelFinderPattern()
                        newFP.x = tx
                        newFP.y = ty
                        newFP.moduleSize = fp.moduleSize
                        newFP.count = fp.count
                        newFP.strict = fp.strict
                        transformedFPs.push(newFP)
                    }
                    try {
                        const result: QrDecoderResult = tryDecodeWithTriple(
                            rotated, rotW, rotH, rotW, thresh, transformedFPs, interrupter)
                        if (QR_DEBUG) {
                            console.log("[QR-SCAN] rotation " + rot.toString() + " transformed FPs SUCCEEDED: " + result.text)
                        }
                        return result
                    } catch (e) {
                        if (QR_DEBUG) {
                            console.log("[QR-SCAN] rotation " + rot.toString() + " transformed FPs FAILED: " + (e as Error).message)
                        }
                        lastError = e

                        // Fallback: hybrid-binarized BitMatrix with same FPs + V2 refinement.
                        try {
                            const hybridMatrix: BitMatrix = hybridBinarize(rotated, rotW, rotH, rotW)
                            const orderedFPs: PixelFinderPattern[] = orderPixelFinderPatterns(transformedFPs)
                            const bestV2FP: double[] = findBestFPPositionsByFormatInfo(
                                rotated, rotW, rotH, rotW, thresh,
                                orderedFPs[0], orderedFPs[1], orderedFPs[2], 25)
                            if (bestV2FP.length >= 4) {
                                orderedFPs[0].x = bestV2FP[0]; orderedFPs[0].y = bestV2FP[1]
                                orderedFPs[1].x = bestV2FP[2]; orderedFPs[1].y = bestV2FP[3]
                                if (bestV2FP.length >= 6) {
                                    orderedFPs[2].x = bestV2FP[4]; orderedFPs[2].y = bestV2FP[5]
                                }
                            }
                            const hybridResult: QrDecoderResult = tryDecodeTripleFromBitMatrix(hybridMatrix, orderedFPs)
                            if (QR_DEBUG) {
                                console.log("[QR-SCAN] rotation " + rot.toString() + " hybrid FPs SUCCEEDED: " + hybridResult.text)
                            }
                            return hybridResult
                        } catch (e2) {
                            if (QR_DEBUG) {
                                console.log("[QR-SCAN] rotation " + rot.toString() + " hybrid FPs FAILED: " + (e2 as Error).message)
                            }
                            lastError = e2
                        }
                    }
                }

                // Strategy 2b: Hybrid binarizer FP detection on rotated image.
                try {
                    const hybridMatrix: BitMatrix = hybridBinarize(rotated, rotW, rotH, rotW)
                    const hybridResult: QrDecoderResult = tryDecodeWithBitMatrix(hybridMatrix, maxTriples)
                    if (QR_DEBUG) {
                        console.log("[QR-SCAN] rotation " + rot.toString() + " hybrid detect SUCCEEDED: " + hybridResult.text)
                    }
                    return hybridResult
                } catch (e2) {
                    if (QR_DEBUG) {
                        console.log("[QR-SCAN] rotation " + rot.toString() + " hybrid detect FAILED: " + (e2 as Error).message)
                    }
                    lastError = e2
                }

                // Strategy 2c: Fall back to FP detection in rotated image (grayscale)
                const result: QrDecoderResult = scanFromGrayscaleSimple(
                    rotated, rotW, rotH, thresh, rotW, thresholds, maxTriples, interrupter)
                if (QR_DEBUG) {
                    console.log("[QR-SCAN] rotation " + rot.toString() + " SUCCEEDED: " + result.text)
                }
                return result
            } catch (e) {
                if (QR_DEBUG) {
                    console.log("[QR-SCAN] rotation " + rot.toString() + " FAILED: " + (e as Error).message)
                }
                lastError = e
            } finally {
                rotated.close()
            }
        }
    }

    // Strategy 3: Inversion retry
    if (shouldStop(interrupter)) {
        console.error("[QR-PROFILE] interrupted before S3 after " + (Date.now() - scanStart).toString() + "ms")
        return undefined
    }
    if (shouldInvert) {
        console.error("[QR-PROFILE] S3 inversion start")
        const inverted: DirectBuffer = invertGrayscaleBuffer(buffer, width, height, actualStride)
        try {
            for (let ti: int = 0; ti < thresholds.length; ti++) {
                const currentThresh: int = thresholds[ti]
                try {
                    const r: QrDecoderResult = tryDecodeWithThreshold(inverted, width, height, width, currentThresh, maxTriples, interrupter)
                    console.error("[QR-PROFILE] S3 inversion OK in " + (Date.now() - scanStart).toString() + "ms")
                    return r
                } catch (e) { lastError = e }
            }
        } finally {
            inverted.close()
        }
    }

    console.error("[QR-PROFILE] all strategies failed in " + (Date.now() - scanStart).toString() + "ms")
    return undefined
}

// Simplified grayscale scan that tries a given set of thresholds (no rotation/inversion recursion).
function scanFromGrayscaleSimple(buffer: DirectBuffer, width: int, height: int, baseThresh: int,
    stride: int, thresholds: int[], maxTriples: int, interrupter: Interrupter | undefined): QrDecoderResult {
    let lastError: Error = new Error("no threshold succeeded")
    for (let ti: int = 0; ti < thresholds.length; ti++) {
        if (shouldStop(interrupter)) throw new Error("interrupted")
        try {
            return tryDecodeWithThreshold(buffer, width, height, stride, thresholds[ti], maxTriples, interrupter)
        } catch (e) {
            lastError = e
        }
    }
    throw lastError
}

// Grayscale scan with thresholds + upscaling fallback (no rotation/inversion).
// Used for rotated images where small module sizes still need upscaling.
function scanFromGrayscaleWithUpscale(buffer: DirectBuffer, width: int, height: int, baseThresh: int,
    stride: int, thresholds: int[], maxTriples: int, interrupter: Interrupter | undefined): QrDecoderResult {
    let lastError: Error = new Error("no threshold succeeded")
    let fpFound: boolean = false
    for (let ti: int = 0; ti < thresholds.length; ti++) {
        if (shouldStop(interrupter)) throw new Error("interrupted")
        try {
            return tryDecodeWithThreshold(buffer, width, height, stride, thresholds[ti], maxTriples, interrupter)
        } catch (e) {
            lastError = e
            if (e.message.indexOf("finder patterns, need 3") < 0) {
                fpFound = true
            }
        }
    }
    // Upscale for small images or when FPs found but decode failed
    if (fpFound || Math.min(width, height) < 500) {
        const scaledW: int = width * 2
        const scaledH: int = height * 2
        const scaled: DirectBuffer = upscaleGrayscale2x(buffer, width, height, stride)
        try {
            for (let ti: int = 0; ti < thresholds.length; ti++) {
                try {
                    return tryDecodeWithThreshold(scaled, scaledW, scaledH, scaledW, thresholds[ti], maxTriples, interrupter)
                } catch (e) {
                    lastError = e
                }
            }
        } finally {
            scaled.close()
        }
    }
    throw lastError
}

// Rotate a grayscale buffer by 0/1/2/3 quarter-turns counter-clockwise.
function rotateGrayscaleBuffer(buffer: DirectBuffer, width: int, height: int, stride: int,
    quarterTurns: int): DirectBuffer {
    const s: int = ((quarterTurns % 4) + 4) % 4
    if (s === 0) {
        // Should not happen (0 already handled), but just in case
        const copy: DirectBuffer = new DirectBuffer(width * height)
        const bufferLen: int = buffer.length()
        for (let y: int = 0; y < height; y++) {
            for (let x: int = 0; x < width; x++) {
                const off: int = y * stride + x
                if (off < bufferLen) {
                    copy.writeInt8(y * width + x, readPixel(buffer, off))
                }
            }
        }
        return copy
    }

    const bufferLen: int = buffer.length()
    if (s === 1) {
        // 90 CCW: newWidth = height, newHeight = width
        const newW: int = height
        const newH: int = width
        const result: DirectBuffer = new DirectBuffer(newW * newH)
        for (let y: int = 0; y < height; y++) {
            for (let x: int = 0; x < width; x++) {
                const off: int = y * stride + x
                if (off < bufferLen) {
                    // (x, y) -> (y, width-1-x) in new coordinates
                    const newX: int = y
                    const newY: int = width - 1 - x
                    result.writeInt8(newY * newW + newX, readPixel(buffer, off))
                }
            }
        }
        return result
    }

    if (s === 2) {
        // 180: same dimensions
        const result: DirectBuffer = new DirectBuffer(width * height)
        for (let y: int = 0; y < height; y++) {
            for (let x: int = 0; x < width; x++) {
                const off: int = y * stride + x
                if (off < bufferLen) {
                    const newX: int = width - 1 - x
                    const newY: int = height - 1 - y
                    result.writeInt8(newY * width + newX, readPixel(buffer, off))
                }
            }
        }
        return result
    }

    // s === 3: 270 CCW (90 CW)
    const newW: int = height
    const newH: int = width
    const result: DirectBuffer = new DirectBuffer(newW * newH)
    for (let y: int = 0; y < height; y++) {
        for (let x: int = 0; x < width; x++) {
            const off: int = y * stride + x
            if (off < bufferLen) {
                // (x, y) -> (height-1-y, x) in new coordinates
                const newX: int = height - 1 - y
                const newY: int = x
                result.writeInt8(newY * newW + newX, readPixel(buffer, off))
            }
        }
    }
    return result
}
export function scanFromBinaryGrid(grid: boolean[][]): QrDecoderResult {
    const h: int = grid.length
    const w: int = grid[0].length

    // Fast path: if grid is a small perfect QR square (likely a synthetic grid at 1:1 scale),
    // decode directly. Only use fast path for grids up to V10 (57x57) to avoid false matches
    // with scaled QR codes that happen to match a valid QR dimension.
    if (h === w && h >= 21 && h <= 57) {
        const version: int = (h - 17) / 4
        if (version * 4 + 17 === h) {
            try {
                return QrDecoder.decode(grid)
            } catch (e) {
                // Fast path failed, fall through to detection path
            }
        }
    }

    // Slow path: grid is embedded in a larger frame — detect, sample, decode
    const matrix: BitMatrix = BitMatrix.fromBooleanGrid(grid)
    const patterns: FinderPattern[] = findFinderPatternsFromMatrix(matrix)
    const info: FinderPatternInfo = orderFinderPatternsFromMatrix(patterns)
    const tl: FinderPattern = info.topLeft
    const tr: FinderPattern = info.topRight
    const bl: FinderPattern = info.bottomLeft

    const moduleSize: double = (tl.estimatedModuleSize + tr.estimatedModuleSize + bl.estimatedModuleSize) / 3.0

    // Try version candidates around the estimate
    const dx: double = tr.x - tl.x
    const dy: double = tr.y - tl.y
    const distTR: double = Math.sqrt(dx * dx + dy * dy)
    const estimatedDim: int = Math.round(distTR / moduleSize + 7.0).toInt()
    let estimatedVersion: int = Math.round((estimatedDim - 17) / 4.0).toInt()
    if (estimatedVersion < 1) estimatedVersion = 1
    if (estimatedVersion > 40) estimatedVersion = 40

    let lastError: Error = new Error("no version candidate succeeded")
    for (let vTry: int = Math.max(1, estimatedVersion - 2).toInt(); vTry <= Math.min(40, estimatedVersion + 2).toInt(); vTry++) {
        const dimension: int = vTry * 4 + 17
        const ms: double = moduleSize
        const originX: double = tl.x - 3.5 * ms
        const originY: double = tl.y - 3.5 * ms

        const qrGrid: boolean[][] = []
        for (let row: int = 0; row < dimension; row++) {
            const qrRow: boolean[] = []
            for (let col: int = 0; col < dimension; col++) {
                const px: int = Math.round(originX + (col.toDouble() + 0.5) * ms).toInt()
                const py: int = Math.round(originY + (row.toDouble() + 0.5) * ms).toInt()
                if (px >= 0 && px < w && py >= 0 && py < h) {
                    qrRow.push(grid[py][px])
                } else {
                    qrRow.push(false)
                }
            }
            qrGrid.push(qrRow)
        }

        try {
            return QrDecoder.decode(qrGrid)
        } catch (e) {
            lastError = e
        }
    }
    throw lastError
}
export class QrScanner {
    private _pt: double[] = [0.0, 0.0]
    private _pt2: double[] = [0.0, 0.0]
    interrupter: Interrupter | undefined = undefined

    getPt(): double[] { return this._pt }
    getPt2(): double[] { return this._pt2 }

    scanFromRgba(buffer: DirectBuffer, width: int, height: int, threshold: int = -1, stride: int = 0): QrDecoderResult | undefined {
        const rgbaStride: int = stride > 0 ? stride : width * 4
        const gray: DirectBuffer = extractGrayscale(buffer, width, height, rgbaStride)
        try { return scanFromGrayscale(gray, width, height, threshold, width, undefined, this.interrupter) } finally { gray.close() }
    }

    scanFromYuv(buffer: DirectBuffer, width: int, height: int, threshold: int = -1, yStride: int = 0): QrDecoderResult | undefined {
        return scanFromGrayscale(buffer, width, height, threshold, yStride, undefined, this.interrupter)
    }

    scanFromRgbaWithHints(buffer: DirectBuffer, width: int, height: int, threshold: int, stride: int, hints: DecodeHints): QrDecoderResult | undefined {
        const rgbaStride: int = stride > 0 ? stride : width * 4
        const gray: DirectBuffer = extractGrayscale(buffer, width, height, rgbaStride)
        try { return scanFromGrayscale(gray, width, height, threshold, width, hints, this.interrupter) } finally { gray.close() }
    }

    scanFromYuvWithHints(buffer: DirectBuffer, width: int, height: int, threshold: int, yStride: int, hints: DecodeHints): QrDecoderResult | undefined {
        return scanFromGrayscale(buffer, width, height, threshold, yStride, hints, this.interrupter)
    }

    sampleGridFromBitMatrix(matrix: BitMatrix, transform: PerspectiveTransform, dimension: int): boolean[][] {
        const grid: boolean[][] = []
        for (let y: int = 0; y < dimension; y++) {
            const row: boolean[] = []
            for (let x: int = 0; x < dimension; x++) {
                transform.transformPoint((x + 0.5).toDouble(), (y + 0.5).toDouble(), this._pt)
                const px: int = Math.floor(this._pt[0]).toInt()
                const py: int = Math.floor(this._pt[1]).toInt()
                row.push(px >= 0 && px < matrix.width && py >= 0 && py < matrix.height ? matrix.get(px, py) : false)
            }
            grid.push(row)
        }
        return grid
    }

    sampleGridWithTransform(buffer: DirectBuffer, width: int, height: int, stride: int, thresh: int,
        transform: PerspectiveTransform, dimension: int, moduleSize: double, dx: double, dy: double): boolean[][] {
        const grid: boolean[][] = []
        for (let row: int = 0; row < dimension; row++) {
            const gridRow: boolean[] = []
            for (let col: int = 0; col < dimension; col++) {
                transform.transformPoint(col.toDouble() + 0.5 + dx, row.toDouble() + 0.5 + dy, this._pt)
                gridRow.push(sampleModuleNearest(buffer, width, height, stride, thresh, this._pt[0], this._pt[1]))
            }
            grid.push(gridRow)
        }
        return grid
    }
}

let _qrScanner: QrScanner = new QrScanner()

export function scanFromRgba(buffer: DirectBuffer, width: int, height: int, threshold: int = -1, stride: int = 0): QrDecoderResult | undefined {
    return _qrScanner.scanFromRgba(buffer, width, height, threshold, stride)
}

export function scanFromYuv(buffer: DirectBuffer, width: int, height: int, threshold: int = -1, yStride: int = 0): QrDecoderResult | undefined {
    return _qrScanner.scanFromYuv(buffer, width, height, threshold, yStride)
}

export function scanFromRgbaWithHints(buffer: DirectBuffer, width: int, height: int,
    threshold: int, stride: int, hints: DecodeHints): QrDecoderResult | undefined {
    return _qrScanner.scanFromRgbaWithHints(buffer, width, height, threshold, stride, hints)
}

export function scanFromYuvWithHints(buffer: DirectBuffer, width: int, height: int,
    threshold: int, yStride: int, hints: DecodeHints): QrDecoderResult | undefined {
    return _qrScanner.scanFromYuvWithHints(buffer, width, height, threshold, yStride, hints)
}
