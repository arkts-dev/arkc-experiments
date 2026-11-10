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

// QR Code encoder, ported from qrcodegen.ets (based on Nayuki QR Code generator).
// Produces an immutable square grid of dark/light modules.

import {
    Ecc, Mode,
    getBit, assert,
    ECC_CODEWORDS_PER_BLOCK, NUM_ERROR_CORRECTION_BLOCKS,
    MIN_VERSION, MAX_VERSION,
    getNumRawDataModules, getNumDataCodewords,
    getAlignmentPatternPositions
} from "./shared/qrcode-shared"
import { reedSolomonComputeDivisor, reedSolomonComputeRemainder } from "./decoder/reed-solomon"
import { QrSegment } from "./qrsegment"
import { DirectBuffer, BitBuffer } from "arktsx.io"

export class QrCode {
    /*-- Static factory functions (high level) --*/

    public static encodeText(text: string, ecl: Ecc): QrCode {
        const segs: QrSegment[] = QrSegment.makeSegments(text);
        return QrCode.encodeSegments(segs, ecl);
    }

    public static encodeBinary(data: DirectBuffer, ecl: Ecc): QrCode {
        const seg: QrSegment = QrSegment.makeBytes(data);
        return QrCode.encodeSegments([seg], ecl);
    }

    /*-- Static factory functions (mid level) --*/

    public static encodeSegments(segs: Array<QrSegment>, ecl: Ecc,
        minVersion: int = 1, maxVersion: int = 40,
        mask: int = -1, boostEcl: boolean = true): QrCode {

        if (!(MIN_VERSION <= minVersion && minVersion <= maxVersion && maxVersion <= MAX_VERSION)
            || mask < -1 || mask > 7)
            throw new RangeError("Invalid value");

        let version: int;
        let dataUsedBits: int;
        for (version = minVersion; ; version++) {
            const dataCapacityBits: int = getNumDataCodewords(version, ecl) * 8;
            const usedBits: int = QrSegment.getTotalBits(segs, version);
            if (usedBits <= dataCapacityBits) {
                dataUsedBits = usedBits;
                break;
            }
            if (version >= maxVersion)
                throw new RangeError("Data too long");
        }

        for (const newEcl of [Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]) {
            if (boostEcl && dataUsedBits <= getNumDataCodewords(version, newEcl) * 8)
                ecl = newEcl;
        }

        const dataCapacityBits: int = getNumDataCodewords(version, ecl) * 8;
        const writer: BitBuffer = new BitBuffer((dataCapacityBits >>> 3) + 1);
        for (const seg of segs) {
            writer.writeBits(seg.mode.modeBits, 4);
            writer.writeBits(seg.numChars, seg.mode.numCharCountBits(version));
            seg.appendTo(writer);
        }
        assert(writer.length == dataUsedBits);

        assert(writer.length <= dataCapacityBits);
        writer.writeBits(0, Math.min(4, dataCapacityBits - writer.length).toInt());
        writer.writeBits(0, (8 - writer.length % 8) % 8);
        assert(writer.length % 8 == 0);

        for (let padByte = 0xEC; writer.length < dataCapacityBits; padByte ^= 0xEC ^ 0x11)
            writer.writeBits(padByte, 8);

        let dataCodewords: Array<byte> = [];
        for (let i = 0; i < writer.byteLength; i++)
            dataCodewords.push(writer.underlying.readInt8(i).toByte());
        writer.close();

        return new QrCode(version, ecl, dataCodewords, mask);
    }

    /*-- Fields --*/

    public readonly size: int;
    public readonly mask: int;
    public readonly version: int;
    public readonly errorCorrectionLevel: Ecc;

    private readonly modules: Array<Array<boolean>> = [];
    private isFunction: Array<Array<boolean>> = [];

    /*-- Constructor (low level) --*/

