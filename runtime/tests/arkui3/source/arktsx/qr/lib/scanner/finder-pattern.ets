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

// Finder pattern detection for QR codes.
// Finds the three 7x7 finder patterns using the 1:1:3:1:1 ratio with:
//   - Row scanning for 1:1:3:1:1 ratio with variance tolerance
//   - Vertical cross-check to refine center
//   - Horizontal re-cross-check for extreme skew
//   - Diagonal cross-check for confirmation
//   - Quorum-based center confirmation (CENTER_QUORUM = 2)
//   - Pattern deduplication via aboutEquals + combineEstimate
//   - Best-triple selection using isosceles-right-triangle scoring
//
// Operates on BitMatrix (already binarized), not raw pixel buffers.

import { BitMatrix } from "../shared/bit-matrix"

// Minimum number of times a pattern must be confirmed to be considered reliable.
const CENTER_QUORUM: int = 2

// Module-level flag: when true, diagonal cross-check is skipped (for small grids at 1:1 scale).
let skipDiagonalCheck: boolean = false

// Maximum number of finder pattern candidates before filtering by count.
const MAX_FINDER_PATTERN_CANDIDATES: int = 25

// Minimum row skip (accounts for 3-module-wide center of finder pattern).
const MIN_SKIP: int = 3

// Support up to version 20 for row-skip estimation.
const MAX_MODULES: int = 97

// --- Finder pattern data classes ---

export class FinderPattern {
    x: double           // center x coordinate (pixel space)
    y: double           // center y coordinate (pixel space)
    estimatedModuleSize: double
    count: int          // number of confirmations

    constructor(x: double, y: double, estimatedModuleSize: double, count: int = 1) {
        this.x = x
        this.y = y
        this.estimatedModuleSize = estimatedModuleSize
        this.count = count
    }

    // Determine if this pattern "about equals" a finder pattern at the stated
    // position and size -- at nearly the same center with nearly the same size.
    aboutEquals(moduleSize: double, i: double, j: double): boolean {
        if (Math.abs(i - this.y) <= moduleSize && Math.abs(j - this.x) <= moduleSize) {
            const moduleSizeDiff: double = Math.abs(moduleSize - this.estimatedModuleSize)
            return moduleSizeDiff <= 1.0 || moduleSizeDiff <= this.estimatedModuleSize
        }
        return false
    }

    // Combine this pattern's estimate with a new observation using weighted average.
    combineEstimate(i: double, j: double, newModuleSize: double): FinderPattern {
        const combinedCount: int = this.count + 1
        const combinedX: double = (this.count.toDouble() * this.x + j) / combinedCount.toDouble()
        const combinedY: double = (this.count.toDouble() * this.y + i) / combinedCount.toDouble()
        const combinedModuleSize: double = (this.count.toDouble() * this.estimatedModuleSize + newModuleSize) / combinedCount.toDouble()
        return new FinderPattern(combinedX, combinedY, combinedModuleSize, combinedCount)
    }
}

export class FinderPatternInfo {
    topLeft: FinderPattern
    topRight: FinderPattern
    bottomLeft: FinderPattern

    constructor(tl: FinderPattern, tr: FinderPattern, bl: FinderPattern) {
        this.topLeft = tl
        this.topRight = tr
        this.bottomLeft = bl
    }
}

// --- Ratio checking ---

// Check if a 5-element state array matches the 1:1:3:1:1 finder pattern ratio.
// Returns false if any count is zero or total is less than 7.
function foundPatternCross(stateCount: int[]): boolean {
    let totalModuleSize: int = 0
    for (let i: int = 0; i < 5; i++) {
        const count: int = stateCount[i]
        if (count === 0) return false
        totalModuleSize += count
    }
    if (totalModuleSize < 7) return false
    const moduleSize: double = totalModuleSize.toDouble() / 7.0
    const maxVariance: double = moduleSize / 2.0
    return Math.abs(moduleSize - stateCount[0].toDouble()) < maxVariance &&
        Math.abs(moduleSize - stateCount[1].toDouble()) < maxVariance &&
        Math.abs(3.0 * moduleSize - stateCount[2].toDouble()) < 3.0 * maxVariance &&
        Math.abs(moduleSize - stateCount[3].toDouble()) < maxVariance &&
        Math.abs(moduleSize - stateCount[4].toDouble()) < maxVariance
}

