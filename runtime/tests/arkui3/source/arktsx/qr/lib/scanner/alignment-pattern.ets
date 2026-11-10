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

// Alignment pattern finder for QR codes..
// Alignment patterns are smaller concentric-square markers (1:1:1 ratio) found at
// known positions in QR codes version 2 and above.
//
// Operates on BitMatrix (already binarized).

import { BitMatrix } from "../shared/bit-matrix"
import { FinderPattern } from "./finder-pattern"

// Alignment pattern candidate with position and estimated module size.
class AlignmentPattern {
    x: double
    y: double
    estimatedModuleSize: double

    constructor(x: double, y: double, estimatedModuleSize: double) {
        this.x = x
        this.y = y
        this.estimatedModuleSize = estimatedModuleSize
    }

    aboutEquals(moduleSize: double, i: double, j: double): boolean {
        if (Math.abs(i - this.y) <= moduleSize && Math.abs(j - this.x) <= moduleSize) {
            const moduleSizeDiff: double = Math.abs(moduleSize - this.estimatedModuleSize)
            return moduleSizeDiff <= 1.0 || moduleSizeDiff <= this.estimatedModuleSize
        }
        return false
    }

    combineEstimate(i: double, j: double, newModuleSize: double): AlignmentPattern {
        return new AlignmentPattern(
            (this.x + j) / 2.0,
            (this.y + i) / 2.0,
            (this.estimatedModuleSize + newModuleSize) / 2.0
        )
    }
}

// Check if a 3-element state array matches the 1:1:1 alignment pattern ratio.
function foundPatternCross(stateCount: int[], moduleSize: double): boolean {
    const maxVariance: double = moduleSize / 2.0
    for (let i: int = 0; i < 3; i++) {
        if (Math.abs(moduleSize - stateCount[i].toDouble()) >= maxVariance) {
            return false
        }
    }
    return true
}

// Compute center from end of scan and state counts (for 3-element pattern).
function centerFromEnd3(stateCount: int[], end: int): double {
    return (end.toDouble() - stateCount[2].toDouble()) - stateCount[1].toDouble() / 2.0
}

// Vertical cross-check for alignment pattern.
function crossCheckVertical(matrix: BitMatrix, startI: int, centerJ: int,
    maxCount: int, originalStateCountTotal: int, moduleSize: double): double {
    const maxI: int = matrix.height
    const stateCount: int[] = [0, 0, 0]

    // Count up from center
    let i: int = startI
    while (i >= 0 && matrix.get(centerJ, i) && stateCount[1] <= maxCount) {
        stateCount[1]++
        i--
    }
    if (i < 0 || stateCount[1] > maxCount) return -1.0

    while (i >= 0 && !matrix.get(centerJ, i) && stateCount[0] <= maxCount) {
        stateCount[0]++
        i--
    }
    if (stateCount[0] > maxCount) return -1.0

    // Count down from center
    i = startI + 1
    while (i < maxI && matrix.get(centerJ, i) && stateCount[1] <= maxCount) {
        stateCount[1]++
        i++
    }
    if (i === maxI || stateCount[1] > maxCount) return -1.0

    while (i < maxI && !matrix.get(centerJ, i) && stateCount[2] <= maxCount) {
        stateCount[2]++
        i++
    }
    if (stateCount[2] > maxCount) return -1.0

    const stateCountTotal: int = stateCount[0] + stateCount[1] + stateCount[2]
    if (5 * Math.abs(stateCountTotal - originalStateCountTotal) >= 2 * originalStateCountTotal) {
        return -1.0
    }

    return foundPatternCross(stateCount, moduleSize) ? centerFromEnd3(stateCount, i) : -1.0
}

