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

// BitMatrix-like operations tests.
// Since the QR module uses boolean[][] grids internally rather than a separate
// BitMatrix class, we test the boolean[][] grid operations that serve the same
// purpose. 

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, Ecc } from "arktsx.qr"
import { Libc } from "arktsx.libc"

// Create a blank grid of given size.
function createEmptyGrid(size: int): boolean[][] {
    let grid: boolean[][] = []
    for (let y: int = 0; y < size; y++) {
        let row: boolean[] = []
        for (let x: int = 0; x < size; x++) {
            row.push(false)
        }
        grid.push(row)
    }
    return grid
}

// Get a value from the grid.
function getModule(grid: boolean[][], x: int, y: int): boolean {
    return grid[y][x]
}

// Set a value in the grid.
function setModule(grid: boolean[][], x: int, y: int, value: boolean): void {
    grid[y][x] = value
}

// Flip a value in the grid.
function flipModule(grid: boolean[][], x: int, y: int): void {
    grid[y][x] = !grid[y][x]
}

// Rotate grid 90 degrees clockwise.
function rotate90(grid: boolean[][]): boolean[][] {
    const size: int = grid.length
    const width: int = grid[0].length
    let result: boolean[][] = []
    for (let y: int = 0; y < width; y++) {
        let row: boolean[] = []
        for (let x: int = 0; x < size; x++) {
            row.push(grid[size - 1 - x][y])
        }
        result.push(row)
    }
    return result
}

// Rotate grid 180 degrees.
function rotate180(grid: boolean[][]): boolean[][] {
    const height: int = grid.length
    const width: int = grid[0].length
    let result: boolean[][] = []
    for (let y: int = 0; y < height; y++) {
        let row: boolean[] = []
        for (let x: int = 0; x < width; x++) {
            row.push(grid[height - 1 - y][width - 1 - x])
        }
        result.push(row)
    }
    return result
}

// Rotate grid 270 degrees clockwise (= 90 counter-clockwise).
function rotate270(grid: boolean[][]): boolean[][] {
    const size: int = grid.length
    const width: int = grid[0].length
    let result: boolean[][] = []
    for (let y: int = 0; y < width; y++) {
        let row: boolean[] = []
        for (let x: int = 0; x < size; x++) {
            row.push(grid[x][width - 1 - y])
        }
        result.push(row)
    }
    return result
}

