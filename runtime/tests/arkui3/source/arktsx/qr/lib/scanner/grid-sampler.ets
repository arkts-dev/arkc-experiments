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

// Grid sampling through perspective transform.
// Grid sampling through perspective transform for QR code decoding
// for backward compatibility with QrDecoder.decode().
//
// For each module (row, col) in the output grid:
//   1. Map (col + 0.5, row + 0.5) through the perspective transform to get pixel coordinates.
//   2. Sample the BitMatrix at that position.
//   3. If moduleSize >= 6, use 3x3 block sampling for robustness.

import { BitMatrix } from "../shared/bit-matrix"
import { PerspectiveTransform } from "./perspective"

// Sample a QR module grid from a BitMatrix using a perspective transform.
// Returns a boolean[][] grid of size dimension x dimension.
export function sampleGrid(
    matrix: BitMatrix,
    transform: PerspectiveTransform,
    dimension: int,
    moduleSize: double
): boolean[][] {
    const grid: boolean[][] = []
    const pt: double[] = [0.0, 0.0]

    for (let row: int = 0; row < dimension; row++) {
        const qrRow: boolean[] = []
        const iValue: double = row.toDouble() + 0.5
        for (let col: int = 0; col < dimension; col++) {
            // Map module center through perspective transform
            transform.transformPoint(col.toDouble() + 0.5, iValue, pt)
            qrRow.push(sampleModule(matrix, pt[0], pt[1], moduleSize))
        }
        grid.push(qrRow)
    }
    return grid
}

// Sample a single module center from the BitMatrix.
// If moduleSize < 6: single-point sample (nearest neighbor).
// If moduleSize >= 6: 3x3 block sample around center, threshold at >= 5 dark pixels.
function sampleModule(matrix: BitMatrix, px: double, py: double, moduleSize: double): boolean {
    if (moduleSize < 6.0) {
        const ix: int = Math.round(px).toInt()
        const iy: int = Math.round(py).toInt()
        if (ix < 0 || ix >= matrix.width || iy < 0 || iy >= matrix.height) return false
        return matrix.get(ix, iy)
    }

    // 3x3 block sampling for larger modules
    let darkCount: int = 0
    const offset: double = moduleSize * 0.25
    for (let dy: int = -1; dy <= 1; dy++) {
        for (let dx: int = -1; dx <= 1; dx++) {
            const ix: int = Math.round(px + dx.toDouble() * offset).toInt()
            const iy: int = Math.round(py + dy.toDouble() * offset).toInt()
            if (ix >= 0 && ix < matrix.width && iy >= 0 && iy < matrix.height) {
                if (matrix.get(ix, iy)) darkCount++
            }
        }
    }
    return darkCount >= 5
}