// Relaxed ratio check for diagonal confirmation (allows 75% variance).
function foundPatternDiagonal(stateCount: int[]): boolean {
    let totalModuleSize: int = 0
    for (let i: int = 0; i < 5; i++) {
        const count: int = stateCount[i]
        if (count === 0) return false
        totalModuleSize += count
    }
    if (totalModuleSize < 7) return false
    const moduleSize: double = totalModuleSize.toDouble() / 7.0
    const maxVariance: double = moduleSize / 1.333
    return Math.abs(moduleSize - stateCount[0].toDouble()) < maxVariance &&
        Math.abs(moduleSize - stateCount[1].toDouble()) < maxVariance &&
        Math.abs(3.0 * moduleSize - stateCount[2].toDouble()) < 3.0 * maxVariance &&
        Math.abs(moduleSize - stateCount[3].toDouble()) < maxVariance &&
        Math.abs(moduleSize - stateCount[4].toDouble()) < maxVariance
}

// Compute center X from the end of a horizontal scan and the state counts.
function centerFromEnd(stateCount: int[], end: int): double {
    return (end.toDouble() - stateCount[4].toDouble() - stateCount[3].toDouble()) -
        stateCount[2].toDouble() / 2.0
}

// --- Cross-check functions ---

// Vertical cross-check: scan up and down from a candidate center to confirm
// the 1:1:3:1:1 ratio vertically and refine the Y center.
function crossCheckVertical(matrix: BitMatrix, startI: int, centerJ: int,
    maxCount: int, originalStateCountTotal: int): double {
    const maxI: int = matrix.height
    const stateCount: int[] = [0, 0, 0, 0, 0]

    // Start counting up from center
    let i: int = startI
    while (i >= 0 && matrix.get(centerJ, i)) {
        stateCount[2]++
        i--
    }
    if (stateCount[2] === 0) return -1.0

    while (i >= 0 && !matrix.get(centerJ, i) && stateCount[1] <= maxCount) {
        stateCount[1]++
        i--
    }
    // Allow reaching edge (i < 0) for patterns touching the border
    if (stateCount[1] > maxCount) return -1.0

    while (i >= 0 && matrix.get(centerJ, i) && stateCount[0] <= maxCount) {
        stateCount[0]++
        i--
    }
    if (stateCount[0] > maxCount) return -1.0

    // Now count down from center
    i = startI + 1
    while (i < maxI && matrix.get(centerJ, i)) {
        stateCount[2]++
        i++
    }
    // Allow reaching edge (i === maxI) for patterns touching the border

    while (i < maxI && !matrix.get(centerJ, i) && stateCount[3] < maxCount) {
        stateCount[3]++
        i++
    }
    if (i === maxI || stateCount[3] >= maxCount) return -1.0

    while (i < maxI && matrix.get(centerJ, i) && stateCount[4] < maxCount) {
        stateCount[4]++
        i++
    }
    if (stateCount[4] >= maxCount) return -1.0

    // If found, verify size is within 40% of original
    const stateCountTotal: int = stateCount[0] + stateCount[1] + stateCount[2] + stateCount[3] + stateCount[4]
    if (5 * Math.abs(stateCountTotal - originalStateCountTotal) >= 2 * originalStateCountTotal) {
        return -1.0
    }

    return foundPatternCross(stateCount) ? centerFromEnd(stateCount, i) : -1.0
}

