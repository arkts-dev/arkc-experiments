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

// Data codeword extraction (zigzag scan) and block de-interleaving for QR decoder.

import { Ecc, ECC_CODEWORDS_PER_BLOCK, NUM_ERROR_CORRECTION_BLOCKS, getNumRawDataModules, getNumDataCodewords, QR_DEBUG } from "../shared/qrcode-shared"
import { correctErrors } from "./reed-solomon"
import { QrDecodeError } from "./qrcode-decoder-error"
import { DirectBuffer } from "arktsx.io"

// Result of data extraction: corrected data bytes and error correction statistics.
export class ExtractResult {
    public readonly data: DirectBuffer
    public readonly errorsCorrected: int

    public constructor(data: DirectBuffer, errorsCorrected: int) {
        this.data = data
        this.errorsCorrected = errorsCorrected
    }
}

// Extract raw data codewords from the unmasked grid using zigzag scan,
// then de-interleave and apply RS error correction.
// Returns ExtractResult containing corrected data and total errors corrected.
export function extractAndCorrect(grid: boolean[][], version: int, ecl: Ecc, isFunction: boolean[][]): ExtractResult {
    const size: int = grid.length;
    const rawCodewords: int = Math.floor(getNumRawDataModules(version) / 8).toInt();

    // Zigzag scan to extract bits
    let bitBuf: boolean[] = [];
    for (let right = size - 1; right >= 1; right -= 2) {
        if (right == 6) right = 5;
        for (let vert = 0; vert < size; vert++) {
            for (let j = 0; j < 2; j++) {
                const x: int = right - j;
                const upward: boolean = ((right + 1) & 2) == 0;
                const y: int = upward ? size - 1 - vert : vert;
                if (!isFunction[y][x]) {
                    bitBuf.push(grid[y][x]);
                }
            }
        }
    }

    // Pack bits into bytes
    let codewords: byte[] = [];
    for (let i = 0; i + 7 < bitBuf.length && codewords.length < rawCodewords; i += 8) {
        let byte_: int = 0;
        for (let j = 0; j < 8; j++) {
            if (bitBuf[i + j])
                byte_ |= 1 << (7 - j);
        }
        codewords.push(byte_.toByte());
    }

    // Validation: verify we extracted the expected number of codewords
    if (codewords.length != rawCodewords) {
        throw new QrDecodeError("extract", "Expected " + rawCodewords.toString() +
            " codewords, got " + codewords.length.toString());
    }

    // Diagnostic: dump first 8 codewords
    let cwDump: string = "codewords[" + codewords.length.toString() + "] first:";
    for (let i = 0; i < 8 && i < codewords.length; i++)
        cwDump += " " + (codewords[i] & 0xFF).toString(16);
    if (QR_DEBUG) { console.log("[QR-DECODE] " + cwDump); }

    // De-interleave: exact inverse of encoder's addEccAndInterleave
    const numBlocks: int = NUM_ERROR_CORRECTION_BLOCKS[ecl.ordinal][version];
    const blockEccLen: int = ECC_CODEWORDS_PER_BLOCK[ecl.ordinal][version];
    const rawBlockLen: int = Math.floor(rawCodewords / numBlocks).toInt();
    const shortBlockDataLen: int = rawBlockLen - blockEccLen;
    const numShortBlocks: int = numBlocks - rawCodewords % numBlocks;

    // Reconstruct blocks from interleaved codewords.
    let blocks: byte[][] = [];
    for (let b = 0; b < numBlocks; b++)
        blocks.push([]);

    let ci: int = 0;

    // Data bytes: columns 0 to shortBlockDataLen-1 (all blocks)
    for (let col = 0; col < shortBlockDataLen; col++) {
        for (let b = 0; b < numBlocks; b++) {
            if (ci < codewords.length) {
                blocks[b].push(codewords[ci]);
                ci++;
            }
        }
    }

    // Column shortBlockDataLen: only long blocks (those with index >= numShortBlocks)
    for (let b = numShortBlocks; b < numBlocks; b++) {
        if (ci < codewords.length) {
            blocks[b].push(codewords[ci]);
            ci++;
        }
    }

    // ECC bytes: blockEccLen columns (all blocks)
    for (let col = 0; col < blockEccLen; col++) {
        for (let b = 0; b < numBlocks; b++) {
            if (ci < codewords.length) {
                blocks[b].push(codewords[ci]);
                ci++;
            }
        }
    }

    // Validation: verify each block has expected length
    for (let b = 0; b < numBlocks; b++) {
        const expectedLen: int = (b < numShortBlocks) ? rawBlockLen : rawBlockLen + 1;
        if (blocks[b].length != expectedLen) {
            throw new QrDecodeError("extract", "Block " + b.toString() + " has length " +
                blocks[b].length.toString() + ", expected " + expectedLen.toString());
        }
    }

    // Apply RS error correction to each block and collect data into DirectBuffer.
    const totalDataLen: int = numBlocks * shortBlockDataLen + (numBlocks - numShortBlocks);
    const result: DirectBuffer = new DirectBuffer(totalDataLen);
    let offset: int = 0;
    let totalErrorsCorrected: int = 0;

    for (let b = 0; b < numBlocks; b++) {
        const dataLen: int = (b < numShortBlocks) ? shortBlockDataLen : shortBlockDataLen + 1;
        const blockData: byte[] = blocks[b];
        if (QR_DEBUG) {
            console.log("[QR-DECODE] block" + b.toString() + " len=" + blockData.length.toString() +
                " dataLen=" + dataLen.toString() + " eccLen=" + blockEccLen.toString() +
                " first4=" + (blockData[0]&0xFF).toString(16) + " " + (blockData[1]&0xFF).toString(16) +
                " " + (blockData[2]&0xFF).toString(16) + " " + (blockData[3]&0xFF).toString(16));
        }
        const errorsInBlock: int = correctErrors(blockData, blockEccLen);
        totalErrorsCorrected += errorsInBlock;
        for (let i = 0; i < dataLen; i++)
            result.writeInt8(offset++, blockData[i] & 0xFF);
    }

    return new ExtractResult(result, totalErrorsCorrected);
}
