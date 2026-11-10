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
import { Path, PathSegmentIterator, PathVerb, Point } from "arktsx.graphics"
import { assertBufferEqualArray } from "./test-utils"

export function main(): void {
    suite("Path Segment Iterator") {
        test("Creating from Path") {
            let path = Path.make()

            let iter = PathSegmentIterator.make(path, false)
            let segmentInfo = iter.next()

            Assert.equal(segmentInfo.verb, PathVerb.DONE)
        }

        test("Correct verbs (as in original Path)") {
            let path = Path.make()

            path.moveTo(50, 60)
            path.quadTo(10, 20, 30, 40)
            path.closePath()
            path.lineTo(30, 30)
            path.conicTo(1, 2, 3, 4, 0.5)
            path.cubicTo(new Point(-1, -2), new Point(-3, -4), new Point(-5, -6))

            let iter = PathSegmentIterator.make(path, false)
            let segmentInfo = iter.next()

            while (segmentInfo.verb != PathVerb.DONE) {
                if (segmentInfo.verb == PathVerb.QUAD) {
                    assertPointsEquals(segmentInfo.points.point1, new Point(50, 60))
                    assertPointsEquals(segmentInfo.points.point2, new Point(10, 20))
                    assertPointsEquals(segmentInfo.points.point3, new Point(30, 40))
                }
                if (segmentInfo.verb == PathVerb.CLOSE) {
                    assertPointsEquals(segmentInfo.points.point1, new Point(50, 60))
                }
                if (segmentInfo.verb == PathVerb.CONIC) {
                    Assert.equal(segmentInfo.conicWeight, 0.5)
                    assertPointsEquals(segmentInfo.points.point1, new Point(30, 30))
                    assertPointsEquals(segmentInfo.points.point2, new Point(1, 2))
                    assertPointsEquals(segmentInfo.points.point3, new Point(3, 4))
                }
                if (segmentInfo.verb == PathVerb.CUBIC) {
                    assertPointsEquals(segmentInfo.points.point1, new Point(3, 4))
                    assertPointsEquals(segmentInfo.points.point2, new Point(-1, -2))
                    assertPointsEquals(segmentInfo.points.point3, new Point(-3, -4))
                    assertPointsEquals(segmentInfo.points.point4, new Point(-5, -6))
                }
                segmentInfo = iter.next()
            }
        }

        test("IsClosedContour") {
            let path = Path.make()

            // open contour
            path.lineTo(50, 0)
            path.lineTo(50, 50)
            let iter = PathSegmentIterator.make(path, false)
            Assert.isFalse(iter.isClosedContour())

            // closed contour
            path.closePath()
            iter = PathSegmentIterator.make(path, false)
            Assert.isTrue(iter.isClosedContour())

            // first contour - closed, second contour is still open
            path.lineTo(50, 0)
            path.lineTo(50, 50)
            iter = PathSegmentIterator.make(path, false)

            while (iter.next().verb != PathVerb.CLOSE) {}
            iter.next()
            Assert.isFalse(iter.isClosedContour())
        }

        test("isLineClose") {
            let path = Path.make()
            path.lineTo(50, 0)
            path.lineTo(50, 50)
            path.closePath()

            let iter = PathSegmentIterator.make(path, false)
            iter.next() // move [0, 0]
            let segment = iter.next() // line to [50, 0]
            Assert.isFalse(segment.isCloseLine)
            segment = iter.next() // line to [50, 50]
            Assert.isFalse(segment.isCloseLine)
            segment = iter.next() // line to [0, 0] to close the contour
            Assert.isTrue(segment.isCloseLine)
            Assert.isTrue(iter.isClosedContour())

            iter.next() // close contour
            Assert.isFalse(iter.isClosedContour()) // it is open again
        }

        test("forceClose") {
            let path = Path.make()
            path.lineTo(50, 0)
            path.lineTo(50, 50)

            let iter = PathSegmentIterator.make(path, false)
            iter.next()
            Assert.isFalse(iter.isClosedContour())

            iter = PathSegmentIterator.make(path, true)
            iter.next()
            Assert.isTrue(iter.isClosedContour())
        }
    }
}

function assertPointsEquals(actual:Point, expected:Point, message?:string) {
    Assert.equal(actual.x, expected.x, message ?? "Points are not equals")
    Assert.equal(actual.y, expected.y, message ?? "Points are not equals")
}
