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

// QR decoder tests with roundtrip encode->decode
// Tests all versions, ECC levels, encoding modes.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrDecoder, Ecc, QrSegment } from "arktsx.qr"
import { DirectBuffer } from "arktsx.io"

export function main(): void {
    suite("QR Decoder") {

        // --- Original tests (must keep passing) ---

        test("round trip decode short text") {
            const original: string = "Hello"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("round trip decode HELLO") {
            const original: string = "HELLO"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("round trip decode numeric") {
            const original: string = "1234567890"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("round trip decode URL") {
            const original: string = "https://example.com"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("round trip decode medium ECC") {
            const original: string = "Test with medium ECC"
            const qr: QrCode = QrCode.encodeText(original, Ecc.MEDIUM)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("round trip decode high ECC") {
            const original: string = "High error correction"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        // --- New tests test vectors ---

        test("round trip decode all ECC levels") {
            const allEcc: Ecc[] = [Ecc.LOW, Ecc.MEDIUM, Ecc.QUARTILE, Ecc.HIGH]
            const text: string = "ECC TEST"
            for (let i: int = 0; i < allEcc.length; i++) {
                const qr: QrCode = QrCode.encodeText(text, allEcc[i])
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, text)
                // ECC may be boosted to a higher level
                Assert.isTrue(result.ecl.ordinal >= allEcc[i].ordinal)
            }
        }

        test("round trip decode all encoding modes") {
            // Numeric mode
            let qr: QrCode = QrCode.encodeText("1234567890", Ecc.LOW)
            let result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "1234567890")

            // Alphanumeric mode
            qr = QrCode.encodeText("HELLO WORLD", Ecc.MEDIUM)
            result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "HELLO WORLD")

            // Byte mode (lowercase triggers byte mode)
            qr = QrCode.encodeText("hello", Ecc.LOW)
            result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "hello")

            // Empty string
            qr = QrCode.encodeText("", Ecc.LOW)
            result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "")
        }

        test("round trip decode specific versions") {
            // Test specific version by forcing with minVersion
            const versions: int[] = [1, 2, 3, 5, 10]
            for (let i: int = 0; i < versions.length; i++) {
                const v: int = versions[i]
                const segs: QrSegment[] = QrSegment.makeSegments("V" + v.toString())
                const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, v, v)
                Assert.equal(qr.version, v)
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, "V" + v.toString())
            }
        }

        test("round trip decode V7 (forces version info)") {
            // V7+ has version info embedded in the QR code
            const segs: QrSegment[] = QrSegment.makeSegments("VERSION7")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.MEDIUM, 7, 7)
            Assert.equal(qr.version, 7)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "VERSION7")
            Assert.equal(result.version, 7)
        }

        test("round trip decode V10") {
            const segs: QrSegment[] = QrSegment.makeSegments("DECODEV10!")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 10, 10)
            Assert.equal(qr.version, 10)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "DECODEV10!")
        }

        test("round trip decode multi-segment QR") {
            // Create a QR with numeric + alphanumeric segments
            const segs: QrSegment[] = [
                QrSegment.makeNumeric("123"),
                QrSegment.makeAlphanumeric("AB")
            ]
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "123AB")
        }

        test("errorsCorrected is 0 for clean roundtrip") {
            const qr: QrCode = QrCode.encodeText("CLEAN", Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.errorsCorrected, 0)
        }

        test("decoder reports correct version") {
            const segs: QrSegment[] = QrSegment.makeSegments("VERSION")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 5, 5)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.version, 5)
        }

        test("decoder reports correct ECC level") {
            const qr: QrCode = QrCode.encodeText("ECL", Ecc.HIGH)
            const result = QrDecoder.decode(qr.getGrid())
            // HIGH cannot be boosted further
            Assert.equal(result.ecl.ordinal, Ecc.HIGH.ordinal)
        }

        test("decoder returns segments") {
            const qr: QrCode = QrCode.encodeText("SEGMENTS", Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.isTrue(result.segments.length > 0)
        }

        test("round trip decode binary data") {
            const data: DirectBuffer = new DirectBuffer(8)
            data.writeInt8(0, 0x00)
            data.writeInt8(1, 0x01)
            data.writeInt8(2, 0x7F)
            data.writeInt8(3, 0x80)
            data.writeInt8(4, 0xFF)
            data.writeInt8(5, 0x42)
            data.writeInt8(6, 0xAA)
            data.writeInt8(7, 0x55)
            const qr: QrCode = QrCode.encodeBinary(data, Ecc.MEDIUM)
            const result = QrDecoder.decode(qr.getGrid())
            // Verify byte content
            Assert.equal(result.bytes.readInt8(0), 0x00)
            Assert.equal(result.bytes.readInt8(1) & 0xFF, 0x01)
            Assert.equal(result.bytes.readInt8(2) & 0xFF, 0x7F)
            Assert.equal(result.bytes.readInt8(3) & 0xFF, 0x80)
            Assert.equal(result.bytes.readInt8(4) & 0xFF, 0xFF)
            Assert.equal(result.bytes.readInt8(5) & 0xFF, 0x42)
            Assert.equal(result.bytes.readInt8(6) & 0xFF, 0xAA)
            Assert.equal(result.bytes.readInt8(7) & 0xFF, 0x55)
        }

        test("round trip decode single character") {
            const chars: string[] = ["A", "0", "a", "Z", "9", " "]
            for (let i: int = 0; i < chars.length; i++) {
                const qr: QrCode = QrCode.encodeText(chars[i], Ecc.LOW)
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, chars[i])
            }
        }

        test("round trip decode with all masks") {
            for (let m: int = 0; m < 8; m++) {
                const segs: QrSegment[] = QrSegment.makeSegments("MASK" + m.toString())
                const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 1, 40, m)
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, "MASK" + m.toString())
            }
        }

        test("round trip long text (version escalation)") {
            // Text long enough to span multiple versions
            let longText: string = ""
            for (let i: int = 0; i < 200; i++) {
                longText += "A"
            }
            const qr: QrCode = QrCode.encodeText(longText, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, longText)
        }

        test("round trip numeric only (300 digits)") {
            let digits: string = ""
            for (let i: int = 0; i < 300; i++) {
                digits += (i % 10).toString()
            }
            const qr: QrCode = QrCode.encodeText(digits, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, digits)
        }
    }
}