    public constructor(version: int, errorCorrectionLevel: Ecc, dataCodewords: Array<byte>, msk: int) {
        this.errorCorrectionLevel = errorCorrectionLevel
        this.version = version

        if (version < MIN_VERSION || version > MAX_VERSION)
            throw new RangeError("Version value out of range");
        if (msk < -1 || msk > 7)
            throw new RangeError("Mask value out of range");
        this.size = version * 4 + 17;

        let row: Array<boolean> = [];
        for (let i = 0; i < this.size; i++)
            row.push(false);
        for (let i = 0; i < this.size; i++) {
            this.modules.push(row.slice());
            this.isFunction.push(row.slice());
        }

        this.drawFunctionPatterns();
        const allCodewords: Array<byte> = this.addEccAndInterleave(dataCodewords);
        this.drawCodewords(allCodewords);

        if (msk == -1) {
            let minPenalty: int = 1000000000;
            for (let i = 0; i < 8; i++) {
                this.applyMask(i);
                this.drawFormatBits(i);
                const penalty: int = this.getPenaltyScore();
                if (penalty < minPenalty) {
                    msk = i;
                    minPenalty = penalty;
                }
                this.applyMask(i);
            }
        }
        assert(0 <= msk && msk <= 7);
        this.mask = msk;
        this.applyMask(msk);
        this.drawFormatBits(msk);

        this.isFunction = [];
    }

    /*-- Accessor methods --*/

    public getModule(x: int, y: int): boolean {
        return 0 <= x && x < this.size && 0 <= y && y < this.size && this.modules[y][x];
    }

    // Get the full module grid as boolean[][] (for decoder testing)
    public getGrid(): Array<Array<boolean>> {
        let grid: Array<Array<boolean>> = [];
        for (let y = 0; y < this.size; y++) {
            let row: Array<boolean> = [];
            for (let x = 0; x < this.size; x++)
                row.push(this.modules[y][x]);
            grid.push(row);
        }
        return grid;
    }

    /*-- Private helper methods --*/

    private drawFunctionPatterns(): void {
        for (let i = 0; i < this.size; i++) {
            this.setFunctionModule(6, i, i % 2 == 0);
            this.setFunctionModule(i, 6, i % 2 == 0);
        }

        this.drawFinderPattern(3, 3);
        this.drawFinderPattern(this.size - 4, 3);
        this.drawFinderPattern(3, this.size - 4);

        const alignPatPos: Array<int> = getAlignmentPatternPositions(this.version);
        const numAlign: int = alignPatPos.length;
        for (let i = 0; i < numAlign; i++) {
            for (let j = 0; j < numAlign; j++) {
                if (!(i == 0 && j == 0 || i == 0 && j == numAlign - 1 || i == numAlign - 1 && j == 0))
                    this.drawAlignmentPattern(alignPatPos[i], alignPatPos[j]);
            }
        }

        this.drawFormatBits(0);
        this.drawVersion();
    }

    private drawFormatBits(mask: int): void {
        const data: int = this.errorCorrectionLevel.formatBits << 3 | mask;
        let rem: int = data;
        for (let i = 0; i < 10; i++)
            rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
        const bits = (data << 10 | rem) ^ 0x5412;
        assert(bits >>> 15 == 0);

        for (let i = 0; i <= 5; i++)
            this.setFunctionModule(8, i, getBit(bits, i));
        this.setFunctionModule(8, 7, getBit(bits, 6));
        this.setFunctionModule(8, 8, getBit(bits, 7));
        this.setFunctionModule(7, 8, getBit(bits, 8));
        for (let i = 9; i < 15; i++)
            this.setFunctionModule(14 - i, 8, getBit(bits, i));

        for (let i = 0; i < 8; i++)
            this.setFunctionModule(this.size - 1 - i, 8, getBit(bits, i));
        for (let i = 8; i < 15; i++)
            this.setFunctionModule(8, this.size - 15 + i, getBit(bits, i));
        this.setFunctionModule(8, this.size - 8, true);
    }

    private drawVersion(): void {
        if (this.version < 7)
            return;

        let rem: int = this.version;
        for (let i = 0; i < 12; i++)
            rem = (rem << 1) ^ ((rem >>> 11) * 0x1F25);
        const bits: int = this.version << 12 | rem;
        assert(bits >>> 18 == 0);

        for (let i = 0; i < 18; i++) {
            const color: boolean = getBit(bits, i);
            const a: int = this.size - 11 + i % 3;
            const b: int = Math.floor(i / 3).toInt();
            this.setFunctionModule(a, b, color);
            this.setFunctionModule(b, a, color);
        }
    }

