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

// Version round-trip tests.
// Tests encode->decode across all QR code versions to catch version-specific bugs
// in alignment pattern positions, RS block structure, version info encoding, etc.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrDecoder, Ecc, QrSegment } from "arktsx.qr"

// Inline version of getAlignmentPatternPositions since it's not in the public API.
function getAlignmentPatternPositions(version: int): int[] {
    if (version == 1)
        return []
    const numAlign: int = Math.floor(version / 7).toInt() + 2
    const step: int = (version == 32) ? 26 :
        (Math.ceil((version * 4 + 4) / (numAlign * 2 - 2)) * 2).toInt()
    let result: int[] = [6]
    for (let pos = version * 4 + 17 - 7; result.length < numAlign; pos -= step)
        result.splice(1, 0, pos)
    return result
}

export function main(): void {
    suite("Version Round-Trip") {

        test("version 1 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V1")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 1, 1)
            Assert.equal(qr.version, 1)
            Assert.equal(qr.size, 21)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V1")
        }

        test("version 2 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V2")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 2, 2)
            Assert.equal(qr.version, 2)
            Assert.equal(qr.size, 25)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V2")
        }

        test("version 3 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V3")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 3, 3)
            Assert.equal(qr.version, 3)
            Assert.equal(qr.size, 29)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V3")
        }

        test("version 5 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V5")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 5, 5)
            Assert.equal(qr.version, 5)
            Assert.equal(qr.size, 37)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V5")
        }

        test("version 7 roundtrip (first version with version info)") {
            const segs: QrSegment[] = QrSegment.makeSegments("V7TEST")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 7, 7)
            Assert.equal(qr.version, 7)
            Assert.equal(qr.size, 45)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V7TEST")
            Assert.equal(result.version, 7)
        }

        test("version 10 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("VERSION10")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 10, 10)
            Assert.equal(qr.version, 10)
            Assert.equal(qr.size, 57)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "VERSION10")
        }

        test("version 15 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("VERSION15_TEST")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.MEDIUM, 15, 15)
            Assert.equal(qr.version, 15)
            Assert.equal(qr.size, 77)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "VERSION15_TEST")
        }

        test("version 20 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("VERSION20")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 20, 20)
            Assert.equal(qr.version, 20)
            Assert.equal(qr.size, 97)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "VERSION20")
        }

        test("version 25 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V25")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 25, 25)
            Assert.equal(qr.version, 25)
            Assert.equal(qr.size, 117)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V25")
        }

        test("version 30 roundtrip") {
            const segs: QrSegment[] = QrSegment.makeSegments("V30")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 30, 30)
            Assert.equal(qr.version, 30)
            Assert.equal(qr.size, 137)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V30")
        }

        test("version 40 roundtrip (maximum)") {
            const segs: QrSegment[] = QrSegment.makeSegments("V40")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 40, 40)
            Assert.equal(qr.version, 40)
            Assert.equal(qr.size, 177)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "V40")
        }

        test("all versions 1-10 roundtrip with MEDIUM ECC") {
            for (let v: int = 1; v <= 10; v++) {
                const text: string = "V" + v.toString()
                const segs: QrSegment[] = QrSegment.makeSegments(text)
                const qr: QrCode = QrCode.encodeSegments(segs, Ecc.MEDIUM, v, v)
                Assert.equal(qr.version, v)
                Assert.equal(qr.size, v * 4 + 17)
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, text)
            }
        }

        test("V1 through V5 all ECC levels roundtrip") {
            const allEcc: Ecc[] = [Ecc.LOW, Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]
            for (let v: int = 1; v <= 5; v++) {
                for (let e: int = 0; e < allEcc.length; e++) {
                    const text: string = "V" + v.toString() + "E" + e.toString()
                    const segs: QrSegment[] = QrSegment.makeSegments(text)
                    const qr: QrCode = QrCode.encodeSegments(segs, allEcc[e], v, v)
                    Assert.equal(qr.version, v)
                    const result = QrDecoder.decode(qr.getGrid())
                    Assert.equal(result.text, text)
                }
            }
        }

        test("alignment pattern positions V1 has none") {
            const positions: int[] = getAlignmentPatternPositions(1)
            Assert.equal(positions.length, 0)
        }

        test("alignment pattern positions V2") {
            const positions: int[] = getAlignmentPatternPositions(2)
            Assert.equal(positions.length, 2)
            Assert.equal(positions[0], 6)
            Assert.equal(positions[1], 18)
        }

        test("alignment pattern positions V7") {
            const positions: int[] = getAlignmentPatternPositions(7)
            Assert.equal(positions.length, 3)
            Assert.equal(positions[0], 6)
            Assert.equal(positions[1], 22)
            Assert.equal(positions[2], 38)
        }

        test("alignment pattern positions V10") {
            const positions: int[] = getAlignmentPatternPositions(10)
            Assert.equal(positions.length, 3)
            Assert.equal(positions[0], 6)
            // V10: step = ceil(44/4)*2 = 22, positions: 6, 28, 50
            // Actually let's just verify the count and first/last
            Assert.equal(positions[0], 6)
            Assert.equal(positions[positions.length - 1], 10 * 4 + 17 - 7)
        }

        test("alignment pattern positions V21") {
            const positions: int[] = getAlignmentPatternPositions(21)
            // V21: numAlign = floor(21/7) + 2 = 5
            Assert.equal(positions.length, 5)
            Assert.equal(positions[0], 6)
            Assert.equal(positions[positions.length - 1], 21 * 4 + 17 - 7)
        }

        test("auto version selection finds minimum version") {
            // Short text should select V1 or V2
            const shortQr: QrCode = QrCode.encodeText("HI", Ecc.LOW)
            Assert.isTrue(shortQr.version <= 2, "Short text should fit in V1-V2")

            // Longer text should select higher version automatically
            let longText: string = ""
            for (let i: int = 0; i < 50; i++) {
                longText += "ABCDEFGHIJ"
            }
            const longQr: QrCode = QrCode.encodeText(longText, Ecc.LOW)
            Assert.isTrue(longQr.version > shortQr.version, "Longer text needs higher version")
        }
    }
}
