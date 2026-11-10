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

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, Ecc, scanFromBinaryGrid, scanFromRgba } from "arktsx.qr"
import { DirectBuffer } from "arktsx.io"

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

export function main(): void {
    suite("QR Scanner") {
        test("scan centered QR code with quiet zone") {
            const original: string = "HELLO"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const qrGrid: boolean[][] = qr.getGrid()
            const qrSize: int = qr.size
            const scale: int = 4
            // QR spec requires 4+ modules of quiet zone (whitespace border)
            const quietZone: int = scale * 4
            const frameWidth: int = qrSize * scale + quietZone * 2
            const frameHeight: int = frameWidth
            const offsetX: int = quietZone
            const offsetY: int = quietZone
            const frame: boolean[][] = renderQrToFrame(qrGrid, qrSize, scale, offsetX, offsetY, frameWidth, frameHeight)
            const result = scanFromBinaryGrid(frame)
            console.log("[SCANNER] centered scan decoded: " + result.text)
            Assert.equal(result.text, original)
        }

        test("scan off-center QR code") {
            const original: string = "HELLO"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const qrGrid: boolean[][] = qr.getGrid()
            const qrSize: int = qr.size
            const scale: int = 4
            const quietZone: int = scale * 4
            const frameWidth: int = qrSize * scale + quietZone * 2 + 20
            const frameHeight: int = qrSize * scale + quietZone * 2 + 10
            const offsetX: int = quietZone + 10
            const offsetY: int = quietZone + 5
            const frame: boolean[][] = renderQrToFrame(qrGrid, qrSize, scale, offsetX, offsetY, frameWidth, frameHeight)
            const result = scanFromBinaryGrid(frame)
            console.log("[SCANNER] off-center scan decoded: " + result.text)
            Assert.equal(result.text, original)
        }

        test("scan URL") {
            const original: string = "https://example.com/path"
            const qr: QrCode = QrCode.encodeText(original, Ecc.LOW)
            const qrGrid: boolean[][] = qr.getGrid()
            const qrSize: int = qr.size
            const scale: int = 5
            const quietZone: int = scale * 4
            const frameWidth: int = qrSize * scale + quietZone * 2
            const frameHeight: int = frameWidth
            const offsetX: int = quietZone
            const offsetY: int = quietZone
            const frame: boolean[][] = renderQrToFrame(qrGrid, qrSize, scale, offsetX, offsetY, frameWidth, frameHeight)
            const result = scanFromBinaryGrid(frame)
            console.log("[SCANNER] URL scan decoded: " + result.text)
            Assert.equal(result.text, original)
        }

        // Render QR to grayscale RGBA buffer and scan through full pipeline
        test("scan V2-HIGH from RGBA grayscale render") {
            const original: string = "Hello, World!"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const qrSize: int = qr.size
            const scale: int = 7
            const quietZone: int = scale * 4
            const frameWidth: int = qrSize * scale + quietZone * 2
            const frameHeight: int = frameWidth
            const rgbaStride: int = frameWidth * 4
            const rgba: DirectBuffer = new DirectBuffer(frameWidth * frameHeight * 4)
            let off: int = 0
            for (let y: int = 0; y < frameHeight; y++) {
                for (let x: int = 0; x < frameWidth; x++) {
                    // Check quiet zone bounds first - ArkTS int division truncates toward zero,
                    // so negative (x-quietZone)/scale maps to 0 instead of -1
                    let dark: boolean = false
                    if (x >= quietZone && y >= quietZone &&
                        x < quietZone + qrSize * scale && y < quietZone + qrSize * scale) {
                        const qx: int = (x - quietZone) / scale
                        const qy: int = (y - quietZone) / scale
                        dark = qx >= 0 && qx < qrSize && qy >= 0 && qy < qrSize && qr.getModule(qx, qy)
                    }
                    const v: int = dark ? 0 : 255
                    rgba.writeInt8(off, v)        // R
                    rgba.writeInt8(off + 1, v)    // G
                    rgba.writeInt8(off + 2, v)    // B
                    rgba.writeInt8(off + 3, 255)  // A
                    off += 4
                }
            }
            const result = scanFromRgba(rgba, frameWidth, frameHeight, -1, rgbaStride)
            Assert.isNotNull(result, "scanFromRgba returned null for V2-HIGH RGBA")
            Assert.equal(result!.text, original)
            rgba.close()
        }

        // Same but with smaller module size (closer to camera conditions)
        test("scan V2-HIGH small modules from RGBA") {
            const original: string = "Test123"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const qrSize: int = qr.size
            const scale: int = 4
            const quietZone: int = scale * 4
            const frameWidth: int = qrSize * scale + quietZone * 2
            const frameHeight: int = frameWidth
            const rgbaStride: int = frameWidth * 4
            const rgba: DirectBuffer = new DirectBuffer(frameWidth * frameHeight * 4)
            let off: int = 0
            for (let y: int = 0; y < frameHeight; y++) {
                for (let x: int = 0; x < frameWidth; x++) {
                    let dark: boolean = false
                    if (x >= quietZone && y >= quietZone &&
                        x < quietZone + qrSize * scale && y < quietZone + qrSize * scale) {
                        const qx: int = (x - quietZone) / scale
                        const qy: int = (y - quietZone) / scale
                        dark = qx >= 0 && qx < qrSize && qy >= 0 && qy < qrSize && qr.getModule(qx, qy)
                    }
                    const v: int = dark ? 0 : 255
                    rgba.writeInt8(off, v)
                    rgba.writeInt8(off + 1, v)
                    rgba.writeInt8(off + 2, v)
                    rgba.writeInt8(off + 3, 255)
                    off += 4
                }
            }
            const result = scanFromRgba(rgba, frameWidth, frameHeight, -1, rgbaStride)
            Assert.isNotNull(result, "scanFromRgba returned null for V2-HIGH small modules")
            Assert.equal(result!.text, original)
            rgba.close()
        }
    }
}
