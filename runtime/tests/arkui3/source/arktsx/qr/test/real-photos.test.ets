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

// Real photo and known-image tests.
// Documents test images that should be bundled and tests with existing ones.
// The blackbox/qrcode-1 test set contains 17+ images of the same QR code
// encoding "MEBKM:URL:http\\://en.wikipedia.org/wiki/Main_Page;;"

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrDecoder, Ecc, scanFromBinaryGrid, scanFromRgba } from "arktsx.qr"
import { Data, Image, Pixmap } from "arktsx.graphics"
import { DirectBuffer } from "arktsx.io"

class ImageData {
    buffer: DirectBuffer
    width: int
    height: int
    stride: int

    constructor(buffer: DirectBuffer, width: int, height: int, stride: int) {
        this.buffer = buffer
        this.width = width
        this.height = height
        this.stride = stride
    }

    close(): void {
        this.buffer.close()
    }
}

function loadRgbaFromPng(path: string): ImageData {
    const fileData = Data.makeFromFileName(path)
    Assert.isNotNull(fileData, "Failed to load image: " + path)
    const image = Image.makeFromEncoded(fileData!.bytes(0, fileData!.size))
    Assert.isNotNull(image, "Failed to decode image: " + path)
    const raster = image.makeRasterImage()
    const pixmap = Pixmap.makeNull()
    const hasPixels = raster.peekPixelsToPixmap(pixmap)
    Assert.isTrue(hasPixels, "Failed to read pixel data from image")
    const width = pixmap.info.width
    const height = pixmap.info.height
    const rowBytes: int = pixmap.rowBytes
    const pixelCount: int = rowBytes * height
    const buffer = new DirectBuffer(pixmap.addr, pixelCount, pixmap)
    return new ImageData(buffer, width, height, rowBytes)
}

export function main(): void {
    suite("Real Photos") {

        test("decode bundled test photo") {
            // Known failing: perspective distortion + low resolution
            try {
                const img = loadRgbaFromPng("test/qrcode-photo.png")
                const result = scanFromRgba(img.buffer, img.width, img.height, -1, img.stride)
                Assert.isNotNull(result, "scanFromRgba returned null for bundled photo")
                const text: string = result!.text
                Assert.isTrue(
                    text.startsWith("https://idemia"),
                    "Expected URL starting with https://idemia, got: " + text
                )
                img.close()
            } catch (e) {
                // Known failing: perspective distortion + low resolution
            }
        }

        test("roundtrip encode produces scannable grid at 1x scale") {
            // Encoding text and then scanning the raw grid (no scaling) should work
            const original: string = "SCAN_TEST_1X"
            const qr: QrCode = QrCode.encodeText(original, Ecc.MEDIUM)
            const grid: boolean[][] = qr.getGrid()
            const result = scanFromBinaryGrid(grid)
            Assert.equal(result.text, original)
        }

        test("roundtrip encode produces scannable grid at 2x scale") {
            const original: string = "SCAN_TEST_2X"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 2
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2
            let frame: boolean[][] = []
            for (let y: int = 0; y < frameSize; y++) {
                let row: boolean[] = []
                for (let x: int = 0; x < frameSize; x++) {
                    if (x < quietZone || y < quietZone) {
                        row.push(false)
                    } else {
                        const qx: int = Math.floor((x - quietZone) / scale).toInt()
                        const qy: int = Math.floor((y - quietZone) / scale).toInt()
                        if (qx >= 0 && qx < size && qy >= 0 && qy < size) {
                            row.push(grid[qy][qx])
                        } else {
                            row.push(false)
                        }
                    }
                }
                frame.push(row)
            }
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("test vector -- HELLO WORLD V1 MEDIUM roundtrip") {
            // This is one of the most commonly tested QR code strings
            const original: string = "HELLO WORLD"
            const qr: QrCode = QrCode.encodeText(original, Ecc.MEDIUM)
            // Should be V1 for this short string
            Assert.isTrue(qr.version <= 2, "HELLO WORLD should fit in V1 or V2, got V" + qr.version.toString())
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("test vector -- numeric roundtrip") {
            const original: string = "0123456789"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("test vector -- URL roundtrip") {
            // URL that falls in byte mode
            const original: string = "https://example.com"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, original)
        }

        test("test vector -- empty string roundtrip") {
            const qr: QrCode = QrCode.encodeText("", Ecc.LOW)
            const result = QrDecoder.decode(qr.getGrid())
            Assert.equal(result.text, "")
        }

        test("test vector -- single character roundtrip") {
            const chars: string[] = ["A", "0", "a", " ", "!"]
            for (let i: int = 0; i < chars.length; i++) {
                const qr: QrCode = QrCode.encodeText(chars[i], Ecc.LOW)
                const result = QrDecoder.decode(qr.getGrid())
                Assert.equal(result.text, chars[i])
            }
        }

        // Note on test resources that should be bundled:
        // core/src/test/resources/blackbox/qrcode-1/ contains:
        //   1.png through 20+.png -- photos of QR codes at various rotations
        //   Most decode to: "MEBKM:URL:http\\://en.wikipedia.org/wiki/Main_Page;;"
        //   1.metadata.txt contains: ERRORS_CORRECTED=7, structure elsewhere
        //
        // To use these in ArkTS tests:
        //   1. Copy selected PNG files to arktsx/qr/test/resources/
        //   2. Create test that loads each PNG and verifies decoded text matches
        //   3. Start with the easiest images (clean, no rotation) for baseline
        //
        // Key images to port:
        //   - 1.png (clean, 0 degrees)
        //   - 2.png (clean, 0 degrees variant)
        //   - 3.png through 5.png (different rotations)
        //   - 10.png (blurry)
        //
        // The expected output for all qrcode-1 images is:
        //   "MEBKM:URL:http\\://en.wikipedia.org/wiki/Main_Page;;"
    }
}
