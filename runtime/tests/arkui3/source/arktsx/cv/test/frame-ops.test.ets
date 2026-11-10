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
import { FrameOps, FrameOpsSession, InferenceSession } from "arktsx.cv"
import { DirectBuffer } from "arktsx.io"

function writePixel(buf: DirectBuffer, pxIndex: int, r: int, g: int, b: int): void {
    const off = pxIndex * 4
    buf.writeInt8(off, r)
    buf.writeInt8(off + 1, g)
    buf.writeInt8(off + 2, b)
    buf.writeInt8(off + 3, 255)
}

// Fills float32 flow buffers with the unit flow toward the center of a
// size x size block (top-left at blockX, blockY), zero elsewhere — what
// Cellpose flows converging on a mask's center look like. Every pixel is
// written: DirectBuffer memory is not zeroed.
function writeTowardCenterFlows(flowY: DirectBuffer, flowX: DirectBuffer, width: int, height: int, blockX: int, blockY: int, size: int): void {
    const unit: float = 1.0.toFloat()
    const negUnit: float = -1.0.toFloat()
    const invSqrt2: float = 0.70710678.toFloat()
    const negInvSqrt2: float = -0.70710678.toFloat()
    for (let i: int = 0; i < width * height; i++) {
        flowY.writeFloat32(i * 4, 0.0.toFloat())
        flowX.writeFloat32(i * 4, 0.0.toFloat())
    }
    const center: int = (size - 1) / 2
    for (let y: int = 0; y < size; y++) {
        for (let x: int = 0; x < size; x++) {
            const gy: int = center - y
            const gx: int = center - x
            if (gy == 0 && gx == 0) continue  // at the center the flow vanishes
            let fy: float = 0.0.toFloat()
            let fx: float = 0.0.toFloat()
            if (gy == 0) {
                fx = gx > 0 ? unit : negUnit
            } else if (gx == 0) {
                fy = gy > 0 ? unit : negUnit
            } else {
                fy = gy > 0 ? invSqrt2 : negInvSqrt2
                fx = gx > 0 ? invSqrt2 : negInvSqrt2
            }
            const px: int = (blockY + y) * width + (blockX + x)
            flowY.writeFloat32(px * 4, fy)
            flowX.writeFloat32(px * 4, fx)
        }
    }
}

