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

// Format info and version info decoding with BCH error correction.

import { Ecc, QR_DEBUG } from "../shared/qrcode-shared"
import { FinderPatternResult } from "../scanner/finder-pattern"
import { QrDecodeError } from "./qrcode-decoder-error"

export class FormatInfo {
    public readonly ecl: Ecc
    public readonly maskPattern: int

    public constructor(ecl: Ecc, maskPattern: int) {
        this.ecl = ecl
        this.maskPattern = maskPattern
    }
}

export class FormatInfoCandidate {
    public readonly info: FormatInfo
    public readonly distance: int

    public constructor(info: FormatInfo, distance: int) {
        this.info = info
        this.distance = distance
    }
}

// Compute the 15-bit format codeword for a given 5-bit data value.
// Same computation as the encoder's drawFormatBits.
function computeFormatCodeword(data: int): int {
    // data is 5 bits
    let rem: int = data;
    for (let i = 0; i < 10; i++)
        rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
    return ((data << 10) | rem) ^ 0x5412;
}

// Count number of differing bits between two 15-bit values
function hammingDistance(a: int, b: int): int {
    let xor: int = a ^ b;
    let count: int = 0;
    for (let i = 0; i < 15; i++) {
        if ((xor & 1) != 0) count++;
        xor >>= 1;
    }
    return count;
}

// Decode format info from the QR grid
export function decodeFormatInfo(grid: boolean[][], finders: FinderPatternResult[]): FormatInfo {
    const size: int = grid.length;

    // Read format info from location 1 (around top-left finder)
    // Encoder places via setFunctionModule(x, y, ...) which does modules[y][x]:
    //   bit i (0-5): modules[i][8], bit 6: modules[7][8], bit 7: modules[8][8],
    //   bit 8: modules[8][7], bits 9-14: modules[8][14-i]
    let bits1: int = 0;
    for (let i = 0; i <= 5; i++)
        bits1 |= (grid[i][8] ? 1 : 0) << i;
    bits1 |= (grid[7][8] ? 1 : 0) << 6;
    bits1 |= (grid[8][8] ? 1 : 0) << 7;
    bits1 |= (grid[8][7] ? 1 : 0) << 8;
    for (let i = 9; i <= 14; i++)
        bits1 |= (grid[8][14 - i] ? 1 : 0) << i;

    // Read format info from location 2
    // Encoder: bits 0-7 horizontal (modules[8][size-1-i]), bits 8-14 vertical (modules[size-15+i][8])
    // Dark module at modules[size-8][8] is NOT format info — skip it
    let bits2: int = 0;
    for (let i = 0; i <= 7; i++)
        bits2 |= (grid[8][size - 1 - i] ? 1 : 0) << i;
    for (let i = 8; i <= 14; i++)
        bits2 |= (grid[size - 15 + i][8] ? 1 : 0) << i;

    // Brute-force decode: try all 32 possible format data values
    let bestData: int = -1;
    let bestDist: int = 100;

    for (let data: int = 0; data < 32; data++) {
        const expected: int = computeFormatCodeword(data);
        const d1: int = hammingDistance(bits1, expected);
        const d2: int = hammingDistance(bits2, expected);
        const d: int = Math.min(d1, d2).toInt();
        if (d < bestDist) {
            bestDist = d;
            bestData = data;
        }
    }

    if (bestData == -1 || bestDist > 3)
        throw new QrDecodeError("format-info", "Cannot decode format info (best distance " + bestDist.toString() + ")");

    if (QR_DEBUG) {
        console.log("[QR-DECODE] formatInfo: bits1=0x" + bits1.toString(16) + " bits2=0x" + bits2.toString(16) +
            " bestData=" + bestData.toString() + " bestDist=" + bestDist.toString());
    }

    // Extract ECC level (bits 3-4) and mask pattern (bits 0-2)
    const eclBits: int = (bestData >>> 3) & 0x03;
    const maskPattern: int = bestData & 0x07;

    return new FormatInfo(eclFromFormatBits(eclBits), maskPattern);
}

