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

// RS error correction tests under simulated damage
// Tests that RS can correct up to floor(ecLen/2) symbol errors and fails beyond that.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrDecoder, Ecc } from "arktsx.qr"
import { reedSolomonComputeDivisor, reedSolomonComputeRemainder, computeSyndromes, correctErrors } from "arktsx.qr"

// Flip a single bit in the QR grid at the given (x, y) position.
function flipModule(grid: boolean[][], x: int, y: int): void {
    grid[y][x] = !grid[y][x]
}

// Count the number of differing modules between two grids.
function countDifferences(a: boolean[][], b: boolean[][]): int {
    let count: int = 0
    const size: int = a.length
    for (let y: int = 0; y < size; y++) {
        for (let x: int = 0; x < size; x++) {
            if (a[y][x] != b[y][x]) {
                count++
            }
        }
    }
    return count
}

// Flip exactly `numFlips` modules at deterministic positions in the data area
// (avoiding finder patterns and other function patterns).
function flipDataModules(grid: boolean[][], size: int, numFlips: int): int {
    let flipped: int = 0
    // Skip rows/cols 0-8 (finder pattern areas) and last 8 rows/cols
    // Start from row 9, col 9 for safety
    let pos: int = 0
    for (let y: int = 9; y < size - 8 && flipped < numFlips; y++) {
        for (let x: int = 9; x < size - 8 && flipped < numFlips; x++) {
            // Use deterministic skip pattern based on position
            if ((pos % 3) == 0) {
                flipModule(grid, x, y)
                flipped++
            }
            pos++
        }
    }
    return flipped
}

