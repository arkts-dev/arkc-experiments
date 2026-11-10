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

// Shared types, lookup tables, and helpers for QR encoder and decoder.

// Debug logging toggle — set to true to enable verbose decoder diagnostics.
export let QR_DEBUG: boolean = false

export class Ecc {
    public static readonly LOW: Ecc = new Ecc(0, 1);
    public static readonly MEDIUM: Ecc = new Ecc(1, 0);
    public static readonly QUARTILE: Ecc = new Ecc(2, 3);
    public static readonly HIGH: Ecc = new Ecc(3, 2);

    public readonly ordinal: int
    public readonly formatBits: int

    private constructor(ordinal: int, formatBits: int) {
        this.formatBits = formatBits
        this.ordinal = ordinal
    }
}

export class Mode {
    public static readonly NUMERIC: Mode = new Mode(0x1, [10, 12, 14]);
    public static readonly ALPHANUMERIC: Mode = new Mode(0x2, [9, 11, 13]);
    public static readonly BYTE: Mode = new Mode(0x4, [8, 16, 16]);
    public static readonly KANJI: Mode = new Mode(0x8, [8, 10, 12]);
    public static readonly ECI: Mode = new Mode(0x7, [0, 0, 0]);

    public readonly modeBits: int
    private readonly numBitsCharCount: [int, int, int]

    private constructor(modeBits: int, numBitsCharCount: [int, int, int]) {
        this.numBitsCharCount = numBitsCharCount
        this.modeBits = modeBits
    }

    public numCharCountBits(ver: int): int {
        if (ver <= 9) {
            return this.numBitsCharCount[0];
        } else if (ver <= 26) {
            return this.numBitsCharCount[1];
        } else {
            return this.numBitsCharCount[2];
        }
    }

    public static fromModeBits(bits: int): Mode {
        if (bits == Mode.NUMERIC.modeBits) return Mode.NUMERIC;
        if (bits == Mode.ALPHANUMERIC.modeBits) return Mode.ALPHANUMERIC;
        if (bits == Mode.BYTE.modeBits) return Mode.BYTE;
        if (bits == Mode.KANJI.modeBits) return Mode.KANJI;
        if (bits == Mode.ECI.modeBits) return Mode.ECI;
        throw new Error("Invalid mode bits: " + bits.toString());
    }
}

export function getBit(x: int, i: int): boolean {
    return ((x >>> i) & 1) != 0;
}

export function assert(cond: boolean): void {
    if (!cond)
        throw new Error("Assertion error");
}

export const ECC_CODEWORDS_PER_BLOCK: Array<Array<int>> = [
    [-1, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
    [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28],
    [-1, 13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
    [-1, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
];

export const NUM_ERROR_CORRECTION_BLOCKS: Array<Array<int>> = [
    [-1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25],
    [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49],
    [-1, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68],
    [-1, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81],
];

export const MIN_VERSION: int = 1;
export const MAX_VERSION: int = 40;

export function getNumRawDataModules(ver: int): int {
    if (ver < MIN_VERSION || ver > MAX_VERSION)
        throw new RangeError("Version number out of range");
    let result: int = (16 * ver + 128) * ver + 64;
    if (ver >= 2) {
        const numAlign: int = Math.floor(ver / 7).toInt() + 2;
        result -= (25 * numAlign - 10) * numAlign - 55;
        if (ver >= 7)
            result -= 36;
    }
    return result;
}

export function getNumDataCodewords(ver: int, ecl: Ecc): int {
    return Math.floor(getNumRawDataModules(ver) / 8).toInt() -
        ECC_CODEWORDS_PER_BLOCK[ecl.ordinal][ver] *
        NUM_ERROR_CORRECTION_BLOCKS[ecl.ordinal][ver];
}

export function getAlignmentPatternPositions(version: int): Array<int> {
    if (version == 1)
        return [];
    const numAlign: int = Math.floor(version / 7).toInt() + 2;
    const step: int = (version == 32) ? 26 :
        (Math.ceil((version * 4 + 4) / (numAlign * 2 - 2)) * 2).toInt()
    let result: Array<int> = [6];
    for (let pos = version * 4 + 17 - 7; result.length < numAlign; pos -= step)
        result.splice(1, 0, pos);
    return result;
}