    private drawFinderPattern(x: int, y: int): void {
        for (let dy = -4; dy <= 4; dy++) {
            for (let dx = -4; dx <= 4; dx++) {
                const dist: int = Math.max(Math.abs(dx), Math.abs(dy)).toInt();
                const xx: int = x + dx;
                const yy: int = y + dy;
                if (0 <= xx && xx < this.size && 0 <= yy && yy < this.size)
                    this.setFunctionModule(xx, yy, dist != 2 && dist != 4);
            }
        }
    }

    private drawAlignmentPattern(x: int, y: int): void {
        for (let dy = -2; dy <= 2; dy++) {
            for (let dx = -2; dx <= 2; dx++)
                this.setFunctionModule(x + dx, y + dy, Math.max(Math.abs(dx), Math.abs(dy)) != 1);
        }
    }

    private setFunctionModule(x: int, y: int, isDark: boolean): void {
        this.modules[y][x] = isDark;
        this.isFunction[y][x] = true;
    }

    private addEccAndInterleave(data: Readonly<Array<byte>>): Array<byte> {
        const ver: int = this.version;
        const ecl: Ecc = this.errorCorrectionLevel;
        if (data.length != getNumDataCodewords(ver, ecl))
            throw new RangeError("Invalid argument");

        const numBlocks: int = NUM_ERROR_CORRECTION_BLOCKS[ecl.ordinal][ver];
        const blockEccLen: int = ECC_CODEWORDS_PER_BLOCK[ecl.ordinal][ver];
        const rawCodewords: int = Math.floor(getNumRawDataModules(ver) / 8).toInt();
        const numShortBlocks: int = numBlocks - rawCodewords % numBlocks;
        const shortBlockLen: int = Math.floor(rawCodewords / numBlocks).toInt();

        let blocks: Array<Array<byte>> = [];
        const rsDiv: Array<byte> = reedSolomonComputeDivisor(blockEccLen);
        for (let i = 0, k = 0; i < numBlocks; i++) {
            let dat: Array<byte> = data.slice(k, k + shortBlockLen - blockEccLen + (i < numShortBlocks ? 0 : 1));
            k += dat.length;
            const ecc: Array<byte> = reedSolomonComputeRemainder(dat, rsDiv);
            if (i < numShortBlocks)
                dat.push(0);
            blocks.push(dat.concat(ecc));
        }

        let result: Array<byte> = [];
        for (let i = 0; i < blocks[0].length; i++) {
            blocks.forEach((block, j) => {
                if (i != shortBlockLen - blockEccLen || j >= numShortBlocks)
                    result.push(block[i]);
            });
        }
        assert(result.length == rawCodewords);
        return result;
    }

    private drawCodewords(data: Readonly<Array<byte>>): void {
        if (data.length != Math.floor(getNumRawDataModules(this.version) / 8))
            throw new RangeError("Invalid argument");
        let i: int = 0;
        for (let right = this.size - 1; right >= 1; right -= 2) {
            if (right == 6)
                right = 5;
            for (let vert = 0; vert < this.size; vert++) {
                for (let j = 0; j < 2; j++) {
                    const x: int = right - j;
                    const upward: boolean = ((right + 1) & 2) == 0;
                    const y: int = upward ? this.size - 1 - vert : vert;
                    if (!this.isFunction[y][x] && i < data.length * 8) {
                        this.modules[y][x] = getBit(data[i >>> 3], 7 - (i & 7));
                        i++;
                    }
                }
            }
        }
        assert(i == data.length * 8);
    }

