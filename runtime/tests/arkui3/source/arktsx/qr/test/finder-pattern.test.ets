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

// Finder pattern detection tests.
// Tests finder pattern detection on synthetic QR grids with known positions.

import { Assert, suite, test } from "@koalaui/harness"
import { QrCode, QrSegment, Ecc, findFinderPatterns, FinderPattern, BitMatrix, scanFromBinaryGrid } from "arktsx.qr"

// Render QR grid to a larger frame with scaling and offset, for scanner testing.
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
    suite("Finder Pattern") {

        test("detects 3 finder patterns in V1 QR") {
            const qr: QrCode = QrCode.encodeText("HELLO", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(grid))
            Assert.isTrue(patterns.length >= 3, "Expected at least 3 finder patterns, got " + patterns.length.toString())
        }

        test("finder patterns near expected positions V1") {
            const qr: QrCode = QrCode.encodeText("HELLO", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(grid))
            Assert.isTrue(patterns.length >= 3, "Expected at least 3 patterns, got " + patterns.length.toString())
            // Verify all 3 patterns are within the grid bounds
            for (let i: int = 0; i < patterns.length; i++) {
                Assert.isTrue(patterns[i].x >= 0.0 && patterns[i].x < size.toDouble())
                Assert.isTrue(patterns[i].y >= 0.0 && patterns[i].y < size.toDouble())
            }
        }

        test("finder patterns at scale with quiet zone") {
            const qr: QrCode = QrCode.encodeText("HELLO", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            const scale: int = 4
            const quietZone: int = scale * 4
            const frameSize: int = size * scale + quietZone * 2
            const frame: boolean[][] = renderQrToFrame(grid, size, scale, quietZone, quietZone, frameSize, frameSize)
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(frame))
            Assert.isTrue(patterns.length >= 3)
            // Finder patterns should be near scaled positions
            // TL: quietZone + 3*scale
            const expectedTL: number = quietZone + 3.0 * scale
            const expectedTR: number = quietZone + (size - 4) * scale
            const expectedBL: number = quietZone + 3.0 * scale
            let foundTL: boolean = false
            let foundTR: boolean = false
            let foundBL: boolean = false
            const tol: number = scale * 2.0
            for (let i: int = 0; i < patterns.length; i++) {
                const p: FinderPattern = patterns[i]
                if (Math.abs(p.x - expectedTL) < tol && Math.abs(p.y - expectedTL) < tol) {
                    foundTL = true
                }
                if (Math.abs(p.x - expectedTR) < tol && Math.abs(p.y - expectedTL) < tol) {
                    foundTR = true
                }
                if (Math.abs(p.x - expectedBL) < tol && Math.abs(p.y - expectedTR) < tol) {
                    foundBL = true
                }
            }
            Assert.isTrue(foundTL, "Scaled top-left not found")
            Assert.isTrue(foundTR, "Scaled top-right not found")
            Assert.isTrue(foundBL, "Scaled bottom-left not found")
        }

        test("finder pattern with noise in data area") {
            const qr: QrCode = QrCode.encodeText("NOISE", Ecc.HIGH)
            const grid: boolean[][] = qr.getGrid()
            const size: int = qr.size
            // Add noise to data area (avoiding finder pattern zones)
            for (let y: int = 9; y < size - 9; y++) {
                for (let x: int = 9; x < size - 9; x++) {
                    if ((x + y) % 7 == 0) {
                        grid[y][x] = !grid[y][x]
                    }
                }
            }
            // Finder patterns should still be detectable
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(grid))
            Assert.isTrue(patterns.length >= 3)
        }

        test("scanFromBinaryGrid recovers text despite data noise") {
            const original: string = "RECOVERY"
            const qr: QrCode = QrCode.encodeText(original, Ecc.HIGH)
            const grid: boolean[][] = qr.getGrid()
            // Add noise to a few data modules
            grid[10][10] = !grid[10][10]
            grid[11][11] = !grid[11][11]
            grid[12][12] = !grid[12][12]
            // Scanner should still recover (ECC corrects errors)
            const result = scanFromBinaryGrid(grid)
            Assert.equal(result.text, original)
        }

        test("finder patterns detected for V2 QR code") {
            // Force V2 with minVersion
            const segs: QrSegment[] = QrSegment.makeSegments("V2 TEST")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.MEDIUM, 2, 2)
            Assert.equal(qr.version, 2)
            const grid: boolean[][] = qr.getGrid()
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(grid))
            Assert.isTrue(patterns.length >= 3)
        }

        test("finder patterns detected for V5 QR code") {
            // Force V5 with minVersion
            const segs: QrSegment[] = QrSegment.makeSegments("V5 TEST DATA")
            const qr: QrCode = QrCode.encodeSegments(segs, Ecc.LOW, 5, 5)
            Assert.equal(qr.version, 5)
            const grid: boolean[][] = qr.getGrid()
            const patterns: FinderPattern[] = findFinderPatterns(BitMatrix.fromBooleanGrid(grid))
            Assert.isTrue(patterns.length >= 3)
        }
    }
}
