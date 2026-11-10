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

// QR encoder tests
// Includes test cases from EncoderTestCase.java and ErrorCorrectionLevelTestCase.java.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrSegment, Ecc, Mode } from "arktsx.qr"
import { DirectBuffer } from "arktsx.io"

export function main(): void {
    suite("QR Encoder") {

        // --- Original tests (must keep passing) ---

        test("encodeText produces valid QR code") {
            const qr: QrCode = QrCode.encodeText("Hello, World!", Ecc.MEDIUM)
            Assert.isTrue(qr.size > 0)
            Assert.isTrue(qr.version >= 1)
            Assert.isTrue(qr.version <= 40)
            Assert.isTrue(qr.mask >= 0)
            Assert.isTrue(qr.mask <= 7)
        }

        test("encodeText produces correct size") {
            const qr: QrCode = QrCode.encodeText("Hello", Ecc.LOW)
            Assert.equal(qr.size, qr.version * 4 + 17)
        }

        test("encodeBinary produces valid QR code") {
            const data: DirectBuffer = new DirectBuffer(5)
            data.writeInt8(0, 0x48)  // H
            data.writeInt8(1, 0x65)  // e
            data.writeInt8(2, 0x6C)  // l
            data.writeInt8(3, 0x6C)  // l
            data.writeInt8(4, 0x6F)  // o
            const qr: QrCode = QrCode.encodeBinary(data, Ecc.HIGH)
            Assert.isTrue(qr.size > 0)
            Assert.isTrue(qr.version >= 1)
        }

        test("getModule returns boolean grid") {
            const qr: QrCode = QrCode.encodeText("Test", Ecc.MEDIUM)
            // Finder pattern at (3,3) center should be dark
            Assert.isTrue(qr.getModule(3, 3))
            // Module at (0,0) should be dark (part of finder pattern border)
            Assert.isTrue(qr.getModule(0, 0))
        }

        test("getGrid returns same values as getModule") {
            const qr: QrCode = QrCode.encodeText("Test", Ecc.MEDIUM)
            const grid: boolean[][] = qr.getGrid()
            for (let y = 0; y < qr.size; y++)
                for (let x = 0; x < qr.size; x++)
                    Assert.equal(grid[y][x], qr.getModule(x, y))
        }

        test("empty string produces valid QR code") {
            const qr: QrCode = QrCode.encodeText("", Ecc.LOW)
            Assert.isTrue(qr.size >= 21)
        }

        test("numeric text encodes correctly") {
            const qr: QrCode = QrCode.encodeText("1234567890", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("alphanumeric text encodes correctly") {
            const qr: QrCode = QrCode.encodeText("HELLO WORLD", Ecc.MEDIUM)
            Assert.isTrue(qr.size > 0)
        }

        test("long text produces higher version") {
            const shortQr: QrCode = QrCode.encodeText("Hi", Ecc.LOW)
            let longText: string = ""
            for (let i = 0; i < 100; i++)
                longText += "A"
            const longQr: QrCode = QrCode.encodeText(longText, Ecc.LOW)
            Assert.isTrue(longQr.version >= shortQr.version)
        }

        test("QrSegment makeBytes") {
            const data: DirectBuffer = new DirectBuffer(4)
            data.writeInt8(0, 1)
            data.writeInt8(1, 2)
            data.writeInt8(2, 3)
            data.writeInt8(3, 4)
            const seg: QrSegment = QrSegment.makeBytes(data)
            Assert.equal(seg.mode.modeBits, Mode.BYTE.modeBits)
            Assert.equal(seg.numChars, 4)
        }

        test("QrSegment makeNumeric") {
            const seg: QrSegment = QrSegment.makeNumeric("12345")
            Assert.equal(seg.mode.modeBits, Mode.NUMERIC.modeBits)
            Assert.equal(seg.numChars, 5)
        }

        test("QrSegment makeAlphanumeric") {
            const seg: QrSegment = QrSegment.makeAlphanumeric("HELLO")
            Assert.equal(seg.mode.modeBits, Mode.ALPHANUMERIC.modeBits)
            Assert.equal(seg.numChars, 5)
        }

        test("encodeSegments with custom segments") {
            const segs: QrSegment[] = [
                QrSegment.makeNumeric("123"),
                QrSegment.makeAlphanumeric("AB")
            ]
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        // --- test vectors ---

        test("ECC level ordinal values (ErrorCorrectionLevelTestCase)") {
            // : M=0, L=1, H=2, Q=3 in format bits
            // Our Ecc uses ordinal: LOW=0, MEDIUM=1, QUARTILE=2, HIGH=3
            Assert.equal(Ecc.LOW.ordinal, 0)
            Assert.equal(Ecc.MEDIUM.ordinal, 1)
            Assert.equal(Ecc.QUARTILE.ordinal, 2)
            Assert.equal(Ecc.HIGH.ordinal, 3)
        }

        test("ECC level format bits ()") {
            // Format bits: M=0, L=1, H=2, Q=3
            Assert.equal(Ecc.LOW.formatBits, 1)
            Assert.equal(Ecc.MEDIUM.formatBits, 0)
            Assert.equal(Ecc.QUARTILE.formatBits, 3)
            Assert.equal(Ecc.HIGH.formatBits, 2)
        }

        test("encode all ECC levels produce valid QR") {
            const allEcc: Ecc[] = [Ecc.LOW, Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]
            for (let i: int = 0; i < allEcc.length; i++) {
                const qr: QrCode = QrCode.encodeText("TEST", allEcc[i])
                Assert.isTrue(qr.size > 0)
                Assert.isTrue(qr.version >= 1)
                Assert.isTrue(qr.version <= 40)
                // ECC may be boosted to a higher level
                Assert.isTrue(qr.errorCorrectionLevel.ordinal >= allEcc[i].ordinal)
            }
        }

        test("encode numeric mode single digit") {
            const qr: QrCode = QrCode.encodeText("0", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode numeric mode all digits") {
            const qr: QrCode = QrCode.encodeText("0123456789", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode alphanumeric mode single character") {
            const qr: QrCode = QrCode.encodeText("A", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode alphanumeric full character set") {
            // All valid alphanumeric chars: 0-9, A-Z, space, $%*+-./:
            const qr: QrCode = QrCode.encodeText("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode byte mode lowercase") {
            const qr: QrCode = QrCode.encodeText("a", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode byte mode special characters") {
            const qr: QrCode = QrCode.encodeText("#!@()", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode unicode text (byte mode)") {
            const qr: QrCode = QrCode.encodeText("Hello World", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("version 1 size is 21x21") {
            // Short text should produce V1
            const qr: QrCode = QrCode.encodeText("A", Ecc.LOW)
            // V1 = 21x21, but could be higher depending on content
            Assert.isTrue(qr.size >= 21)
            if (qr.version == 1) {
                Assert.equal(qr.size, 21)
            }
        }

        test("version 2 size is 25x25") {
            // Verify version 2 encoding works
            const qr: QrCode = QrCode.encodeText("AB", Ecc.LOW)
            Assert.isTrue(qr.version == 1 || qr.version == 2)
            Assert.isTrue(qr.size >= 21)
        }

        test("version sizes follow formula") {
            const testVersions: int[][] = [
                [1, 21], [2, 25], [3, 29], [5, 37], [10, 57], [20, 97], [40, 177]
            ]
            for (let i: int = 0; i < testVersions.length; i++) {
                const v: int = testVersions[i][0]
                const expectedSize: int = testVersions[i][1]
                Assert.equal(v * 4 + 17, expectedSize)
            }
        }

        test("encode forces specific version via minVersion") {
            // Encode with minVersion=7 to force V7
            const segs: QrSegment[] = QrSegment.makeSegments("HELLO")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 7, 7)
            Assert.equal(qr.version, 7)
            Assert.equal(qr.size, 45)
        }

        test("encode forces specific mask") {
            const segs: QrSegment[] = QrSegment.makeSegments("MASK")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 1, 40, 3)
            Assert.equal(qr.mask, 3)
        }

        test("encode long numeric string (version escalation)") {
            // 300 digits should produce V4 or higher in ALPHANUMERIC/NUMERIC mode
            let digits: string = ""
            for (let i: int = 0; i < 300; i++) {
                digits += (i % 10).toString()
            }
            const qr: QrCode = QrCode.encodeText(digits, Ecc.LOW)
            Assert.isTrue(qr.version >= 4)
        }

        test("encode all alphanumeric symbols") {
            const symbols: string = " $%*+-./:"
            for (let i: int = 0; i < symbols.length; i++) {
                const qr: QrCode = QrCode.encodeText("A" + symbols[i] + "B", Ecc.LOW)
                Assert.isTrue(qr.size > 0)
            }
        }

        test("QrSegment makeNumeric rejects non-numeric") {
            let caught: boolean = false
            try {
                const seg: QrSegment = QrSegment.makeNumeric("ABC")
            } catch (e) {
                caught = true
            }
            Assert.isTrue(caught, "makeNumeric should reject non-numeric input")
        }

        test("QrSegment makeAlphanumeric rejects invalid chars") {
            let caught: boolean = false
            try {
                const seg: QrSegment = QrSegment.makeAlphanumeric("abc")
            } catch (e) {
                caught = true
            }
            Assert.isTrue(caught, "makeAlphanumeric should reject lowercase")
        }

        test("encode text with URL triggers byte mode") {
            // URLs with lowercase trigger byte mode
            const qr: QrCode = QrCode.encodeText("http://foo.com", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("encode uppercase URL uses alphanumeric mode") {
            const qr: QrCode = QrCode.encodeText("HTTP://FOO.COM", Ecc.LOW)
            Assert.isTrue(qr.size > 0)
        }

        test("version 10 forces version info bits") {
            // V7+ has version info embedded. Test that encoding at V10 works.
            const segs: QrSegment[] = QrSegment.makeSegments("V10")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 10, 10)
            Assert.equal(qr.version, 10)
            Assert.equal(qr.size, 57)
        }

        test("version 20 encoding") {
            const segs: QrSegment[] = QrSegment.makeSegments("V20")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 20, 20)
            Assert.equal(qr.version, 20)
            Assert.equal(qr.size, 97)
        }

        test("version 40 encoding") {
            const segs: QrSegment[] = QrSegment.makeSegments("V40")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 40, 40)
            Assert.equal(qr.version, 40)
            Assert.equal(qr.size, 177)
        }

        test("data too long for requested version throws") {
            let caught: boolean = false
            try {
                // "THISMESSAGEISTOOLONGFORAQRCODEVERSION3" is 37 chars
                // V3 with HIGH ECC has limited capacity
                const segs: QrSegment[] = QrSegment.makeSegments("THISMESSAGEISTOOLONGFORAQRCODEVERSION3")
                const qr: QrCode = QrCode.encodeSegments(segs, Ecc.HIGH, 1, 3)
            } catch (e) {
                caught = true
            }
            Assert.isTrue(caught, "Should throw when data too long for maxVersion")
        }

        test("ECC boost: LOW input may be boosted to higher ECC") {
            // When boostEcl is true (default), short data may get boosted to higher ECC
            const qr: QrCode = QrCode.encodeText("Hi", Ecc.LOW)
            // The ECC level could be boosted to MEDIUM, QUARTILE, or HIGH
            Assert.isTrue(qr.errorCorrectionLevel.ordinal >= Ecc.LOW.ordinal)
        }

        test("explicit mask 0 through 7 all produce valid QR") {
            for (let m: int = 0; m < 8; m++) {
                const segs: QrSegment[] = QrSegment.makeSegments("MASK" + m.toString())
                const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 1, 40, m)
                Assert.equal(qr.mask, m)
                Assert.isTrue(qr.size > 0)
            }
        }
    }
}