// Horizontal cross-check: scan left and right from a candidate center to confirm
// the 1:1:3:1:1 ratio horizontally and refine the X center.
function crossCheckHorizontal(matrix: BitMatrix, startJ: int, centerI: int,
    maxCount: int, originalStateCountTotal: int): double {
    const maxJ: int = matrix.width
    const stateCount: int[] = [0, 0, 0, 0, 0]

    let j: int = startJ
    while (j >= 0 && matrix.get(j, centerI)) {
        stateCount[2]++
        j--
    }
    if (stateCount[2] === 0) return -1.0

    while (j >= 0 && !matrix.get(j, centerI) && stateCount[1] <= maxCount) {
        stateCount[1]++
        j--
    }
    if (stateCount[1] > maxCount) return -1.0

    while (j >= 0 && matrix.get(j, centerI) && stateCount[0] <= maxCount) {
        stateCount[0]++
        j--
    }
    if (stateCount[0] > maxCount) return -1.0

    j = startJ + 1
    while (j < maxJ && matrix.get(j, centerI)) {
        stateCount[2]++
        j++
    }

    while (j < maxJ && !matrix.get(j, centerI) && stateCount[3] < maxCount) {
        stateCount[3]++
        j++
    }
    if (j === maxJ) {
        // Edge reached — acceptable if we already have some data
    } else if (stateCount[3] >= maxCount) return -1.0

    while (j < maxJ && matrix.get(j, centerI) && stateCount[4] < maxCount) {
        stateCount[4]++
        j++
    }
    if (stateCount[4] >= maxCount) return -1.0

    // Verify size is within 40% of original
    const stateCountTotal: int = stateCount[0] + stateCount[1] + stateCount[2] + stateCount[3] + stateCount[4]
    if (5 * Math.abs(stateCountTotal - originalStateCountTotal) >= 2 * originalStateCountTotal) {
        return -1.0
    }

    return foundPatternCross(stateCount) ? centerFromEnd(stateCount, j) : -1.0
}

// Diagonal cross-check: scan diagonally from center to confirm the pattern.
// This provides a third independent confirmation direction.
function crossCheckDiagonal(matrix: BitMatrix, centerI: int, centerJ: int): boolean {
    const maxI: int = matrix.height
    const maxJ: int = matrix.width
    const stateCount: int[] = [0, 0, 0, 0, 0]

    // Start counting up-left from center
    let i: int = 0
    while (centerI >= i && centerJ >= i && matrix.get(centerJ - i, centerI - i)) {
        stateCount[2]++
        i++
    }
    if (stateCount[2] === 0) return false

    while (centerI >= i && centerJ >= i && !matrix.get(centerJ - i, centerI - i)) {
        stateCount[1]++
        i++
    }
    if (stateCount[1] === 0) return false

    while (centerI >= i && centerJ >= i && matrix.get(centerJ - i, centerI - i)) {
        stateCount[0]++
        i++
    }
    if (stateCount[0] === 0) return false

    // Now count down-right from center
    i = 1
    while (centerI + i < maxI && centerJ + i < maxJ && matrix.get(centerJ + i, centerI + i)) {
        stateCount[2]++
        i++
    }

    while (centerI + i < maxI && centerJ + i < maxJ && !matrix.get(centerJ + i, centerI + i)) {
        stateCount[3]++
        i++
    }
    if (stateCount[3] === 0) return false

    while (centerI + i < maxI && centerJ + i < maxJ && matrix.get(centerJ + i, centerI + i)) {
        stateCount[4]++
        i++
    }
    if (stateCount[4] === 0) return false

    return foundPatternDiagonal(stateCount)
}

// --- Pattern handling ---