export function main(): void {
    // Prime the native module before the first DirectBuffer. CvNativeModule's
    // static initializer (lib/generated/framework.ets) registers
    // "InteropNativeModule" -> "CvNativeModule"; without this, the first
    // `new DirectBuffer()` below fires InteropNativeModule.<cctor> first and
    // tries to dlopen the standalone libInteropNativeModule.so, which is not
    // shipped on the panda host.
    InferenceSession.getFinalizer()
    suite("FrameOps") {

        test("grayscale converts white to full luminance") {
            const rgba = new DirectBuffer(4)
            writePixel(rgba, 0, 255, 255, 255)
            const gray = new DirectBuffer(1)
            FrameOps.grayscale(rgba, 1, 1, gray)
            Assert.equal(gray.readInt8(0) & 0xFF, 255)
        }

        test("grayscale uses BT.601-ish luminance weights") {
            const rgba = new DirectBuffer(4)
            writePixel(rgba, 0, 255, 0, 0)
            const gray = new DirectBuffer(1)
            FrameOps.grayscale(rgba, 1, 1, gray)
            Assert.equal(gray.readInt8(0) & 0xFF, 76)
        }

        test("resizeRgba nearest-neighbor samples top-left for 2x2 to 1x1") {
            const src = new DirectBuffer(16)
            writePixel(src, 0, 255, 0, 0)      // (0,0) red
            writePixel(src, 1, 0, 255, 0)      // (1,0) green
            writePixel(src, 2, 0, 0, 255)      // (0,1) blue
            writePixel(src, 3, 255, 255, 255)  // (1,1) white
            const dst = new DirectBuffer(4)
            FrameOps.resizeRgba(src, 2, 2, dst, 1, 1)
            Assert.equal(dst.readInt8(0) & 0xFF, 255)
            Assert.equal(dst.readInt8(1) & 0xFF, 0)
            Assert.equal(dst.readInt8(2) & 0xFF, 0)
        }

        test("cropRgba extracts a sub-rectangle") {
            const src = new DirectBuffer(16)
            writePixel(src, 0, 255, 0, 0)
            writePixel(src, 1, 0, 255, 0)
            writePixel(src, 2, 0, 0, 255)
            writePixel(src, 3, 255, 255, 255)
            const dst = new DirectBuffer(4)
            FrameOps.cropRgba(src, 2, 2, 1, 0, 1, 1, dst)  // crop pixel (1,0) — green
            Assert.equal(dst.readInt8(0) & 0xFF, 0)
            Assert.equal(dst.readInt8(1) & 0xFF, 255)
            Assert.equal(dst.readInt8(2) & 0xFF, 0)
        }

        test("otsuThreshold marks the minority class as foreground") {
            // 4x4 bimodal: 9 dark pixels of 20, 7 bright of 220. The bright
            // class is the minority, so it becomes the foreground mask.
            const pixels: int[] = [
                20, 20, 20, 20,
                20, 20, 220, 220,
                20, 20, 20, 220,
                220, 220, 220, 220,
            ]
            const gray = new DirectBuffer(16)
            for (let i: int = 0; i < pixels.length; i++) {
                gray.writeInt8(i, pixels[i])
            }
            const outMask = new DirectBuffer(16)
            const threshold = FrameOps.otsuThreshold(gray, 4, 4, outMask)
            Assert.equal(threshold > 20 && threshold < 220, true)
            let foreground = 0
            for (let i: int = 0; i < 16; i++) {
                const expected = pixels[i] == 220 ? 1 : 0
                Assert.equal(outMask.readInt8(i) & 0xFF, expected)
                foreground += outMask.readInt8(i) & 0xFF
            }
            Assert.equal(foreground, 7)
        }

        test("connectedComponents labels blobs with centroids, areas and bounding boxes") {
            // 5x3 mask with two 4-connected blobs:
            //   1 1 0 0 0    blob A: (0,0),(1,0)      -> centroid (0,0), area 2, box (0,0)-(1,0)
            //   0 0 0 1 1    blob B: (3,1),(4,1),(3,2) -> centroid (3,1), area 3, box (3,1)-(4,2)
            //   0 0 0 1 0
            const maskValues: int[] = [
                1, 1, 0, 0, 0,
                0, 0, 0, 1, 1,
                0, 0, 0, 1, 0,
            ]
            const mask = new DirectBuffer(15)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const outBlobs = new DirectBuffer(4 * FrameOpsSession.BLOB_RECORD_BYTES)
            const session = new FrameOpsSession()
            const count = session.connectedComponents(mask, 5, 3, 4, outBlobs)
            Assert.equal(count, 2)
            // Blob A record: (x, y, area, minX, minY, maxX, maxY)
            Assert.equal(outBlobs.readInt32(0), 0)
            Assert.equal(outBlobs.readInt32(4), 0)
            Assert.equal(outBlobs.readInt32(8), 2)
            Assert.equal(outBlobs.readInt32(12), 0)
            Assert.equal(outBlobs.readInt32(16), 0)
            Assert.equal(outBlobs.readInt32(20), 1)
            Assert.equal(outBlobs.readInt32(24), 0)
            // Blob B record.
            Assert.equal(outBlobs.readInt32(28), 3)
            Assert.equal(outBlobs.readInt32(32), 1)
            Assert.equal(outBlobs.readInt32(36), 3)
            Assert.equal(outBlobs.readInt32(40), 3)
            Assert.equal(outBlobs.readInt32(44), 1)
            Assert.equal(outBlobs.readInt32(48), 4)
            Assert.equal(outBlobs.readInt32(52), 2)
            // The mask is consumed in place: every labeled pixel is zeroed.
            for (let i: int = 0; i < 15; i++) {
                Assert.equal(mask.readInt8(i) & 0xFF, 0)
            }
        }

        test("projectProfiles sums darkness per row and column") {
            // 3x2 gray:
            //   0,   255, 0    -> darkness 255, 0, 255
            //   255, 255, 0    -> darkness 0,   0, 255
            const grayValues: int[] = [0, 255, 0, 255, 255, 0]
            const gray = new DirectBuffer(6)
            for (let i: int = 0; i < grayValues.length; i++) {
                gray.writeInt8(i, grayValues[i])
            }
            const rowSums = new DirectBuffer(8)  // 2 rows * 4 bytes
            const colSums = new DirectBuffer(12) // 3 columns * 4 bytes
            FrameOps.projectProfiles(gray, 3, 2, rowSums, colSums)
            Assert.equal(rowSums.readInt32(0), 510) // 255 + 0 + 255
            Assert.equal(rowSums.readInt32(4), 255) // 0 + 0 + 255
            Assert.equal(colSums.readInt32(0), 255)
            Assert.equal(colSums.readInt32(4), 0)
            Assert.equal(colSums.readInt32(8), 510) // 255 + 255
        }

        test("cropGray extracts a sub-rectangle") {
            const srcValues: int[] = [10, 20, 30, 40, 50, 60]
            const src = new DirectBuffer(6)
            for (let i: int = 0; i < srcValues.length; i++) {
                src.writeInt8(i, srcValues[i])
            }
            const dst = new DirectBuffer(2)
            FrameOps.cropGray(src, 3, 2, 1, 1, 2, 1, dst) // row 1, columns 1-2
            Assert.equal(dst.readInt8(0) & 0xFF, 50)
            Assert.equal(dst.readInt8(1) & 0xFF, 60)
        }

        test("cropGray rejects an out-of-bounds rectangle") {
            const srcValues: int[] = [10, 20, 30, 40, 50, 60]
            const src = new DirectBuffer(6)
            for (let i: int = 0; i < srcValues.length; i++) {
                src.writeInt8(i, srcValues[i])
            }
            const dst = new DirectBuffer(2)
            let threw = false
            try {
                FrameOps.cropGray(src, 3, 2, 5, 0, 2, 1, dst) // x=5 past the edge
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("cropGray with a full-frame crop copies the source unchanged") {
            const srcValues: int[] = [10, 20, 30, 40, 50, 60]
            const src = new DirectBuffer(6)
            for (let i: int = 0; i < srcValues.length; i++) {
                src.writeInt8(i, srcValues[i])
            }
            const dst = new DirectBuffer(6)
            FrameOps.cropGray(src, 3, 2, 0, 0, 3, 2, dst)
            for (let i: int = 0; i < srcValues.length; i++) {
                Assert.equal(dst.readInt8(i) & 0xFF, srcValues[i])
            }
        }

        test("otsuThreshold bias widens the dark-foreground band without moving the threshold") {
            // 4x4 trimodal: five 20s, three 120s, eight 200s. Plain Otsu splits
            // after 119 (dark class = the five 20s, the minority), so bias 1.0
            // masks only the 20s while bias 1.5 raises the cut to 178 and also
            // captures the 120s. The returned threshold stays 119 either way.
            const pixels: int[] = [
                20, 20, 20, 20,
                20, 120, 120, 120,
                200, 200, 200, 200,
                200, 200, 200, 200,
            ]
            const gray = new DirectBuffer(16)
            for (let i: int = 0; i < pixels.length; i++) {
                gray.writeInt8(i, pixels[i])
            }
            const maskPlain = new DirectBuffer(16)
            const thresholdPlain = FrameOps.otsuThreshold(gray, 4, 4, maskPlain)
            Assert.equal(thresholdPlain, 119)
            let foreground = 0
            for (let i: int = 0; i < 16; i++) {
                foreground += maskPlain.readInt8(i) & 0xFF
            }
            Assert.equal(foreground, 5)
            Assert.equal(maskPlain.readInt8(5) & 0xFF, 0) // 120 stays background

            const maskWide = new DirectBuffer(16)
            const thresholdWide = FrameOps.otsuThreshold(gray, 4, 4, maskWide, 1.5)
            Assert.equal(thresholdWide, 119)
            foreground = 0
            for (let i: int = 0; i < 16; i++) {
                foreground += maskWide.readInt8(i) & 0xFF
            }
            Assert.equal(foreground, 8)
            Assert.equal(maskWide.readInt8(5) & 0xFF, 1) // 120 pulled into the band
            Assert.equal(maskWide.readInt8(8) & 0xFF, 0) // 200 stays background
        }

        test("otsuThreshold returns 0 and an empty mask for a uniform image") {
            const gray = new DirectBuffer(4)
            for (let i: int = 0; i < 4; i++) {
                gray.writeInt8(i, 128)
            }
            const outMask = new DirectBuffer(4)
            const threshold = FrameOps.otsuThreshold(gray, 2, 2, outMask)
            Assert.equal(threshold, 0)
            for (let i: int = 0; i < 4; i++) {
                Assert.equal(outMask.readInt8(i) & 0xFF, 0)
            }
        }

        test("connectedComponents treats diagonal pixels as separate blobs") {
            // 4-connectivity: (0,0) and (1,1) share only a corner. DirectBuffer
            // memory comes from malloc and is not zeroed, so write the zeros
            // explicitly.
            const maskValues: int[] = [1, 0, 0, 1]
            const mask = new DirectBuffer(4)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const outBlobs = new DirectBuffer(2 * FrameOpsSession.BLOB_RECORD_BYTES)
            const session = new FrameOpsSession()
            const count = session.connectedComponents(mask, 2, 2, 2, outBlobs)
            Assert.equal(count, 2)
            // Blob A: (x, y, area, minX, minY, maxX, maxY)
            Assert.equal(outBlobs.readInt32(0), 0)
            Assert.equal(outBlobs.readInt32(4), 0)
            Assert.equal(outBlobs.readInt32(8), 1)
            Assert.equal(outBlobs.readInt32(12), 0)
            Assert.equal(outBlobs.readInt32(16), 0)
            Assert.equal(outBlobs.readInt32(20), 0)
            Assert.equal(outBlobs.readInt32(24), 0)
            // Blob B
            Assert.equal(outBlobs.readInt32(28), 1)
            Assert.equal(outBlobs.readInt32(32), 1)
            Assert.equal(outBlobs.readInt32(36), 1)
            Assert.equal(outBlobs.readInt32(40), 1)
            Assert.equal(outBlobs.readInt32(44), 1)
            Assert.equal(outBlobs.readInt32(48), 1)
            Assert.equal(outBlobs.readInt32(52), 1)
        }

        test("connectedComponents stops at maxBlobs and leaves the rest unlabeled") {
            // 3x3 mask with three single-pixel blobs; maxBlobs=2 finds the two
            // row-major-first blobs, never writes a third record, and leaves
            // the third blob's pixel set in the mask.
            const maskValues: int[] = [
                1, 0, 1,
                0, 0, 0,
                0, 1, 0,
            ]
            const mask = new DirectBuffer(9)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const outBlobs = new DirectBuffer(3 * FrameOpsSession.BLOB_RECORD_BYTES)
            outBlobs.writeInt32(2 * FrameOpsSession.BLOB_RECORD_BYTES, -1) // sentinel in the unused third record
            const session = new FrameOpsSession()
            const count = session.connectedComponents(mask, 3, 3, 2, outBlobs)
            Assert.equal(count, 2)
            // Blob A at (0,0), blob B at (2,0): (x, y, area, minX, minY, maxX, maxY)
            Assert.equal(outBlobs.readInt32(0), 0)
            Assert.equal(outBlobs.readInt32(8), 1)
            Assert.equal(outBlobs.readInt32(28), 2)
            Assert.equal(outBlobs.readInt32(36), 1)
            Assert.equal(outBlobs.readInt32(2 * FrameOpsSession.BLOB_RECORD_BYTES), -1) // third record untouched
            Assert.equal(mask.readInt8(7) & 0xFF, 1)  // blob C not consumed
        }

        test("longestRunProfile reports the longest contiguous run per column and row") {
            // 5x4 mask:
            //   1 1 1 0 0   -> row runs: 3
            //   0 1 1 0 1   -> row runs: 2
            //   1 1 0 0 1   -> row runs: 2
            //   1 0 0 0 1   -> row runs: 1
            // Column runs: col0 2, col1 3, col2 2, col3 0, col4 3
            const maskValues: int[] = [
                1, 1, 1, 0, 0,
                0, 1, 1, 0, 1,
                1, 1, 0, 0, 1,
                1, 0, 0, 0, 1,
            ]
            const mask = new DirectBuffer(20)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const colRuns = new DirectBuffer(20) // 5 columns * 4 bytes
            const rowRuns = new DirectBuffer(16) // 4 rows * 4 bytes
            FrameOps.longestRunProfile(mask, 5, 4, colRuns, rowRuns)
            const expectedCols: int[] = [2, 3, 2, 0, 3]
            for (let x: int = 0; x < 5; x++) {
                Assert.equal(colRuns.readInt32(x * 4), expectedCols[x])
            }
            const expectedRows: int[] = [3, 2, 2, 1]
            for (let y: int = 0; y < 4; y++) {
                Assert.equal(rowRuns.readInt32(y * 4), expectedRows[y])
            }
        }

        test("longestRunProfile returns zero runs for an empty mask") {
            // Zero every byte: DirectBuffer memory is malloc'd, not zeroed.
            const mask = new DirectBuffer(4)
            for (let i: int = 0; i < 4; i++) {
                mask.writeInt8(i, 0)
            }
            const colRuns = new DirectBuffer(8)
            const rowRuns = new DirectBuffer(8)
            FrameOps.longestRunProfile(mask, 2, 2, colRuns, rowRuns)
            for (let i: int = 0; i < 2; i++) {
                Assert.equal(colRuns.readInt32(i * 4), 0)
                Assert.equal(rowRuns.readInt32(i * 4), 0)
            }
        }

        test("FrameOpsSession reuses its work buffer across calls") {
            // One session, two calls: the second must label correctly after
            // the first has seeded and dirtied the flood-fill scratch.
            const session = new FrameOpsSession()
            const maskAValues: int[] = [1, 0, 0, 1]
            const maskA = new DirectBuffer(4)
            for (let i: int = 0; i < maskAValues.length; i++) {
                maskA.writeInt8(i, maskAValues[i])
            }
            const outA = new DirectBuffer(2 * FrameOpsSession.BLOB_RECORD_BYTES)
            Assert.equal(session.connectedComponents(maskA, 2, 2, 2, outA), 2)

            const maskB = new DirectBuffer(4)
            for (let i: int = 0; i < 4; i++) {
                maskB.writeInt8(i, 1)
            }
            const outB = new DirectBuffer(FrameOpsSession.BLOB_RECORD_BYTES)
            Assert.equal(session.connectedComponents(maskB, 2, 2, 1, outB), 1)
            // Fully set 2x2: centroid (0, 0) by integer division, area 4,
            // box (0,0)-(1,1).
            Assert.equal(outB.readInt32(0), 0)
            Assert.equal(outB.readInt32(4), 0)
            Assert.equal(outB.readInt32(8), 4)
            Assert.equal(outB.readInt32(20), 1)
            Assert.equal(outB.readInt32(24), 1)
        }

        test("connectedComponents rejects an undersized blob buffer") {
            const mask = new DirectBuffer(1)
            mask.writeInt8(0, 1)
            const outBlobs = new DirectBuffer(FrameOpsSession.BLOB_RECORD_BYTES - 1) // one record needs the full stride
            const session = new FrameOpsSession()
            let threw = false
            try {
                session.connectedComponents(mask, 1, 1, 1, outBlobs)
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("otsuThreshold rejects a gray buffer smaller than width*height") {
            const gray = new DirectBuffer(3) // 2x2 needs 4
            const outMask = new DirectBuffer(4)
            let threw = false
            try {
                FrameOps.otsuThreshold(gray, 2, 2, outMask)
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("longestRunProfile rejects an undersized row-run buffer") {
            const mask = new DirectBuffer(4)
            const colRuns = new DirectBuffer(8)
            const rowRuns = new DirectBuffer(4) // 2 rows need 8
            let threw = false
            try {
                FrameOps.longestRunProfile(mask, 2, 2, colRuns, rowRuns)
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("removeGrid clears long runs and keeps short ones") {
            // 5x4 mask: a full top row (horizontal run 5), a full left column
            // (vertical run 4) and a 2x2 cell block. With kernelSize 4 both
            // lines are removed (runs >= 4) while the 2-run block survives.
            //   1 1 1 1 1
            //   1 0 0 0 0
            //   1 0 0 1 1
            //   1 0 0 1 1
            const maskValues: int[] = [
                1, 1, 1, 1, 1,
                1, 0, 0, 0, 0,
                1, 0, 0, 1, 1,
                1, 0, 0, 1, 1,
            ]
            const mask = new DirectBuffer(20)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const cells = new DirectBuffer(20)
            FrameOps.removeGrid(mask, 5, 4, 4, cells)
            for (let y: int = 0; y < 4; y++) {
                for (let x: int = 0; x < 5; x++) {
                    const expected = (x >= 3 && y >= 2) ? 1 : 0
                    Assert.equal(cells.readInt8(y * 5 + x) & 0xFF, expected)
                }
            }
        }

        test("removeGrid at the exact run length removes horizontal but not shorter vertical") {
            // Same mask, kernelSize 5: the top-row run (exactly 5) is removed,
            // the left-column run (4 < 5) survives below it, block survives.
            const maskValues: int[] = [
                1, 1, 1, 1, 1,
                1, 0, 0, 0, 0,
                1, 0, 0, 1, 1,
                1, 0, 0, 1, 1,
            ]
            const mask = new DirectBuffer(20)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const cells = new DirectBuffer(20)
            FrameOps.removeGrid(mask, 5, 4, 5, cells)
            for (let y: int = 0; y < 4; y++) {
                for (let x: int = 0; x < 5; x++) {
                    const expected = ((x == 0 && y >= 1) || (x >= 3 && y >= 2)) ? 1 : 0
                    Assert.equal(cells.readInt8(y * 5 + x) & 0xFF, expected)
                }
            }
        }

        test("removeGrid with a kernel larger than any run copies the mask") {
            // kernelSize 6 exceeds the longest run (5): nothing is grid.
            const maskValues: int[] = [
                1, 1, 1, 1, 1,
                1, 0, 0, 0, 0,
                1, 0, 0, 1, 1,
                1, 0, 0, 1, 1,
            ]
            const mask = new DirectBuffer(20)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const cells = new DirectBuffer(20)
            FrameOps.removeGrid(mask, 5, 4, 6, cells)
            for (let i: int = 0; i < 20; i++) {
                Assert.equal(cells.readInt8(i) & 0xFF, maskValues[i])
            }
        }

        test("removeGrid rejects a non-positive kernelSize") {
            const mask = new DirectBuffer(4)
            const cells = new DirectBuffer(4)
            let threw = false
            try {
                FrameOps.removeGrid(mask, 2, 2, 0, cells)
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("flatField is the identity on a uniform image") {
            // The background estimate of a uniform image is the uniform value
            // itself, and the re-centering mean equals it too, so the output
            // copies the input. Width 70 crosses the native 64-column strip
            // boundary of the vertical pass, so the narrower final strip is
            // covered too.
            const gray = new DirectBuffer(140)
            for (let i: int = 0; i < 140; i++) {
                gray.writeInt8(i, 100)
            }
            const out = new DirectBuffer(140)
            FrameOps.flatField(gray, 70, 2, 1, out)
            for (let i: int = 0; i < 140; i++) {
                Assert.equal(out.readInt8(i) & 0xFF, 100)
            }
        }

        test("flatField rejects a non-positive radius") {
            const gray = new DirectBuffer(4)
            const out = new DirectBuffer(4)
            let threw = false
            try {
                FrameOps.flatField(gray, 2, 2, 0, out)
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("flatField flattens a horizontal illumination gradient") {
            // 5x4, every row [100, 110, 120, 130, 140]. With radius 1 the
            // horizontal 80th percentile of a row evaluates to [110, 120,
            // 130, 140, 140], the vertical pass over the constant columns
            // keeps it, and the background mean is 128 — so the corrected
            // rows all read [118, 118, 118, 118, 128]: the gradient collapses
            // to one level (plus the usual last-column edge effect).
            const grayValues: int[] = [
                100, 110, 120, 130, 140,
                100, 110, 120, 130, 140,
                100, 110, 120, 130, 140,
                100, 110, 120, 130, 140,
            ]
            const gray = new DirectBuffer(20)
            for (let i: int = 0; i < grayValues.length; i++) {
                gray.writeInt8(i, grayValues[i])
            }
            const out = new DirectBuffer(20)
            FrameOps.flatField(gray, 5, 4, 1, out)
            const expected: int[] = [118, 118, 118, 118, 128]
            for (let y: int = 0; y < 4; y++) {
                for (let x: int = 0; x < 5; x++) {
                    Assert.equal(out.readInt8(y * 5 + x) & 0xFF, expected[x])
                }
            }
        }

        test("flatField keeps a dark cell as a local deviation") {
            // 4x3, uniform 100 with one dark cell (20) at (1, 1). Every
            // radius-1 window is at least two-thirds background, so the 80th
            // percentile never lands on the cell: the background estimate is
            // uniformly 100, the re-centering mean is a no-op, and the output
            // copies the input — the cell survives as the only deviation.
            const grayValues: int[] = [
                100, 100, 100, 100,
                100, 20, 100, 100,
                100, 100, 100, 100,
            ]
            const gray = new DirectBuffer(12)
            for (let i: int = 0; i < grayValues.length; i++) {
                gray.writeInt8(i, grayValues[i])
            }
            const out = new DirectBuffer(12)
            FrameOps.flatField(gray, 4, 3, 1, out)
            for (let i: int = 0; i < 12; i++) {
                Assert.equal(out.readInt8(i) & 0xFF, grayValues[i])
            }
        }

        test("otsuThreshold with an extreme bias produces a fully defined mask") {
            // A huge bias would overflow the int threshold conversion if cast
            // unclamped; the mask must stay well-defined 0/1 bytes.
            const pixels: int[] = [
                10, 60, 110, 160,
                20, 70, 120, 170,
                30, 80, 130, 180,
                40, 90, 140, 190,
            ]
            const gray = new DirectBuffer(16)
            for (let i: int = 0; i < pixels.length; i++) {
                gray.writeInt8(i, pixels[i])
            }
            const outMask = new DirectBuffer(16)
            const extremeBias: float = 1e30.toFloat()
            const threshold = FrameOps.otsuThreshold(gray, 4, 4, outMask, extremeBias)
            Assert.equal(threshold >= 0 && threshold <= 255, true)
            for (let i: int = 0; i < 16; i++) {
                const value = outMask.readInt8(i) & 0xFF
                Assert.equal(value == 0 || value == 1, true)
            }
        }

        test("removeBadFlowMasks keeps a mask whose flow points at its center") {
            // 5x5 frame, one 3x3 label-1 block centered at (2,2). On this
            // symmetric mask the diffused center field's unit gradient is
            // exactly the toward-center direction, so matching flows score 0.
            const labels: int[] = [
                0, 0, 0, 0, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 0, 0, 0, 0,
            ]
            const mask = new DirectBuffer(100)
            for (let i: int = 0; i < labels.length; i++) {
                mask.writeInt32(i * 4, labels[i])
            }
            const flowY = new DirectBuffer(100)
            const flowX = new DirectBuffer(100)
            writeTowardCenterFlows(flowY, flowX, 5, 5, 1, 1, 3)
            const removed = FrameOps.removeBadFlowMasks(mask, flowY, flowX, 5, 5, 0.4.toFloat())
            Assert.equal(removed, 0)
            for (let i: int = 0; i < labels.length; i++) {
                Assert.equal(mask.readInt32(i * 4), labels[i])
            }
        }

        test("removeBadFlowMasks zeroes a mask with zero flow") {
            // Same block, but the network predicted no flow anywhere: each
            // non-center pixel disagrees by a full unit vector and the mean
            // squared error is 8/9, far over the 0.4 threshold.
            const labels: int[] = [
                0, 0, 0, 0, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 0, 0, 0, 0,
            ]
            const mask = new DirectBuffer(100)
            for (let i: int = 0; i < labels.length; i++) {
                mask.writeInt32(i * 4, labels[i])
            }
            const flowY = new DirectBuffer(100)
            const flowX = new DirectBuffer(100)
            for (let i: int = 0; i < 25; i++) {
                flowY.writeFloat32(i * 4, 0.0.toFloat())
                flowX.writeFloat32(i * 4, 0.0.toFloat())
            }
            const removed = FrameOps.removeBadFlowMasks(mask, flowY, flowX, 5, 5, 0.4.toFloat())
            Assert.equal(removed, 1)
            for (let i: int = 0; i < labels.length; i++) {
                Assert.equal(mask.readInt32(i * 4), 0)
            }
        }

        test("removeBadFlowMasks removes only the bad mask of two") {
            // 7x5 frame: label 1 (3x3 block at (1,1)) keeps its toward-center
            // flow; label 2 (2x2 block at (5,1)) gets zero flow, scores
            // exactly 1, and is zeroed in place — leaving a hole, label 1
            // untouched.
            const labels: int[] = [
                0, 0, 0, 0, 0, 0, 0,
                0, 1, 1, 1, 0, 2, 2,
                0, 1, 1, 1, 0, 2, 2,
                0, 1, 1, 1, 0, 0, 0,
                0, 0, 0, 0, 0, 0, 0,
            ]
            const mask = new DirectBuffer(140)
            for (let i: int = 0; i < labels.length; i++) {
                mask.writeInt32(i * 4, labels[i])
            }
            const flowY = new DirectBuffer(140)
            const flowX = new DirectBuffer(140)
            writeTowardCenterFlows(flowY, flowX, 7, 5, 1, 1, 3)
            const removed = FrameOps.removeBadFlowMasks(mask, flowY, flowX, 7, 5, 0.4.toFloat())
            Assert.equal(removed, 1)
            for (let i: int = 0; i < labels.length; i++) {
                Assert.equal(mask.readInt32(i * 4), labels[i] == 2 ? 0 : labels[i])
            }
        }

        test("removeBadFlowMasks removes only above the threshold") {
            // Zero flow on the 3x3 block scores 8/9 (~0.889): the mask
            // survives a 0.9 threshold and is removed under 0.8 (strict >).
            const labels: int[] = [
                0, 0, 0, 0, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 1, 1, 1, 0,
                0, 0, 0, 0, 0,
            ]
            const mask = new DirectBuffer(100)
            for (let i: int = 0; i < labels.length; i++) {
                mask.writeInt32(i * 4, labels[i])
            }
            const flowY = new DirectBuffer(100)
            const flowX = new DirectBuffer(100)
            for (let i: int = 0; i < 25; i++) {
                flowY.writeFloat32(i * 4, 0.0.toFloat())
                flowX.writeFloat32(i * 4, 0.0.toFloat())
            }
            Assert.equal(FrameOps.removeBadFlowMasks(mask, flowY, flowX, 5, 5, 0.9.toFloat()), 0)
            for (let i: int = 0; i < labels.length; i++) {
                Assert.equal(mask.readInt32(i * 4), labels[i])
            }
            Assert.equal(FrameOps.removeBadFlowMasks(mask, flowY, flowX, 5, 5, 0.8.toFloat()), 1)
            for (let i: int = 0; i < labels.length; i++) {
                Assert.equal(mask.readInt32(i * 4), 0)
            }
        }

        test("removeBadFlowMasks ignores a mask with labels beyond its pixel count") {
            // A label id cannot exceed the pixel count; garbage input (e.g.
            // an uninitialized buffer) must leave the mask untouched instead
            // of sizing per-label vectors from an untrusted int32.
            const mask = new DirectBuffer(16)
            for (let i: int = 0; i < 4; i++) {
                mask.writeInt32(i * 4, 5)
            }
            const flowY = new DirectBuffer(16)
            const flowX = new DirectBuffer(16)
            for (let i: int = 0; i < 4; i++) {
                flowY.writeFloat32(i * 4, 0.0.toFloat())
                flowX.writeFloat32(i * 4, 0.0.toFloat())
            }
            Assert.equal(FrameOps.removeBadFlowMasks(mask, flowY, flowX, 2, 2, 0.4.toFloat()), 0)
            for (let i: int = 0; i < 4; i++) {
                Assert.equal(mask.readInt32(i * 4), 5)
            }
        }

        test("removeBadFlowMasks rejects an undersized mask buffer") {
            const mask = new DirectBuffer(4)  // one int32 pixel, frame claims 2x2
            const flowY = new DirectBuffer(16)
            const flowX = new DirectBuffer(16)
            let threw = false
            try {
                FrameOps.removeBadFlowMasks(mask, flowY, flowX, 2, 2, 0.4.toFloat())
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("removeBadFlowMasks rejects an undersized flow buffer") {
            const mask = new DirectBuffer(16)
            const flowY = new DirectBuffer(16)
            const flowX = new DirectBuffer(4)  // one float32 pixel, frame claims 2x2
            let threw = false
            try {
                FrameOps.removeBadFlowMasks(mask, flowY, flowX, 2, 2, 0.4.toFloat())
            } catch (error) {
                threw = true
            }
            Assert.equal(threw, true)
        }

        test("close releases the work buffer and the session stays usable") {
            const session = new FrameOpsSession()
            const maskValues: int[] = [1, 0, 0, 1]
            const mask = new DirectBuffer(4)
            for (let i: int = 0; i < maskValues.length; i++) {
                mask.writeInt8(i, maskValues[i])
            }
            const out = new DirectBuffer(2 * FrameOpsSession.BLOB_RECORD_BYTES)
            Assert.equal(session.connectedComponents(mask, 2, 2, 2, out), 2)
            session.close()
            session.close() // double close is safe
            // The work buffer regrows: labeling still works afterwards.
            const maskAgain = new DirectBuffer(4)
            for (let i: int = 0; i < 4; i++) {
                maskAgain.writeInt8(i, 1)
            }
            const outAgain = new DirectBuffer(FrameOpsSession.BLOB_RECORD_BYTES)
            Assert.equal(session.connectedComponents(maskAgain, 2, 2, 1, outAgain), 1)
            Assert.equal(outAgain.readInt32(8), 4) // full 2x2 blob: area 4
        }
    }
}