    private applyMask(mask: int): void {
        if (mask < 0 || mask > 7)
            throw new RangeError("Mask value out of range");
        for (let y = 0; y < this.size; y++) {
            for (let x = 0; x < this.size; x++) {
                let invert: boolean;
                switch (mask) {
                    case 0: invert = (x + y) % 2 == 0; break;
                    case 1: invert = y % 2 == 0; break;
                    case 2: invert = x % 3 == 0; break;
                    case 3: invert = (x + y) % 3 == 0; break;
                    case 4: invert = (Math.floor(x / 3) + Math.floor(y / 2)) % 2 == 0; break;
                    case 5: invert = x * y % 2 + x * y % 3 == 0; break;
                    case 6: invert = (x * y % 2 + x * y % 3) % 2 == 0; break;
                    case 7: invert = ((x + y) % 2 + x * y % 3) % 2 == 0; break;
                    default: throw new Error("Unreachable");
                }
                if (!this.isFunction[y][x] && invert)
                    this.modules[y][x] = !this.modules[y][x];
            }
        }
    }

    private getPenaltyScore(): int {
        let result: int = 0;

        for (let y = 0; y < this.size; y++) {
            let runColor = false;
            let runX = 0;
            let runHistory = [0, 0, 0, 0, 0, 0, 0];
            for (let x = 0; x < this.size; x++) {
                if (this.modules[y][x] == runColor) {
                    runX++;
                    if (runX == 5)
                        result += 3;
                    else if (runX > 5)
                        result++;
                } else {
                    this.finderPenaltyAddHistory(runX, runHistory);
                    if (!runColor)
                        result += this.finderPenaltyCountPatterns(runHistory) * 40;
                    runColor = this.modules[y][x];
                    runX = 1;
                }
            }
            result += this.finderPenaltyTerminateAndCount(runColor, runX, runHistory) * 40;
        }

        for (let x = 0; x < this.size; x++) {
            let runColor = false;
            let runY = 0;
            let runHistory = [0, 0, 0, 0, 0, 0, 0];
            for (let y = 0; y < this.size; y++) {
                if (this.modules[y][x] == runColor) {
                    runY++;
                    if (runY == 5)
                        result += 3;
                    else if (runY > 5)
                        result++;
                } else {
                    this.finderPenaltyAddHistory(runY, runHistory);
                    if (!runColor)
                        result += this.finderPenaltyCountPatterns(runHistory) * 40;
                    runColor = this.modules[y][x];
                    runY = 1;
                }
            }
            result += this.finderPenaltyTerminateAndCount(runColor, runY, runHistory) * 40;
        }

        for (let y = 0; y < this.size - 1; y++) {
            for (let x = 0; x < this.size - 1; x++) {
                const color: boolean = this.modules[y][x];
                if (color == this.modules[y][x + 1] &&
                    color == this.modules[y + 1][x] &&
                    color == this.modules[y + 1][x + 1])
                    result += 3;
            }
        }

        let dark: int = 0;
        for (const row of this.modules)
            dark = row.reduce((sum, color) => sum + (color ? 1 : 0), dark);
        const total: int = this.size * this.size;
        const k: int = ((Math.abs(dark * 20 - total * 10) + total - 1) / total).toInt() - 1;
        assert(0 <= k && k <= 9);
        result += k * 10;

        return result;
    }

    private finderPenaltyCountPatterns(runHistory: Readonly<Array<int>>): int {
        const n: int = runHistory[1];
        assert(n <= this.size * 3);
        const core: boolean = n > 0 && runHistory[2] == n && runHistory[3] == n * 3 && runHistory[4] == n && runHistory[5] == n;
        return (core && runHistory[0] >= n * 4 && runHistory[6] >= n ? 1 : 0)
            + (core && runHistory[6] >= n * 4 && runHistory[0] >= n ? 1 : 0);
    }

    private finderPenaltyTerminateAndCount(currentRunColor: boolean, currentRunLength: int, runHistory: Array<int>): int {
        if (currentRunColor) {
            this.finderPenaltyAddHistory(currentRunLength, runHistory);
            currentRunLength = 0;
        }
        currentRunLength += this.size;
        this.finderPenaltyAddHistory(currentRunLength, runHistory);
        return this.finderPenaltyCountPatterns(runHistory);
    }

    private finderPenaltyAddHistory(currentRunLength: int, runHistory: Array<int>): void {
        if (runHistory[0] == 0)
            currentRunLength += this.size;
        runHistory.pop();
        runHistory.unshift(currentRunLength);
    }
}