// Called when a row scan finds a candidate finder pattern.
// Performs vertical cross-check, horizontal re-cross-check, and diagonal cross-check.
// If confirmed, either merges with an existing center or adds a new one.
function handlePossibleCenter(possibleCenters: FinderPattern[], matrix: BitMatrix,
    stateCount: int[], i: int, j: int): boolean {
    const stateCountTotal: int = stateCount[0] + stateCount[1] + stateCount[2] + stateCount[3] + stateCount[4]
    const centerJ: double = centerFromEnd(stateCount, j)
    const centerI: double = crossCheckVertical(matrix, i, Math.floor(centerJ).toInt(), stateCount[2], stateCountTotal)
    if (centerI >= 0.0) {
        const newCenterJ: double = crossCheckHorizontal(matrix, Math.floor(centerJ).toInt(),
            Math.floor(centerI).toInt(), stateCount[2], stateCountTotal)
        if (newCenterJ >= 0.0) {
            // Skip diagonal check for small grids where it's unreliable at module size 1
            if (!skipDiagonalCheck && !crossCheckDiagonal(matrix, Math.floor(centerI).toInt(),
                Math.floor(newCenterJ).toInt())) {
                return false
            }
            const estimatedModuleSize: double = stateCountTotal.toDouble() / 7.0
            let found: boolean = false
            for (let index: int = 0; index < possibleCenters.length; index++) {
                const center: FinderPattern = possibleCenters[index]
                if (center.aboutEquals(estimatedModuleSize, centerI, newCenterJ)) {
                    possibleCenters[index] = center.combineEstimate(centerI, newCenterJ, estimatedModuleSize)
                    found = true
                    break
                }
            }
            if (!found) {
                possibleCenters.push(new FinderPattern(newCenterJ, centerI, estimatedModuleSize))
            }
            return true
        }
    }
    return false
}

// Shift the 5-element state array back by two positions (for overlapping patterns).
function shiftCounts2(stateCount: int[]): void {
    stateCount[0] = stateCount[2]
    stateCount[1] = stateCount[3]
    stateCount[2] = stateCount[4]
    stateCount[3] = 1
    stateCount[4] = 0
}

// Estimate the row skip based on the first two confirmed centers.
function findRowSkip(possibleCenters: FinderPattern[]): int {
    if (possibleCenters.length <= 1) return 0
    let firstConfirmedCenter: FinderPattern | undefined = undefined
    for (let idx: int = 0; idx < possibleCenters.length; idx++) {
        const center: FinderPattern = possibleCenters[idx]
        if (center.count >= CENTER_QUORUM) {
            if (firstConfirmedCenter === undefined) {
                firstConfirmedCenter = center
            } else {
                // Two confirmed centers found: estimate how far to skip
                return Math.floor(
                    Math.abs(firstConfirmedCenter.x - center.x) -
                    Math.abs(firstConfirmedCenter.y - center.y)
                ).toInt() / 2
            }
        }
    }
    return 0
}

// Check if we have enough multiply-confirmed centers to stop scanning.
function haveMultiplyConfirmedCenters(possibleCenters: FinderPattern[]): boolean {
    let confirmedCount: int = 0
    let totalModuleSize: double = 0.0
    for (let idx: int = 0; idx < possibleCenters.length; idx++) {
        const pattern: FinderPattern = possibleCenters[idx]
        if (pattern.count >= CENTER_QUORUM) {
            confirmedCount++
            totalModuleSize += pattern.estimatedModuleSize
        }
    }
    if (confirmedCount < 3) return false

    // Check that module sizes don't vary too much
    const average: double = totalModuleSize / possibleCenters.length.toDouble()
    let totalDeviation: double = 0.0
    for (let idx: int = 0; idx < possibleCenters.length; idx++) {
        totalDeviation += Math.abs(possibleCenters[idx].estimatedModuleSize - average)
    }
    return totalDeviation <= 0.05 * totalModuleSize
}

// --- Best-pattern selection ---

function squaredDistance(a: FinderPattern, b: FinderPattern): double {
    const dx: double = a.x - b.x
    const dy: double = a.y - b.y
    return dx * dx + dy * dy
}

