/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { Rect, RRect, Point, offsetXY, offsetPoint, inflate, intersect } from "arktsx.graphics"

function flattenArray(points: Array<Point>): Float32Array {
    let array = new Float32Array(points.length * 2)
    for (let i = 0; i < points.length; i++) {
        array[i * 2] = points[i].x
        array[i * 2 + 1] = points[i].y
    }
    return array
}

function fromArray(buffer: Float32Array): Array<Point> | null {
    if (buffer.length % 2 != 0) {
        return null
    }
    let points: Array<Point> = []
    for (let i = 0; i < buffer.length / 2; i++) {
        points.push(new Point(buffer[i * 2].toFloat(), buffer[i * 2 + 1].toFloat()))
    }
    return points
}

export function main(): void {
    suite("Point") {
        test("Point array to Float32Array conversion") {
            let pointArray = [
                new Point(3, 5),
                new Point(7, 9)
            ]
            let flattened = flattenArray(pointArray)
            // @SuppressWarnings("implicit-truthiness")
            if (flattened) {
                let reconstructed = fromArray(flattened)
                // @SuppressWarnings("implicit-truthiness")
                if (reconstructed) {
                    Assert.equal(reconstructed.length, pointArray.length)
                    for (let i = 0; i < reconstructed.length; i++) {
                        Assert.equal(reconstructed[i].x, pointArray[i].x)
                        Assert.equal(reconstructed[i].y, pointArray[i].y)
                    }
                }
            }
        }
    }

    suite("Rect") {
        test("Basic rectangle") {
            let rect = Rect.create(1, 3, 5, 7)
            let offset = rect.offsetXY(1, 1)
            let remote = Rect.create(100, 100, 200, 200)
            let inter = rect.intersect(offset)

            Assert.equal(offset.left, 2)
            Assert.equal(offset.top, 4)
            Assert.equal(offset.right, 6)
            Assert.equal(offset.bottom, 8)

            Assert.equal(inter.left, 2)
            Assert.equal(inter.top, 4)
            Assert.equal(inter.right, 5)
            Assert.equal(inter.bottom, 7)

            let noInter = rect.intersect(remote)
            Assert.equal(noInter.left, 0)
            Assert.equal(noInter.top, 0)
            Assert.equal(noInter.right, 0)
            Assert.equal(noInter.bottom, 0)
        }

        test("Rectangle inflate") {
            let rect = Rect.create(1, 3, 7, 9)
            let smaller = Rect.create(2, 4, 6, 8)
            let larger = Rect.create(0, 2, 8, 10)

            let deflated = rect.inflate(-1)
            Assert.equal(deflated.left, smaller.left)
            Assert.equal(deflated.top, smaller.top)
            Assert.equal(deflated.right, smaller.right)
            Assert.equal(deflated.bottom, smaller.bottom)

            let inflated = rect.inflate(1)
            Assert.equal(inflated.left, larger.left)
            Assert.equal(inflated.top, larger.top)
            Assert.equal(inflated.right, larger.right)
            Assert.equal(inflated.bottom, larger.bottom)

            let doubleInflateDeflate = rect.inflate(1).inflate(1).inflate(-1)
            Assert.equal(doubleInflateDeflate.left, larger.left)
            Assert.equal(doubleInflateDeflate.top, larger.top)
            Assert.equal(doubleInflateDeflate.right, larger.right)
            Assert.equal(doubleInflateDeflate.bottom, larger.bottom)
        }
    }
}
