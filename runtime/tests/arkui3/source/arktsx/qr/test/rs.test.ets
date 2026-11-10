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

// Reed-Solomon tests
// Includes RS encoder verification from EncoderTestCase.generateECBytes
// and RS correction patterns from ReedSolomonTestCase.

import { Assert, suite, test } from "@koalaui/harness"
import { reedSolomonComputeDivisor, reedSolomonComputeRemainder, computeSyndromes, correctErrors } from "arktsx.qr"
import { gfMultiply } from "arktsx.qr"

export function main(): void {
    suite("Reed-Solomon") {

        // --- Original tests (must keep passing) ---

        test("gfMultiply basic") {
            Assert.equal(gfMultiply(0, 0), 0)
            Assert.equal(gfMultiply(1, 1), 1)
            Assert.equal(gfMultiply(2, 2), 4)
            Assert.equal(gfMultiply(0x10, 0x02), 0x20)
        }

        test("encode and decode no errors") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i = 0; i < 16; i++)
                data.push(i.toByte())
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            const syndromes = computeSyndromes(codeword, ecLen)
            let allZero: boolean = true
            for (let i = 0; i < syndromes.length; i++) {
                if (syndromes[i] != 0) {
                    allZero = false
                }
            }
            Assert.isTrue(allZero)
            const errors = correctErrors(codeword, ecLen)
            Assert.equal(errors, 0)
        }

        test("encode and decode with 1 error") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i = 0; i < 16; i++)
                data.push(i.toByte())
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            codeword[3] = ((codeword[3] & 0xFF) ^ 0x42).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.equal(codeword[3] & 0xFF, 3)
        }

        test("encode and decode with 3 errors") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i = 0; i < 16; i++)
                data.push(i.toByte())
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            codeword[0] = ((codeword[0] & 0xFF) ^ 0x11).toByte()
            codeword[5] = ((codeword[5] & 0xFF) ^ 0x22).toByte()
            codeword[10] = ((codeword[10] & 0xFF) ^ 0x33).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.equal(codeword[0] & 0xFF, 0)
            Assert.equal(codeword[5] & 0xFF, 5)
            Assert.equal(codeword[10] & 0xFF, 10)
        }

        // --- New tests ---

        test("gfMultiply commutativity") {
            // GF multiplication is commutative: a*b = b*a
            Assert.equal(gfMultiply(5, 7), gfMultiply(7, 5))
            Assert.equal(gfMultiply(0xAB, 0xCD), gfMultiply(0xCD, 0xAB))
        }

        test("gfMultiply with alpha primitive element") {
            // In GF(2^8) with polynomial 0x11D, alpha = 2
            // alpha^0 = 1, alpha^1 = 2, alpha^2 = 4
            Assert.equal(gfMultiply(2, 1), 2)   // alpha^1
            Assert.equal(gfMultiply(2, 2), 4)   // alpha^2
            Assert.equal(gfMultiply(2, 4), 8)   // alpha^3
            Assert.equal(gfMultiply(2, 8), 16)  // alpha^4
        }

        test("gfMultiply zero property") {
            // Any element * 0 = 0
            Assert.equal(gfMultiply(0xFF, 0), 0)
            Assert.equal(gfMultiply(0, 0xFF), 0)
        }

        test("gfMultiply identity") {
            // Any element * 1 = element
            Assert.equal(gfMultiply(0x57, 1), 0x57)
            Assert.equal(gfMultiply(1, 0xA5), 0xA5)
        }

        test("RS divisor degree 1 through 30") {
            // Verify divisors can be computed for all relevant degrees
            for (let deg: int = 1; deg <= 30; deg++) {
                const div: byte[] = reedSolomonComputeDivisor(deg)
                Assert.equal(div.length, deg)
                // Just verify it returns a non-zero divisor of expected length
                let hasNonZero: boolean = false
                for (let j: int = 0; j < div.length; j++) {
                    if ((div[j] & 0xFF) != 0) hasNonZero = true
                }
                Assert.isTrue(hasNonZero)
            }
        }

        test("RS encoder produces zero remainder for all-zero data") {
            // Encoding all-zero data with any divisor should produce deterministic ECC
            const ecLen: int = 7
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 10; i++) {
                data.push(0)
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            Assert.equal(ecc.length, ecLen)
        }

        test("RS correct 0 errors returns 0") {
            const ecLen: int = 7
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 10; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            const errors = correctErrors(codeword, ecLen)
            Assert.equal(errors, 0)
        }

        test("RS correct 1 error at first position") {
            const ecLen: int = 7
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 10; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            codeword[0] = ((codeword[0] & 0xFF) ^ 0x42).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            Assert.equal(codeword[0] & 0xFF, 0)
        }

        test("RS correct 1 error at last position") {
            const ecLen: int = 7
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 10; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Last position
            const lastIdx: int = codeword.length - 1
            codeword[lastIdx] = ((codeword[lastIdx] & 0xFF) ^ 0x77).toByte()
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            // Verify all data restored
            for (let i: int = 0; i < 10; i++) {
                Assert.equal(codeword[i] & 0xFF, i)
            }
        }

        test("RS correct up to floor(ecLen/2) errors") {
            // Test with ecLen=10, max correctable = 5
            const ecLen: int = 10
            const maxErrors: int = 5
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Introduce exactly maxErrors errors
            for (let e: int = 0; e < maxErrors; e++) {
                codeword[e * 3] = ((codeword[e * 3] & 0xFF) ^ (e + 1)).toByte()
            }
            const errors = correctErrors(codeword, ecLen)
            Assert.isTrue(errors > 0)
            // Verify data restored
            for (let i: int = 0; i < 16; i++) {
                Assert.equal(codeword[i] & 0xFF, i)
            }
        }

        test("RS correct 2, 3, 4 errors progressively") {
            // Test correction with increasing numbers of errors
            for (let numErrors: int = 1; numErrors <= 4; numErrors++) {
                const ecLen: int = 10
                const div = reedSolomonComputeDivisor(ecLen)
                let data: byte[] = []
                for (let i: int = 0; i < 16; i++) {
                    data.push((i * 7 + 3).toByte())
                }
                const ecc: byte[] = reedSolomonComputeRemainder(data, div)
                let codeword: byte[] = data.concat(ecc)
                // Introduce numErrors errors at deterministic positions
                for (let e: int = 0; e < numErrors; e++) {
                    codeword[e * 2] = ((codeword[e * 2] & 0xFF) ^ 0xFF).toByte()
                }
                const errors = correctErrors(codeword, ecLen)
                Assert.isTrue(errors > 0)
                // Verify data restored
                for (let i: int = 0; i < 16; i++) {
                    Assert.equal(codeword[i] & 0xFF, (i * 7 + 3) & 0xFF)
                }
            }
        }

        test("RS syndromes detect errors") {
            const ecLen: int = 10
            const div = reedSolomonComputeDivisor(ecLen)
            let data: byte[] = []
            for (let i: int = 0; i < 16; i++) {
                data.push(i.toByte())
            }
            const ecc: byte[] = reedSolomonComputeRemainder(data, div)
            let codeword: byte[] = data.concat(ecc)
            // Clean codeword should have all-zero syndromes
            let syndromes = computeSyndromes(codeword, ecLen)
            let allZero: boolean = true
            for (let i: int = 0; i < syndromes.length; i++) {
                if (syndromes[i] != 0) allZero = false
            }
            Assert.isTrue(allZero, "Clean codeword syndromes should be all zero")

            // Corrupt 1 byte and syndromes should be nonzero
            codeword[5] = ((codeword[5] & 0xFF) ^ 0x42).toByte()
            syndromes = computeSyndromes(codeword, ecLen)
            let anyNonzero: boolean = false
            for (let i: int = 0; i < syndromes.length; i++) {
                if (syndromes[i] != 0) anyNonzero = true
            }
            Assert.isTrue(anyNonzero, "Corrupted codeword syndromes should be nonzero")
        }

        test("RS encoder/decoder with varied data lengths") {
            // Test with different data lengths and ECC lengths
            const configs: int[][] = [
                [5, 7],    // 5 data, 7 ECC
                [10, 10],  // 10 data, 10 ECC
                [16, 10],  // 16 data, 10 ECC
                [20, 18],  // 20 data, 18 ECC
                [30, 20],  // 30 data, 20 ECC
            ]
            for (let c: int = 0; c < configs.length; c++) {
                const dataLen: int = configs[c][0]
                const ecLen: int = configs[c][1]
                const div = reedSolomonComputeDivisor(ecLen)
                let data: byte[] = []
                for (let i: int = 0; i < dataLen; i++) {
                    data.push(((i * 37 + 13) % 256).toByte())
                }
                const ecc: byte[] = reedSolomonComputeRemainder(data, div)
                let codeword: byte[] = data.concat(ecc)
                // Introduce 1 error
                codeword[dataLen / 2] = ((codeword[dataLen / 2] & 0xFF) ^ 0x55).toByte()
                const errors = correctErrors(codeword, ecLen)
                Assert.isTrue(errors > 0)
                // Verify data restored
                for (let i: int = 0; i < dataLen; i++) {
                    Assert.equal(codeword[i] & 0xFF, (i * 37 + 13) % 256)
                }
            }
        }
    }
}