// Select the best 3 patterns from candidates using isosceles-right-triangle scoring
// Selects the best 3 finder pattern candidates.
function selectBestPatterns(possibleCenters: FinderPattern[]): FinderPattern[] {
    const startSize: int = possibleCenters.length
    if (startSize < 3) {
        throw new Error("Found " + startSize.toString() + " finder patterns, need 3")
    }

    // Filter out low-count patterns if we have enough confirmed or too many candidates
    let confirmedCount: int = 0
    for (let idx: int = 0; idx < possibleCenters.length; idx++) {
        if (possibleCenters[idx].count >= CENTER_QUORUM) confirmedCount++
    }
    if (confirmedCount >= 3 || startSize > MAX_FINDER_PATTERN_CANDIDATES) {
        // Remove patterns with count < CENTER_QUORUM
        const filtered: FinderPattern[] = []
        for (let idx: int = 0; idx < possibleCenters.length; idx++) {
            if (possibleCenters[idx].count >= CENTER_QUORUM) {
                filtered.push(possibleCenters[idx])
            }
        }
        // Replace in-place by clearing and re-adding
        if (filtered.length >= 3) {
            possibleCenters.length = 0
            for (let idx: int = 0; idx < filtered.length; idx++) {
                possibleCenters.push(filtered[idx])
            }
        }
    }

    // Sort by estimated module size
    sortByModuleSize(possibleCenters)

    let distortion: double = 1.7976931348623157e+308  // Double.MAX_VALUE
    let best0: FinderPattern | undefined = undefined
    let best1: FinderPattern | undefined = undefined
    let best2: FinderPattern | undefined = undefined

    const n: int = possibleCenters.length
    for (let ii: int = 0; ii < n - 2; ii++) {
        const fpi: FinderPattern = possibleCenters[ii]
        const minModuleSize: double = fpi.estimatedModuleSize

        for (let jj: int = ii + 1; jj < n - 1; jj++) {
            const fpj: FinderPattern = possibleCenters[jj]
            const squares0: double = squaredDistance(fpi, fpj)

            for (let kk: int = jj + 1; kk < n; kk++) {
                const fpk: FinderPattern = possibleCenters[kk]
                const maxModuleSize: double = fpk.estimatedModuleSize
                if (maxModuleSize > minModuleSize * 2.0) continue

                // Get the three squared distances and sort them ascending
                let a: double = squares0
                let b: double = squaredDistance(fpj, fpk)
                let c: double = squaredDistance(fpi, fpk)

                // Sort a <= b <= c
                if (a < b) {
                    if (b > c) {
                        if (a < c) {
                            const temp: double = b
                            b = c
                            c = temp
                        } else {
                            const temp: double = a
                            a = c
                            c = b
                            b = temp
                        }
                    }
                } else {
                    if (b < c) {
                        if (a < c) {
                            const temp: double = a
                            a = b
                            b = temp
                        } else {
                            const temp: double = a
                            a = b
                            b = c
                            c = temp
                        }
                    } else {
                        const temp: double = a
                        a = c
                        c = temp
                    }
                }

                // Score by how close to an isosceles right triangle:
                // For an isosceles right triangle: c = 2*a = 2*b
                const d: double = Math.abs(c - 2.0 * b) + Math.abs(c - 2.0 * a)
                if (d < distortion) {
                    distortion = d
                    best0 = fpi
                    best1 = fpj
                    best2 = fpk
                }
            }
        }
    }

    if (best0 === undefined || best1 === undefined || best2 === undefined) {
        throw new Error("Found " + possibleCenters.length.toString() + " finder patterns, need 3")
    }

    return [best0, best1, best2]
}

// Simple insertion sort by estimatedModuleSize.
function sortByModuleSize(patterns: FinderPattern[]): void {
    for (let i: int = 1; i < patterns.length; i++) {
        const key: FinderPattern = patterns[i]
        let j: int = i - 1
        while (j >= 0 && patterns[j].estimatedModuleSize > key.estimatedModuleSize) {
            patterns[j + 1] = patterns[j]
            j--
        }
        patterns[j + 1] = key
    }
}

