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

// BitMatrix rotation and mirroring utilities.
// BitMatrix rotation utilities.

import { BitMatrix } from "../shared/bit-matrix"

// Rotate a BitMatrix 90 degrees counter-clockwise.
// Returns a new BitMatrix with swapped dimensions.
// Pixel at (x, y) in the original maps to (y, newWidth - 1 - x) in the result.
// This is new matrix rotated 90 degrees counter-clockwise.
export function rotate90(matrix: BitMatrix): BitMatrix {
    const newWidth: int = matrix.height
    const newHeight: int = matrix.width
    const result: BitMatrix = new BitMatrix(newWidth, newHeight)

    for (let y: int = 0; y < matrix.height; y++) {
        for (let x: int = 0; x < matrix.width; x++) {
            if (matrix.get(x, y)) {
                // 90 CCW: (x, y) -> (y, width-1-x) in original coordinates
                // new matrix has newWidth=oldHeight, newHeight=oldWidth
                // newX = y, newY = oldWidth - 1 - x
                result.set(y, matrix.width - 1 - x)
            }
        }
    }
    return result
}

// Rotate a BitMatrix 180 degrees.
// Returns a new BitMatrix with same dimensions, all pixels mirrored both ways.
export function rotate180(matrix: BitMatrix): BitMatrix {
    const result: BitMatrix = new BitMatrix(matrix.width, matrix.height)
    for (let y: int = 0; y < matrix.height; y++) {
        for (let x: int = 0; x < matrix.width; x++) {
            if (matrix.get(x, y)) {
                result.set(matrix.width - 1 - x, matrix.height - 1 - y)
            }
        }
    }
    return result
}

// Transpose a BitMatrix (mirror along the main diagonal).
// Returns a new BitMatrix with swapped dimensions.
// Pixel at (x, y) maps to (y, x) in the result.
export function transpose(matrix: BitMatrix): BitMatrix {
    const result: BitMatrix = new BitMatrix(matrix.height, matrix.width)
    for (let y: int = 0; y < matrix.height; y++) {
        for (let x: int = 0; x < matrix.width; x++) {
            if (matrix.get(x, y)) {
                result.set(y, x)
            }
        }
    }
    return result
}

// Invert all bits in a BitMatrix (dark <-> light).
// Returns a new BitMatrix with all bits flipped.
export function invert(matrix: BitMatrix): BitMatrix {
    const result: BitMatrix = new BitMatrix(matrix.width, matrix.height)
    for (let y: int = 0; y < matrix.height; y++) {
        for (let x: int = 0; x < matrix.width; x++) {
            if (!matrix.get(x, y)) {
                result.set(x, y)
            }
        }
    }
    return result
}

// Rotate a BitMatrix by the given number of 90-degree counter-clockwise steps.
// steps: 0 = identity, 1 = 90 CCW, 2 = 180, 3 = 270 CCW.
export function rotateN(matrix: BitMatrix, steps: int): BitMatrix {
    const s: int = ((steps % 4) + 4) % 4  // normalize to 0..3
    let result: BitMatrix = matrix
    for (let i: int = 0; i < s; i++) {
        result = rotate90(result)
    }
    return result
}