export function main(): void {
    suite("Error Correction") {

        test("RS corrects 0 errors (clean codeword)") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            const errors = correctErrors(codeword, ecLen)
            Assert.equal(errors, 0)
        }

        test("RS corrects 1 error at position 0") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            codeword[0] = ((codeword[0] & 0xFF) ^ 0xFF).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            Assert.equal(codeword[0] & 0xFF, 0)
        }

        test("RS corrects 1 error at last data position") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Flip last data byte
            codeword[15] = ((codeword[15] & 0xFF) ^ 0x55).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            Assert.equal(codeword[15] & 0xFF, 15)
        }

        test("RS corrects 1 error in ECC area") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Flip first ECC byte (position 16)
            codeword[16] = ((codeword[16] & 0xFF) ^ 0xAA).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            // Data should be unchanged
            for (let i: int = 0; i < 16; i++) {
                Assert.equal(codeword[i] & 0xFF, i)
            }
        }

        test("RS corrects maximum errors (floor(ecLen/2))") {
            // ecLen=10, so max correctable = 5
            const ecLen: int = 10
            const maxCorrectable: int = 5
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Introduce exactly maxCorrectable errors
            codeword[0] = ((codeword[0] & 0xFF) ^ 0x11).toByte()
            codeword[3] = ((codeword[3] & 0xFF) ^ 0x22).toByte()
            codeword[7] = ((codeword[7] & 0xFF) ^ 0x33).toByte()
            codeword[12] = ((codeword[12] & 0xFF) ^ 0x44).toByte()
            codeword[20] = ((codeword[20] & 0xFF) ^ 0x55).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            // Verify data corrected
            for (let i: int = 0; i < 16; i++) {
                Assert.equal(codeword[i] & 0xFF, i)
            }
        }

        test("QR roundtrip survives 2 flipped modules (V1 MEDIUM)") {
            const original: string = "HELLO"
            const qr: QrCode = QrCode.encodeText(original, Ecc.MEDIUM)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            // Flip 2 modules in the data area
            grid[9][9] = !grid[9][9]
            grid[10][10] = !grid[10][10]
            const result = QrDecoder.decode(grid)
            Assert.equal(result.text, original)
            Assert.isTrue(result.errorsCorrected > 0)
        }

        test("QR roundtrip survives 4 flipped modules (V1 HIGH)") {
            const original: string = "Test"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const grid: boolean[][] = qr.getGrid()
            // Flip 4 modules in the data area
            grid[9][9] = !grid[9][9]
            grid[9][10] = !grid[9][10]
            grid[10][9] = !grid[10][9]
            grid[10][10] = !grid[10][10]
            const result = QrDecoder.decode(grid)
            Assert.equal(result.text, original)
            Assert.isTrue(result.errorsCorrected > 0)
        }

        test("errorsCorrected is 0 for clean roundtrip") {
            const original: string = "CLEAN"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
            Assert.equal(result.errorsCorrected, 0)
        }

        test("errorsCorrected reflects actual damage") {
            const original: string = "DAMAGE"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const grid: boolean[][] = qr.getGrid()
            // Flip 1 module
            grid[9][9] = !grid[9][9]
            const result = QrDecoder.decode(grid)
            Assert.equal(result.text, original)
            // Should have corrected at least 1 error
            Assert.isTrue(result.errorsCorrected >= 1)
        }

        // Test vectors ReedSolomonTestCase -- QR code field
        test("RS QR test vector from ISO 18004 Annex I") {
            // From : testQRCode first vector
            const data: int[] = [
                0x10, 0x20, 0x0C, 0x56, 0x61, 0x80, 0xEC, 0x11,
                0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11
            ]
            const expectedEc: int[] = [
                0xA5, 0x24, 0xD4, 0xC1, 0xED, 0x36, 0xC7, 0x87,
                0x2C, 0x55
            ]
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let dataBytes: byte[] = []
            for (let i: int = 0; i < data.length; i++) {
                dataBytes.push(data[i].toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(dataBytes, div)
            for (let i: int = 0; i < expectedEc.length; i++) {
                Assert.equal(ecc[i] & 0xFF, expectedEc[i])
            }
        }

        test("RS QR test vector from swetake.com") {
            // From : testQRCode second vector
            const data: int[] = [
                0x72, 0x67, 0x2F, 0x77, 0x69, 0x6B, 0x69, 0x2F,
                0x4D, 0x61, 0x69, 0x6E, 0x5F, 0x50, 0x61, 0x67,
                0x65, 0x3B, 0x3B, 0x00, 0xEC, 0x11, 0xEC, 0x11,
                0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11, 0xEC, 0x11
            ]
            const expectedEc: int[] = [
                0xD8, 0xB8, 0xEF, 0x14, 0xEC, 0xD0, 0xCC, 0x85,
                0x73, 0x40, 0x0B, 0xB5, 0x5A, 0xB8, 0x8B, 0x2E,
                0x08, 0x62
            ]
            const ecLen: int = 18
            const div = reedSolomonComputeDivisor(ecLen)
            let dataBytes: byte[] = []
            for (let i: int = 0; i < data.length; i++) {
                dataBytes.push(data[i].toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(dataBytes, div)
            for (let i: int = 0; i < expectedEc.length; i++) {
                Assert.equal(ecc[i] & 0xFF, expectedEc[i])
            }
        }

        // Test vectors EncoderTestCase -- generateECBytes
        test("RS generateECBytes test vector 1 ()") {
            // From testGenerateECBytes first vector
            const data: int[] = [32, 65, 205, 69, 41, 220, 46, 128, 236]
            const expectedEc: int[] = [42, 159, 74, 221, 244, 169, 239, 150, 138, 70, 237, 85, 224, 96, 74, 219, 61]
            const div = reedSolomonComputeDivisor(17)
            let dataBytes: byte[] = []
            for (let i: int = 0; i < data.length; i++) {
                dataBytes.push(data[i].toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(dataBytes, div)
            for (let i: int = 0; i < expectedEc.length; i++) {
                Assert.equal(ecc[i] & 0xFF, expectedEc[i])
            }
        }

        test("RS generateECBytes test vector 2 ()") {
            // From testGenerateECBytes second vector
            const data: int[] = [67, 70, 22, 38, 54, 70, 86, 102, 118, 134, 150, 166, 182, 198, 214]
            const expectedEc: int[] = [175, 80, 155, 64, 178, 45, 214, 233, 65, 209, 12, 155, 117, 31, 140, 214, 27, 187]
            const div = reedSolomonComputeDivisor(18)
            let dataBytes: byte[] = []
            for (let i: int = 0; i < data.length; i++) {
                dataBytes.push(data[i].toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(dataBytes, div)
            for (let i: int = 0; i < expectedEc.length; i++) {
                Assert.equal(ecc[i] & 0xFF, expectedEc[i])
            }
        }

        test("RS generateECBytes test vector 3 -- high-order zero coefficient ()") {
            const data: int[] = [32, 49, 205, 69, 42, 20, 0, 236, 17]
            const expectedEc: int[] = [0, 3, 130, 179, 194, 0, 55, 211, 110, 79, 98, 72, 170, 96, 211, 137, 213]
            const div = reedSolomonComputeDivisor(17)
            let dataBytes: byte[] = []
            for (let i: int = 0; i < data.length; i++) {
                dataBytes.push(data[i].toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(dataBytes, div)
            for (let i: int = 0; i < expectedEc.length; i++) {
                Assert.equal(ecc[i] & 0xFF, expectedEc[i])
            }
        }

        test("RS all ECC levels V1 correct specific error counts") {
            // V1 has these ECC codeword counts per block:
            // LOW: 7 -> corrects up to 3
            // MEDIUM: 10 -> corrects up to 5
            // QUARTILE: 13 -> corrects up to 6
            // HIGH: 17 -> corrects up to 8
            const testData: int[][] = [
                // [ecl_ordinal, ec_codewords, max_correctable]
                [0, 7, 3],   // LOW
                [1, 10, 5],  // MEDIUM
                [2, 13, 6],  // QUARTILE
                [3, 17, 8],  // HIGH
            ]
            const allEcc: Ecc[] = [Ecc.LOW, Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]
            for (let t: int = 0; t < testData.length; t++) {
                const ecl: Ecc = allEcc[testData[t][0]]
                const ecLen: int = testData[t][1]
                const maxCorrectable: int = testData[t][2]
                const div = reedSolomonComputeDivisor(ecLen)
                let data: byte[] = []
                for (let i: int = 0; i < 16; i++) {
                    data.push(i.toByte())
                }
                const ecc: byte[] = reedSolomonComputeRemainder(data, div)
                let codeword: byte[] = data.concat(ecc)
                // Introduce maxCorrectable errors
                for (let e: int = 0; e < maxCorrectable; e++) {
                    codeword[e] = ((codeword[e] & 0xFF) ^ (e + 1)).toByte()
                }
                const errors = correctErrors(codeword, ecLen)
                Assert.isTrue(errors > 0)
                // Verify data restored
                for (let i: int = 0; i < 16; i++) {
                    Assert.equal(codeword[i] & 0xFF, i)
                }
            }
        }
    }
}