// Simple finder pattern detector for small grids (1:1 module scale).
// Uses basic ratio checking with relaxed cross-checks that work at the pixel boundary.
function findFinderPatternsSimple(matrix: BitMatrix): FinderPattern[] {
    const height: int = matrix.height
    const width: int = matrix.width
    const possibleCenters: FinderPattern[] = []

    for (let y: int = 0; y < height; y++) {
        let state: int[] = [0, 0, 0, 0, 0]
        let currentState: int = 0

        for (let x: int = 0; x < width; x++) {
            if (matrix.get(x, y)) {
                if (currentState % 2 === 1) currentState++
                if (currentState <= 4) state[currentState]++
            } else {
                if (currentState === 0 && state[0] === 0) {
                    // skip leading whitespace
                } else if (currentState % 2 === 0) {
                    if (currentState === 4) {
                        if (foundPatternCross(state)) {
                            const total: int = state[0] + state[1] + state[2] + state[3] + state[4]
                            const moduleSize: double = total.toDouble() / 7.0
                            const centerX: double = x.toDouble() - state[4].toDouble() - state[3].toDouble() - state[2].toDouble() / 2.0
                            const centerY: double = y.toDouble()
                            // Simple vertical confirmation: check that the center column has the pattern
                            if (simpleVerticalCheck(matrix, centerX, centerY, moduleSize, height)) {
                                // Dedup
                                let found: boolean = false
                                for (let idx: int = 0; idx < possibleCenters.length; idx++) {
                                    const c: FinderPattern = possibleCenters[idx]
                                    if (Math.abs(c.x - centerX) <= moduleSize && Math.abs(c.y - centerY) <= moduleSize) {
                                        possibleCenters[idx] = c.combineEstimate(centerY, centerX, moduleSize)
                                        found = true
                                        break
                                    }
                                }
                                if (!found) {
                                    possibleCenters.push(new FinderPattern(centerX, centerY, moduleSize))
                                }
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
    }

    if (possibleCenters.length < 3) {
        throw new Error("Found " + possibleCenters.length.toString() + " finder patterns, need 3")
    }

    return selectBestPatterns(possibleCenters)
}

// Simple vertical check: verify the finder pattern exists at this column position
function simpleVerticalCheck(matrix: BitMatrix, centerX: double, centerY: double, moduleSize: double, height: int): boolean {
    const cx: int = Math.floor(centerX + 0.5).toInt()
    const cy: int = Math.floor(centerY + 0.5).toInt()
    // Count dark pixels up and down from center
    let darkUp: int = 0
    let y: int = cy
    while (y >= 0 && matrix.get(cx, y)) { darkUp++; y-- }
    let darkDown: int = 0
    y = cy + 1
    while (y < height && matrix.get(cx, y)) { darkDown++; y++ }
    const darkCenter: int = darkUp + darkDown
    // Expect ~3 modules of dark at center
    return darkCenter >= Math.floor(moduleSize * 2.0).toInt() && darkCenter <= Math.ceil(moduleSize * 5.0).toInt()
}

// --- Public API ---

// Main entry point: find all finder patterns in a BitMatrix.
// Returns an array of FinderPattern (may be more than 3; use selectBestThree to trim).
export function findFinderPatterns(matrix: BitMatrix): FinderPattern[] {
    const maxI: int = matrix.height
    const maxJ: int = matrix.width

    // For synthetic test grids or small images, use simpler detection that works
    // reliably at low resolution. The full detector is tuned for camera-resolution images.
    if (maxI < 500 || maxJ < 500) {
        return findFinderPatternsSimple(matrix)
    }

    skipDiagonalCheck = false
    let iSkip: int = (3 * maxI) / (4 * MAX_MODULES)
    if (iSkip < MIN_SKIP) iSkip = MIN_SKIP

    const possibleCenters: FinderPattern[] = []
    let hasSkipped: boolean = false
    let done: boolean = false
    const stateCount: int[] = [0, 0, 0, 0, 0]

    for (let i: int = iSkip - 1; i < maxI && !done; i += iSkip) {
        // Clear state for this row
        stateCount[0] = 0
        stateCount[1] = 0
        stateCount[2] = 0
        stateCount[3] = 0
        stateCount[4] = 0
        let currentState: int = 0

        for (let j: int = 0; j < maxJ; j++) {
            if (matrix.get(j, i)) {
                // Black pixel
                if ((currentState & 1) === 1) {
                    // Counting white pixels, transition to black
                    currentState++
                }
                if (currentState <= 4) {
                    stateCount[currentState]++
                }
            } else {
                // White pixel
                if ((currentState & 1) === 0) {
                    // Counting black pixels
                    if (currentState === 4) {
                        // Completed a potential finder pattern run
                        if (foundPatternCross(stateCount)) {
                            const confirmed: boolean = handlePossibleCenter(possibleCenters, matrix, stateCount, i, j)
                            if (confirmed) {
                                // Switch to scanning every other row
                                iSkip = 2
                                if (hasSkipped) {
                                    done = haveMultiplyConfirmedCenters(possibleCenters)
                                } else {
                                    const rowSkip: int = findRowSkip(possibleCenters)
                                    if (rowSkip > stateCount[2]) {
                                        i += rowSkip - stateCount[2] - iSkip
                                        j = maxJ - 1
                                    }
                                }
                            } else {
                                shiftCounts2(stateCount)
                                currentState = 3
                                continue
                            }
                        }
                        // Clear state to start looking again
                        currentState = 0
                        stateCount[0] = 0
                        stateCount[1] = 0
                        stateCount[2] = 0
                        stateCount[3] = 0
                        stateCount[4] = 0
                    } else {
                        currentState++
                        stateCount[currentState]++
                    }
                } else {
                    // Counting white pixels
                    stateCount[currentState]++
                }
            }
        }

        // Check for a pattern at the end of the row
        if (foundPatternCross(stateCount)) {
            const confirmed: boolean = handlePossibleCenter(possibleCenters, matrix, stateCount, i, maxJ)
            if (confirmed) {
                iSkip = stateCount[0]
                if (hasSkipped) {
                    done = haveMultiplyConfirmedCenters(possibleCenters)
                }
            }
        }
    }

    if (possibleCenters.length < 3) {
        throw new Error("Found " + possibleCenters.length.toString() + " finder patterns, need 3")
    }

    return selectBestPatterns(possibleCenters)
}

// Order three finder patterns into topLeft, topRight, bottomLeft.
// Order three patterns into TL/TR/BL by distance:
//   1. Find the point nearest to (0,0) -> topLeft
//   2. Among the other two, the one with larger X is topRight
//   3. The remaining one is bottomLeft
export function orderFinderPatterns(patterns: FinderPattern[]): FinderPatternInfo {
    if (patterns.length < 3) {
        throw new Error("Need 3 patterns to order")
    }

    // Find distances from origin to identify topLeft (nearest to origin)
    const d0: double = patterns[0].x * patterns[0].x + patterns[0].y * patterns[0].y
    const d1: double = patterns[1].x * patterns[1].x + patterns[1].y * patterns[1].y
    const d2: double = patterns[2].x * patterns[2].x + patterns[2].y * patterns[2].y

    let topLeftIdx: int = 0
    let minD: double = d0
    if (d1 < minD) { minD = d1; topLeftIdx = 1 }
    if (d2 < minD) { minD = d2; topLeftIdx = 2 }

    // Find the other two indices
    let other1: int = -1
    let other2: int = -1
    for (let ii: int = 0; ii < 3; ii++) {
        if (ii !== topLeftIdx) {
            if (other1 === -1) other1 = ii
            else other2 = ii
        }
    }

    // Between the other two, the one with larger X is topRight
    let topRightIdx: int
    let bottomLeftIdx: int
    if (patterns[other1].x > patterns[other2].x) {
        topRightIdx = other1
        bottomLeftIdx = other2
    } else {
        topRightIdx = other2
        bottomLeftIdx = other1
    }

    return new FinderPatternInfo(
        patterns[topLeftIdx],
        patterns[topRightIdx],
        patterns[bottomLeftIdx]
    )
}

// Select best 3 patterns from >3 candidates using the isosceles triangle scoring.
// Returns exactly 3 patterns.
export function selectBestThree(patterns: FinderPattern[]): FinderPattern[] {
    if (patterns.length <= 3) return patterns
    return selectBestPatterns(patterns)
}

// Score a triple for quality: area, side ratio consistency, module size consistency.
// Higher score = better triple. Used for multi-triple retry in the scanner facade.
export function scoreTriple(p0: FinderPattern, p1: FinderPattern, p2: FinderPattern): double {
    const area: double = Math.abs((p0.x * (p1.y - p2.y) +
        p1.x * (p2.y - p0.y) +
        p2.x * (p0.y - p1.y)) / 2.0)
    const d01: double = Math.sqrt((p0.x - p1.x) * (p0.x - p1.x) + (p0.y - p1.y) * (p0.y - p1.y))
    const d02: double = Math.sqrt((p0.x - p2.x) * (p0.x - p2.x) + (p0.y - p2.y) * (p0.y - p2.y))
    const d12: double = Math.sqrt((p1.x - p2.x) * (p1.x - p2.x) + (p1.y - p2.y) * (p1.y - p2.y))
    const sides: double[] = [d01, d02, d12]
    // Sort ascending
    for (let si: int = 0; si < 2; si++) {
        for (let sj: int = si + 1; sj < 3; sj++) {
            if (sides[si] > sides[sj]) {
                const tmp: double = sides[si]
                sides[si] = sides[sj]
                sides[sj] = tmp
            }
        }
    }
    const ratioPenalty: double = sides[0] > 0.0 ? Math.abs(sides[0] / sides[1] - 1.0) : 10.0
    const ms1: double = p0.estimatedModuleSize
    const ms2: double = p1.estimatedModuleSize
    const ms3: double = p2.estimatedModuleSize
    const avgMs: double = (ms1 + ms2 + ms3) / 3.0
    const msPenalty: double = avgMs > 0.0 ?
        (Math.abs(ms1 - avgMs) + Math.abs(ms2 - avgMs) + Math.abs(ms3 - avgMs)) / avgMs : 10.0
    return area / (1.0 + ratioPenalty * 5.0 + msPenalty * 3.0)
}

// Get candidate triples sorted by score, up to maxCount.
export function getCandidateTriples(patterns: FinderPattern[], maxCount: int): FinderPattern[][] {
    if (patterns.length <= 3) return [patterns]
    const n: int = patterns.length
    const scores: double[] = []
    const tripleIndices: int[] = []
    for (let ii: int = 0; ii < n - 2; ii++) {
        for (let jj: int = ii + 1; jj < n - 1; jj++) {
            for (let kk: int = jj + 1; kk < n; kk++) {
                scores.push(scoreTriple(patterns[ii], patterns[jj], patterns[kk]))
                tripleIndices.push(ii * n * n + jj * n + kk)
            }
        }
    }

    const result: FinderPattern[][] = []
    const used: boolean[] = []
    for (let s: int = 0; s < scores.length; s++) used.push(false)
    const limit: int = Math.min(maxCount, scores.length).toInt()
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

// Backward-compatible alias: FinderPatternResult matches the old export type.
export class FinderPatternResult {
    public readonly x: number
    public readonly y: number
    public readonly estimatedModuleSize: number

    public constructor(x: number, y: number, estimatedModuleSize: number) {
        this.x = x
        this.y = y
        this.estimatedModuleSize = estimatedModuleSize
    }
}
