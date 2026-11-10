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

// Efficient packed boolean matrix and bit array.
// Bits are stored in int[], 32 bits per int, LSB-first within each int.
// Width is padded to a 32-bit boundary so each row starts on an int boundary.

export class BitArray {
    private bits: int[]
    private _size: int

    constructor(size: int) {
        this._size = size
        const len: int = (size + 31) / 32
        this.bits = []
        for (let i: int = 0; i < len; i++) {
            this.bits.push(0)
        }
    }

    get size(): int {
        return this._size
    }

    get(i: int): boolean {
        return (this.bits[i / 32] & (1 << (i & 31))) !== 0
    }

    set(i: int): void {
        this.bits[i / 32] |= 1 << (i & 31)
    }

    clear(): void {
        for (let i: int = 0; i < this.bits.length; i++) {
            this.bits[i] = 0
        }
    }

    // Set 32 bits starting at bit index i.
    setBulk(i: int, newBits: int): void {
        this.bits[i / 32] = newBits
    }

    // Get the underlying int array (for fast row copy).
    getBitArray(): int[] {
        return this.bits
    }
}

export class BitMatrix {
    private bits: int[]
    readonly width: int
    readonly height: int
    private rowStride: int  // ints per row = ceil(width / 32)

    constructor(width: int, height: int) {
        if (width < 1 || height < 1) {
            throw new Error("Both dimensions must be greater than 0")
        }
        this.width = width
        this.height = height
        this.rowStride = (width + 31) / 32
        const totalInts: int = this.rowStride * height
        this.bits = []
        for (let i: int = 0; i < totalInts; i++) {
            this.bits.push(0)
        }
    }

    // Get bit at (x, y). Returns true if set (black).
    get(x: int, y: int): boolean {
        const offset: int = y * this.rowStride + (x / 32)
        return ((this.bits[offset] >>> (x & 31)) & 1) !== 0
    }

    // Set bit at (x, y) to true (black).
    set(x: int, y: int): void {
        const offset: int = y * this.rowStride + (x / 32)
        this.bits[offset] |= 1 << (x & 31)
    }

    // Set bit at (x, y) to the given value.
    setValue(x: int, y: int, value: boolean): void {
        if (value) {
            this.set(x, y)
        } else {
            this.unset(x, y)
        }
    }

    // Unset bit at (x, y) (set to white).
    unset(x: int, y: int): void {
        const offset: int = y * this.rowStride + (x / 32)
        this.bits[offset] &= ~(1 << (x & 31))
    }

    // Flip bit at (x, y).
    flip(x: int, y: int): void {
        const offset: int = y * this.rowStride + (x / 32)
        this.bits[offset] ^= 1 << (x & 31)
    }

    // Extract row y into a BitArray for fast horizontal scanning.
    getRow(y: int, row: BitArray): BitArray {
        let result: BitArray = row
        if (row.size < this.width) {
            result = new BitArray(this.width)
        } else {
            result.clear()
        }
        const offset: int = y * this.rowStride
        for (let x: int = 0; x < this.rowStride; x++) {
            result.setBulk(x * 32, this.bits[offset + x])
        }
        return result
    }

    // Construct from a boolean grid (backward compatibility).
    static fromBooleanGrid(grid: boolean[][]): BitMatrix {
        const h: int = grid.length
        const w: int = grid[0].length
        const matrix: BitMatrix = new BitMatrix(w, h)
        for (let y: int = 0; y < h; y++) {
            for (let x: int = 0; x < w; x++) {
                if (grid[y][x]) {
                    matrix.set(x, y)
                }
            }
        }
        return matrix
    }

    // Convert back to boolean grid for passing to QrDecoder.decode().
    toBooleanGrid(): boolean[][] {
        const grid: boolean[][] = []
        for (let y: int = 0; y < this.height; y++) {
            const row: boolean[] = []
            for (let x: int = 0; x < this.width; x++) {
                row.push(this.get(x, y))
            }
            grid.push(row)
        }
        return grid
    }
}
