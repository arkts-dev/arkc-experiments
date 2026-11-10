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

// Perspective transform and grid sampling tests.
// 
// Since the QR module doesn't expose a public perspective transform API directly,
// these tests verify the scanner pipeline handles perspective distortion correctly
// through the scanFromBinaryGrid interface.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, Ecc, scanFromBinaryGrid } from "arktsx.qr"

// Render QR to frame with scale and offset.
function renderQrToFrame(qrGrid: boolean[][], qrSize: int, scale: int,
    offsetX: int, offsetY: int, frameWidth: int, frameHeight: int): boolean[][] {
    let frame: boolean[][] = []
    for (let y: int = 0; y < frameHeight; y++) {
        let row: boolean[] = []
        for (let x: int = 0; x < frameWidth; x++) {
            if (x < offsetX || y < offsetY) {
                row.push(false)
            } else {
                const qx: int = Math.floor((x - offsetX) / scale).toInt()
                const qy: int = Math.floor((y - offsetY) / scale).toInt()
                if (qx >= 0 && qx < qrSize && qy >= 0 && qy < qrSize) {
                    row.push(qrGrid[qy][qx])
                } else {
                    row.push(false)
                }
            }
        }
        frame.push(row)
    }
    return frame
}

// Apply a simple affine skew to a rendered frame.
// This simulates a perspective distortion by shifting rows horizontally.
function applyHorizontalSkew(frame: boolean[][], skewPixels: int): boolean[][] {
    const height: int = frame.length
    const width: int = frame[0].length
    let result: boolean[][] = []
    for (let y: int = 0; y < height; y++) {
        let row: boolean[] = []
        const shift: int = Math.floor(y * skewPixels / height).toInt()
        for (let x: int = 0; x < width; x++) {
            const srcX: int = x - shift
            if (srcX >= 0 && srcX < width) {
                row.push(frame[y][srcX])
            } else {
                row.push(false)
            }
        }
        result.push(row)
    }
    return result
}

export function main(): void {
    suite("Perspective Transform") {

        test("identity -- no distortion scan succeeds") {
            const original: string = "IDENTITY"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 4
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2
            const frame: boolean[][] = renderQrToFrame(grid, size, scale, quietZone, quietZone, frameSize, frameSize)
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("grid sampling at 3x scale (minimum practical)") {
            const original: string = "SCALE3"
            const qr: QrCode = QrCode.encodeText(original, Ecc.MEDIUM)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 3
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2
            const frame: boolean[][] = renderQrToFrame(grid, size, scale, quietZone, quietZone, frameSize, frameSize)
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("grid sampling at 6x scale") {
            const original: string = "SCALE6"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 6
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2
            const frame: boolean[][] = renderQrToFrame(grid, size, scale, quietZone, quietZone, frameSize, frameSize)
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("scan with horizontal skew (simulated perspective)") {
            const original: string = "SKEWED"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 5
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2 + 10
            let frame: boolean[][] = renderQrToFrame(grid, size, scale, quietZone, quietZone, frameSize, frameSize)
            // Apply slight horizontal skew (2 pixels of total shift across image)
            frame = applyHorizontalSkew(frame, 2)
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("scan off-center with asymmetric offset") {
            const original: string = "OFFSET"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 4
            const quietZone: int = scale * 4
            // Asymmetric: more padding on right and bottom
            const frameWidth: int = size * scale + quietZone + quietZone + 40
            const frameHeight: int = size * scale + quietZone + quietZone + 30
            const offsetX: int = quietZone + 5
            const offsetY: int = quietZone + 3
            const frame: boolean[][] = renderQrToFrame(grid, size, scale, offsetX, offsetY, frameWidth, frameHeight)
            const result = scanFromBinaryGrid(frame)
            Assert.equal(result.text, original)
        }

        test("raw grid roundtrip (no perspective, direct decode)") {
            // This tests the decoder directly without any perspective transform
            const testStrings: string[] = ["A", "AB", "ABC", "0123", "Hello World", "https://test.org"]
            for (let i: int = 0; i < testStrings.length; i++) {
                const qr: QrCode = QrCode.encodeText(testStrings[i], Ecc.LOW)
                const grid: boolean[][] = qr.getGrid()
                // Use grid directly -- no scaling, no offset
                const result = scanFromBinaryGrid(grid)
                Assert.equal(result.text, testStrings[i])
            }
        }
    }
}