// Return all format info candidates sorted by Hamming distance (best first).
// Used when the primary candidate has high distance (>1), meaning it may be wrong.
export function decodeFormatInfoCandidates(grid: boolean[][]): FormatInfoCandidate[] {
    const size: int = grid.length;

    let bits1: int = 0;
    for (let i: int = 0; i <= 5; i++)
        bits1 |= (grid[i][8] ? 1 : 0) << i;
    bits1 |= (grid[7][8] ? 1 : 0) << 6;
    bits1 |= (grid[8][8] ? 1 : 0) << 7;
    bits1 |= (grid[8][7] ? 1 : 0) << 8;
    for (let i: int = 9; i <= 14; i++)
        bits1 |= (grid[8][14 - i] ? 1 : 0) << i;

    let bits2: int = 0;
    for (let i: int = 0; i <= 7; i++)
        bits2 |= (grid[8][size - 1 - i] ? 1 : 0) << i;
    for (let i: int = 8; i <= 14; i++)
        bits2 |= (grid[size - 15 + i][8] ? 1 : 0) << i;

    let candidates: FormatInfoCandidate[] = []
    for (let data: int = 0; data < 32; data++) {
        const expected: int = computeFormatCodeword(data)
        const d1: int = hammingDistance(bits1, expected)
        const d2: int = hammingDistance(bits2, expected)
        const d: int = Math.min(d1, d2).toInt()
        const eclBits: int = (data >>> 3) & 0x03
        const maskPattern: int = data & 0x07
        candidates.push(new FormatInfoCandidate(
            new FormatInfo(eclFromFormatBits(eclBits), maskPattern), d))
    }

    // Sort by distance (ascending) — simple selection sort for 32 elements
    for (let i: int = 0; i < candidates.length - 1; i++) {
        let minIdx: int = i
        for (let j: int = i + 1; j < candidates.length; j++) {
            if (candidates[j].distance < candidates[minIdx].distance) minIdx = j
        }
        if (minIdx !== i) {
            const tmp: FormatInfoCandidate = candidates[i]
            candidates[i] = candidates[minIdx]
            candidates[minIdx] = tmp
        }
    }
    return candidates
}

function eclFromFormatBits(bits: int): Ecc {
    if (bits == 0) return Ecc.MEDIUM;
    if (bits == 1) return Ecc.LOW;
    if (bits == 2) return Ecc.HIGH;
    if (bits == 3) return Ecc.QUARTILE;
    throw new QrDecodeError("format-info", "Invalid ECC format bits: " + bits.toString());
}

// Compute 18-bit version codeword for given version number
function computeVersionCodeword(ver: int): int {
    let rem: int = ver;
    for (let i = 0; i < 12; i++)
        rem = (rem << 1) ^ ((rem >>> 11) * 0x1F25);
    return (ver << 12) | rem;
}

// Decode version info from the QR grid (only for versions 7+)
export function decodeVersionInfo(grid: boolean[][]): int {
    const size: int = grid.length;
    if (size < 45) return -1;

    // Location 1: bottom-left version block
    let bits1: int = 0;
    for (let i = 0; i < 18; i++) {
        const col: int = i % 3;
        const row: int = Math.floor(i / 3).toInt();
        bits1 |= (grid[size - 11 + col][row] ? 1 : 0) << i;
    }

    // Location 2: top-right version block
    let bits2: int = 0;
    for (let i = 0; i < 18; i++) {
        const row: int = i % 3;
        const col: int = Math.floor(i / 3).toInt();
        bits2 |= (grid[row][size - 11 + col] ? 1 : 0) << i;
    }

    // Brute-force: try versions 7-40
    let bestVer: int = -1;
    let bestDist: int = 100;

    for (let ver: int = 7; ver <= 40; ver++) {
        const expected: int = computeVersionCodeword(ver);
        const d: int = Math.min(hammingDistance(bits1, expected), hammingDistance(bits2, expected)).toInt();
        if (d < bestDist) {
            bestDist = d;
            bestVer = ver;
        }
    }

    if (bestVer == -1 || bestDist > 3)
        return -1;

    return bestVer;
}