// Find alignment pattern near the estimated position.
// Row-scanning with 1:1:1 ratio detection + vertical cross-check.
//
// Parameters:
//   matrix     - binarized image
//   tl, tr, bl - ordered finder patterns (top-left, top-right, bottom-left)
//   moduleSize - estimated module size from finder patterns
//   dimension  - QR dimension (version*4 + 17)
//   apModule   - alignment pattern module coordinate (from getAlignmentPatternPositions)
//
// Returns the alignment pattern as a FinderPattern, or undefined if not found.
export function findAlignmentPattern(
    matrix: BitMatrix,
    tl: FinderPattern, tr: FinderPattern, bl: FinderPattern,
    moduleSize: double, dimension: int, apModule: int
): FinderPattern | undefined {
    // Estimate bottom-right corner
    const brX: double = tr.x + bl.x - tl.x
    const brY: double = tr.y + bl.y - tl.y

    // Apply correction factor for alignment pattern position
    const correction: double = 1.0 - 3.0 / (dimension - 7).toDouble()
    const estX: double = tl.x + correction * (brX - tl.x)
    const estY: double = tl.y + correction * (brY - tl.y)

    // Search area around estimated position
    const searchRadius: int = Math.ceil(moduleSize * 4).toInt()
    const startX: int = Math.max(0, Math.floor(estX).toInt() - searchRadius).toInt()
    const startY: int = Math.max(0, Math.floor(estY).toInt() - searchRadius).toInt()
    const endX: int = Math.min(matrix.width - 1, Math.floor(estX).toInt() + searchRadius).toInt()
    const endY: int = Math.min(matrix.height - 1, Math.floor(estY).toInt() + searchRadius).toInt()

    const searchWidth: int = endX - startX + 1
    const searchHeight: int = endY - startY + 1
    const middleI: int = startY + searchHeight / 2

    const possibleCenters: AlignmentPattern[] = []
    const stateCount: int[] = [0, 0, 0]

    // Scan rows from middle outward
    for (let iGen: int = 0; iGen < searchHeight; iGen++) {
        const i: int = middleI + ((iGen & 1) === 0 ? (iGen + 1) / 2 : -((iGen + 1) / 2))
        if (i < startY || i > endY) continue

        stateCount[0] = 0
        stateCount[1] = 0
        stateCount[2] = 0
        let j: int = startX

        // Skip leading white pixels
        while (j <= endX && !matrix.get(j, i)) {
            j++
        }

        let currentState: int = 0
        while (j <= endX) {
            if (matrix.get(j, i)) {
                // Black pixel
                if (currentState === 1) {
                    stateCount[1]++
                } else {
                    if (currentState === 2) {
                        // Completed a potential alignment pattern
                        if (foundPatternCross(stateCount, moduleSize)) {
                            const confirmed: AlignmentPattern | undefined = handlePossibleCenter(
                                possibleCenters, matrix, stateCount, i, j, moduleSize)
                            if (confirmed !== undefined) {
                                return new FinderPattern(confirmed.x, confirmed.y, confirmed.estimatedModuleSize)
                            }
                        }
                        stateCount[0] = stateCount[2]
                        stateCount[1] = 1
                        stateCount[2] = 0
                        currentState = 1
                    } else {
                        currentState++
                        stateCount[currentState]++
                    }
                }
            } else {
                // White pixel
                if (currentState === 1) {
                    currentState++
                }
                stateCount[currentState]++
            }
            j++
        }

        // Check pattern at end of row
        if (foundPatternCross(stateCount, moduleSize)) {
            const confirmed: AlignmentPattern | undefined = handlePossibleCenter(
                possibleCenters, matrix, stateCount, i, endX, moduleSize)
            if (confirmed !== undefined) {
                return new FinderPattern(confirmed.x, confirmed.y, confirmed.estimatedModuleSize)
            }
        }
    }

    // Return best guess if we have any candidates
    if (possibleCenters.length > 0) {
        const best: AlignmentPattern = possibleCenters[0]
        return new FinderPattern(best.x, best.y, best.estimatedModuleSize)
    }

    return undefined
}

// Handle a potential alignment pattern center.
function handlePossibleCenter(possibleCenters: AlignmentPattern[], matrix: BitMatrix,
    stateCount: int[], i: int, j: int, moduleSize: double): AlignmentPattern | undefined {
    const stateCountTotal: int = stateCount[0] + stateCount[1] + stateCount[2]
    const centerJ: double = centerFromEnd3(stateCount, j)
    const centerI: double = crossCheckVertical(matrix, i, Math.floor(centerJ).toInt(),
        2 * stateCount[1], stateCountTotal, moduleSize)
    if (centerI >= 0.0) {
        const estimatedModuleSize: double = stateCountTotal.toDouble() / 3.0
        for (let idx: int = 0; idx < possibleCenters.length; idx++) {
            const center: AlignmentPattern = possibleCenters[idx]
            if (center.aboutEquals(estimatedModuleSize, centerI, centerJ)) {
                return center.combineEstimate(centerI, centerJ, estimatedModuleSize)
            }
        }
        possibleCenters.push(new AlignmentPattern(centerJ, centerI, estimatedModuleSize))
    }
    return undefined
}