// Check two grids are equal.
function gridsEqual(a: boolean[][], b: boolean[][]): boolean {
    if (a.length != b.length) return false
    for (let y: int = 0; y < a.length; y++) {
        if (a[y].length != b[y].length) return false
        for (let x: int = 0; x < a[y].length; x++) {
            if (a[y][x] != b[y][x]) return false
        }
    }
    return true
}

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("Bit Matrix") {

        test("get/set individual bits") {
            const size: int = 21
            const grid: boolean[][] = createEmptyGrid(size)
            // Set bits at known positions
            setModule(grid, 0, 0, true)
            setModule(grid, 5, 3, true)
            setModule(grid, 20, 20, true)
            setModule(grid, 10, 10, true)
            // Verify
            Assert.isTrue(getModule(grid, 0, 0))
            Assert.isTrue(getModule(grid, 5, 3))
            Assert.isTrue(getModule(grid, 20, 20))
            Assert.isTrue(getModule(grid, 10, 10))
            // Others should be false
            Assert.isFalse(getModule(grid, 1, 1))
            Assert.isFalse(getModule(grid, 19, 19))
        }

        test("flip toggles bits") {
            const size: int = 21
            const grid: boolean[][] = createEmptyGrid(size)
            Assert.isFalse(getModule(grid, 5, 5))
            flipModule(grid, 5, 5)
            Assert.isTrue(getModule(grid, 5, 5))
            flipModule(grid, 5, 5)
            Assert.isFalse(getModule(grid, 5, 5))
        }

        test("fromBooleanGrid roundtrip via QrCode.getGrid") {
            const qr: QrCode = QrCode.encodeText("GRID", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            // Verify grid matches getModule for every position
            const size: int = qr.size
            let match: boolean = true
            for (let y: int = 0; y < size; y++) {
                for (let x: int = 0; x < size; x++) {
                    if (grid[y][x] != qr.getModule(x, y)) {
                        match = false
                    }
                }
            }
            Assert.isTrue(match, "getGrid and getModule should return identical values")
        }

        test("rotation 90 degrees") {
            // Create 3x3 grid with known pattern
            // .X.   (1,0)
            // ..X   (2,1)
            // X..   (0,2)
            let grid: boolean[][] = createEmptyGrid(3)
            setModule(grid, 1, 0, true)
            setModule(grid, 2, 1, true)
            setModule(grid, 0, 2, true)
            // Rotate 90 CW:
            // X..   (0,0)  was (0,2)
            // ..X   (2,1)  was (1,0)
            // .X.   (1,2)  was (2,1)
            const rotated: boolean[][] = rotate90(grid)
            Assert.isTrue(getModule(rotated, 0, 0))  // from (0,2)
            Assert.isTrue(getModule(rotated, 2, 1))  // from (1,0)
            Assert.isTrue(getModule(rotated, 1, 2))  // from (2,1)
            Assert.isFalse(getModule(rotated, 1, 1)) // center empty
            Assert.isFalse(getModule(rotated, 2, 2)) // corner empty
        }

        test("rotation 180 degrees") {
            // Same 3x3 grid: (1,0), (2,1), (0,2)
            let grid: boolean[][] = createEmptyGrid(3)
            setModule(grid, 1, 0, true)  // (1,0)
            setModule(grid, 2, 1, true)  // (2,1)
            setModule(grid, 0, 2, true)  // (0,2)
            // Rotate 180: (x,y) -> (2-x, 2-y)
            // (1,0) -> (1,2), (2,1) -> (0,1), (0,2) -> (2,0)
            const rotated: boolean[][] = rotate180(grid)
            Assert.isTrue(getModule(rotated, 1, 2))  // from (1,0)
            Assert.isTrue(getModule(rotated, 0, 1))  // from (2,1)
            Assert.isTrue(getModule(rotated, 2, 0))  // from (0,2)
        }

        test("rotation 90+270 = identity") {
            const qr: QrCode = QrCode.encodeText("ROTATE", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const rotated90: boolean[][] = rotate90(grid)
            const rotatedBack: boolean[][] = rotate270(rotated90)
            Assert.isTrue(gridsEqual(grid, rotatedBack), "Rotate 90 then 270 should be identity")
        }

        test("rotation 180x2 = identity") {
            const qr: QrCode = QrCode.encodeText("ROT180", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const rotated: boolean[][] = rotate180(rotate180(grid))
            Assert.isTrue(gridsEqual(grid, rotated), "Rotate 180 twice should be identity")
        }

        test("large grid V40 (177x177) corner bits") {
            // V40 has size = 40*4+17 = 177
            const size: int = 177
            const grid: boolean[][] = createEmptyGrid(size)
            setModule(grid, 0, 0, true)
            setModule(grid, 176, 0, true)
            setModule(grid, 0, 176, true)
            setModule(grid, 176, 176, true)
            Assert.isTrue(getModule(grid, 0, 0))
            Assert.isTrue(getModule(grid, 176, 0))
            Assert.isTrue(getModule(grid, 0, 176))
            Assert.isTrue(getModule(grid, 176, 176))
            Assert.isFalse(getModule(grid, 88, 88))
        }

        test("grid row access is consistent") {
            const qr: QrCode = QrCode.encodeText("ROWTEST", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            // Verify each row has the correct length
            for (let y: int = 0; y < size; y++) {
                Assert.equal(grid[y].length, size)
            }
        }

        test("finder pattern modules are correct") {
            // Every QR code has 3 finder patterns, each 7x7, in the corners.
            // The center (3,3) of each finder pattern must be dark.
            const qr: QrCode = QrCode.encodeText("FINDER", Ecc.LOW)
            const size: int = qr.size
            // Top-left finder pattern center: (3, 3)
            Assert.isTrue(qr.getModule(3, 3), "TL finder center should be dark")
            // Top-right finder pattern center: (size-4, 3)
            Assert.isTrue(qr.getModule(size - 4, 3), "TR finder center should be dark")
            // Bottom-left finder pattern center: (3, size-4)
            Assert.isTrue(qr.getModule(3, size - 4), "BL finder center should be dark")
            // Outer border of TL finder: all corners of the 7x7 area
            Assert.isTrue(qr.getModule(0, 0), "TL corner of TL finder border")
            Assert.isTrue(qr.getModule(6, 0), "TR corner of TL finder border")
            Assert.isTrue(qr.getModule(0, 6), "BL corner of TL finder border")
            Assert.isTrue(qr.getModule(6, 6), "BR corner of TL finder border")
        }

        test("timing pattern alternating") {
            // Between finder patterns, the timing pattern alternates
            const qr: QrCode = QrCode.encodeText("TIMING", Ecc.LOW)
            const size: int = qr.size
            // Timing pattern runs from (6, 8) to (6, size-9) vertically
            // and from (8, 6) to (size-9, 6) horizontally
            // Starting at position 8, it alternates dark/light
            for (let i: int = 8; i < size - 8; i += 2) {
                Assert.isTrue(qr.getModule(6, i), "Timing pattern at (6," + i.toString() + ") should be dark")
                if (i + 1 < size - 8) {
                    Assert.isFalse(qr.getModule(6, i + 1), "Timing pattern at (6," + (i + 1).toString() + ") should be light")
                }
            }
        }
    }
}
