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
import { Path, Rect, RRect, PathDirection, PathFillMode, Point, PathVerb, PathOp } from "arktsx.graphics"

export function main(): void {
    suite("Path") {
        test("add rect") {
            let p = Path.make()
            p.lineTo(0, 0).addRect(new Rect(0, 0, 50, 100), PathDirection.CLOCKWISE, 0)
            let r = Rect.empty()
            Assert.isTrue(p.isRect(r))
            Assert.equal(r.left, 0)
            Assert.equal(r.top, 0)
            Assert.equal(r.right, 50)
            Assert.equal(r.bottom, 100)

            p.reset()
            p.lineTo(Float.EPSILON, Float.EPSILON)
            p.addRect(new Rect(0, 0, 50, 100), PathDirection.CLOCKWISE, 0)
            Assert.isFalse(p.isRect(Rect.empty()))

            p.reset()
            p.quadTo(0, 0, 0, 0).addRect(new Rect(0, 0, 50, 100), PathDirection.CLOCKWISE, 0)
            Assert.isFalse(p.isRect(Rect.empty()))

            p.reset()
            p.conicTo(0, 0, 0, 0, 0.5)
            p.addRect(new Rect(0, 0, 50, 100), PathDirection.CLOCKWISE, 0)
            Assert.isFalse(p.isRect(Rect.empty()))

            p.reset()
            p.cubicTo(new Point(0, 0), new Point(0, 0), new Point(0, 0))
            p.addRect(new Rect(0, 0, 50, 100), PathDirection.CLOCKWISE, 0)
            Assert.isFalse(p.isRect(Rect.empty()))
        }

        test("interpolatable") {
            let p1 = Path.make()
            let p2 = Path.make()
            Assert.isTrue(p1.isInterpolatable(p2))
            Assert.isTrue(Path.equals(p1.makeLerp(p2, 0), p1))
            Assert.isTrue(Path.equals(p1.makeLerp(p2, 1), p1))

            p1.moveTo(0, 2.0).lineTo(0, 4)
            Assert.isFalse(p1.isInterpolatable(p2))

            p2.moveTo(6, 0).lineTo(8, 0)
            Assert.isTrue(p1.isInterpolatable(p2))
            Assert.isTrue(Path.equals(p1.makeLerp(p2, 0), p2))
            Assert.isTrue(Path.equals(p1.makeLerp(p2, 1), p1))

            let rb = Rect.empty()
            p1.makeLerp(p2, 0.5).getBounds(rb)
            Assert.equal(rb.left, 3)
            Assert.equal(rb.top, 1)
            Assert.equal(rb.right, 4)
            Assert.equal(rb.bottom, 2)
        }

        test("fill mode") {
            let p = Path.make()
            Assert.equal(p.fillMode, PathFillMode.WINDING)
            p.fillMode = PathFillMode.EVEN_ODD
            Assert.equal(p.fillMode, PathFillMode.EVEN_ODD)
        }

        test("empty") {
            let p = Path.make()
            Assert.isTrue(p.empty)
            Assert.equal(p.countVerbs, 0)
            Assert.equal(p.pointsCount, 0)
            Assert.equal(p.segmentMasks, 0)
            Assert.isTrue(p.convex)
            Assert.equal(p.fillMode, PathFillMode.WINDING)
        }

        test("oval") {
            let p = Path.make()
            Assert.isFalse(p.isOval(Rect.empty()))
            p.addOval(new Rect(0, 0, 10, 10), PathDirection.CLOCKWISE, 0)
            Assert.isTrue(p.isOval(Rect.empty()))
        }

        test("circle") {
            let p = Path.make()
            p.addCircle(0, 0, 10, PathDirection.CLOCKWISE)
            Assert.isFalse(p.empty)
            Assert.isTrue(p.isOval(Rect.empty()))
            Assert.isFalse(p.isRect(Rect.empty()))
            Assert.isFalse(p.isRRect(RRect.empty()))
        }

        test("arc") {
            let p = Path.make()
            p.addArc(new Rect(10, 20, 30, 20), 1, 2)
            Assert.isTrue(p.empty)
            Assert.isFalse(p.isOval(Rect.empty()))
            Assert.isFalse(p.isRect(Rect.empty()))
            Assert.isFalse(p.isRRect(RRect.empty()))
        }

        test("rrect") {
            let bounds = new Rect(10, 10, 10, 10)
            console.log("Rect:", bounds.toBuffer())
            // let r = new RRect(bounds.left, bounds.top, bounds.bottom, bounds.right) // TODO: constructor
            let r = RRect.empty().withLeft(bounds.left).withTop(bounds.top).withBottom(bounds.bottom).withRight(bounds.right)
            console.log("RRect:", r.toBuffer())
            let p = Path.make()
            p = p.addRRect(r, PathDirection.CLOCKWISE, 0)
            console.log("Path:", p)
            let rb = Rect.empty()
            p.getBounds(rb) // TODO: SIGSEGV
            console.log("Bounds:", rb.toBuffer())
            Assert.equal(rb.left, bounds.left)
            Assert.equal(rb.top, bounds.top)
            Assert.equal(rb.right, bounds.right)
            Assert.equal(rb.bottom, bounds.bottom)
        }

        test("rewind") {
            let p = Path.make()
            p.moveTo(10, 22)
            p.fillMode = PathFillMode.EVEN_ODD
            Assert.isFalse(p.empty)
            Assert.isTrue(p.countVerbs > 0)
            Assert.isTrue(p.pointsCount > 0)
            Assert.equal(p.fillMode, PathFillMode.EVEN_ODD)
            p.rewind()
            Assert.isTrue(p.empty)
            Assert.equal(p.fillMode, PathFillMode.WINDING)
            Assert.equal(p.countVerbs, 0)
            Assert.equal(p.pointsCount, 0)
        }

        test("get point") {
            let p = Path.make()
            p.moveTo(1, 1).lineTo(2, 2).closePath()
            let pt0 = p.getPoint(0)
            // @SuppressWarnings("implicit-truthiness")
            if (pt0) {
                Assert.equal(pt0.x, 1)
                Assert.equal(pt0.y, 1)
            }
            let pt1 = p.getPoint(1)
            // @SuppressWarnings("implicit-truthiness")
            if (pt1) {
                Assert.equal(pt1.x, 2)
                Assert.equal(pt1.y, 2)
            }
        }

        test("last point") {
            let p = Path.make()
            p.moveTo(1, 1).lineTo(2, 2).closePath()
            let lastPt = p.lastPoint
            // @SuppressWarnings("implicit-truthiness")
            if (lastPt) {
                Assert.equal(lastPt.x, 2)
                Assert.equal(lastPt.y, 2)
            }
        }

        test("get points") {
            let p = Path.make()
            p.moveTo(1, 1).lineTo(2, 2).closePath()
            const points = p.getPoints(2)
            Assert.isDefined(points)
            // @SuppressWarnings("implicit-truthiness")
            if (points) {
                Assert.equal(points.length, 2)
                Assert.equal(points[0].x, 1)
                Assert.equal(points[0].y, 1)
                Assert.equal(points[1].x, 2)
                Assert.equal(points[1].y, 2)
            }
        }

        test("get verbs") {
            let p = Path.make()
            p.moveTo(1, 1).lineTo(2, 2).closePath()
            const verbs = p.getVerbs(2)
            Assert.isDefined(verbs)
            // @SuppressWarnings("implicit-truthiness")
            if (verbs) {
                const verbsArray = new Uint8Array(verbs)
                Assert.equal(verbsArray.length, 2)
                Assert.equal(verbsArray[0], PathVerb.MOVE.valueOf())
                Assert.equal(verbsArray[1], PathVerb.LINE.valueOf())
            }
        }

        test("add path") {
            let p = Path.make()
            let q = Path.make()
            p.moveTo(1, 1).lineTo(2, 2).closePath()
            q.moveTo(2, 1).lineTo(2, 3)
            p.addPath(q, true)
            const verbs = p.getVerbs(6)
            Assert.isDefined(verbs)
            // @SuppressWarnings("implicit-truthiness")
            if (verbs) {
                const verbsArray = new Uint8Array(verbs)
                Assert.equal(verbsArray.length, 6)
                Assert.equal(verbsArray[0], PathVerb.MOVE.valueOf())
                Assert.equal(verbsArray[1], PathVerb.LINE.valueOf())
                Assert.equal(verbsArray[2], PathVerb.CLOSE.valueOf())
                Assert.equal(verbsArray[3], PathVerb.MOVE.valueOf())
                Assert.equal(verbsArray[4], PathVerb.LINE.valueOf())
                Assert.equal(verbsArray[5], PathVerb.LINE.valueOf())
            }
        }

        test("from svg string") {
            let rb = Rect.empty()
            // Empty/invalid path strings parse to undefined (SkParsePath returns null).
            Assert.isTrue(Path.makeFromSVGString("") === undefined, "empty svg string returns undefined")

            const p = Path.makeFromSVGString("M0,0L10,10")
            Assert.isTrue(p !== undefined, "valid svg path parses")
            if (p !== undefined) {
                p.getBounds(rb)
                Assert.equal(rb.left, 0)
                Assert.equal(rb.top, 0)
                Assert.equal(rb.right, 10)
                Assert.equal(rb.bottom, 10)
            }
        }

        test("id generation") {
            let p1 = Path.make()
            let p2 = Path.make()
            Assert.equal(p1.generationId, p2.generationId)

            p1.moveTo(1, 1)
            let id1 = p1.generationId
            Assert.notEqual(id1, p2.generationId)

            p1.reset()
            Assert.equal(p1.generationId, p2.generationId)

            p2.moveTo(2, 2)
            let id2 = p2.generationId
            Assert.notEqual(id1, id2)

            id1 = p1.generationId
            p1.swap(p2)
            Assert.isTrue(p1.generationId == id2 && p2.generationId == id1)
        }

        test("is last contour closed") {
            let p = Path.make()
            Assert.isFalse(p.lastContourClosed)
            p.moveTo(0, 0)
            Assert.isFalse(p.lastContourClosed)
            p.closePath()
            Assert.isTrue(p.lastContourClosed)
        }

        test("finite") {
            let p = Path.make()
            Assert.isTrue(p.finite)
            p.lineTo(Float.POSITIVE_INFINITY, 0)
            Assert.isFalse(p.finite)
        }

        test("is line") {
            let p = Path.make()
            // Assert.isFalse(p.maybeGetAsLine()) // TODO: optional
            p.lineTo(4, 4)
            let points: Point[] = []
            Assert.isTrue(p.maybeGetAsLine(points))
            // @SuppressWarnings("implicit-truthiness")
            if (points && points.length >= 2) {
                Assert.equal(points[0].x, 0)
                Assert.equal(points[0].y, 0)
                Assert.equal(points[1].x, 4)
                Assert.equal(points[1].y, 4)
            }
        }

        test("conservatively contains rect") {
            let p = Path.make()
            p.addRect(new Rect(10, 20, 54, 120), PathDirection.CLOCKWISE, 0)
            Assert.isTrue(p.conservativelyContainsRect(new Rect(10, 40, 54, 80)))
            Assert.isTrue(p.conservativelyContainsRect(new Rect(25, 20, 39, 120)))
        }

        test("serialize") {
            let pmain = Path.make()
            pmain.rMoveTo(1, 1)

            const data = pmain.serializeToBytes()
            // @SuppressWarnings("implicit-truthiness")
            Assert.isDefined(data && data.byteLength > 0)
            let pcopy = Path.makeFromBytes(data)
            Assert.isTrue(Path.equals(pmain, pcopy))
        }

        test("makeCombining with PathOp") {
            let p1 = Path.make()
            p1.addRect(new Rect(0, 0, 20, 20), PathDirection.CLOCKWISE, 0)
            let p2 = Path.make()
            p2.addRect(new Rect(10, 10, 30, 30), PathDirection.CLOCKWISE, 0)

            let union = Path.makeCombining(p1, p2, PathOp.UNION)
            Assert.isDefined(union)
            Assert.isFalse(union.empty)

            let intersect = Path.makeCombining(p1, p2, PathOp.INTERSECT)
            Assert.isDefined(intersect)
            Assert.isFalse(intersect.empty)

            let diff = Path.makeCombining(p1, p2, PathOp.DIFFERENCE)
            Assert.isDefined(diff)
            Assert.isFalse(diff.empty)
        }

        test("makeLerp") {
            let p1 = Path.make()
            p1.moveTo(0, 0).lineTo(10, 10)
            let p2 = Path.make()
            p2.moveTo(5, 5).lineTo(15, 15)

            let mid = p1.makeLerp(p2, 0.5)
            Assert.isDefined(mid)
        }

        test("serializeToBytes and makeFromBytes roundtrip") {
            let p = Path.make()
            p.moveTo(1, 2).lineTo(3, 4).cubicTo(new Point(5, 6), new Point(7, 8), new Point(9, 10))

            const data = p.serializeToBytes()
            Assert.isDefined(data)
            Assert.isTrue(data.byteLength > 0)

            let restored = Path.makeFromBytes(data)
            Assert.isTrue(Path.equals(p, restored))
        }
    }
}
