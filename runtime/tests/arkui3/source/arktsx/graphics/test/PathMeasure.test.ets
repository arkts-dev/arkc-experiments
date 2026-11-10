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

import { suite, test, Assert } from '@koalaui/harness'
import { PathMeasure, Path, Rect, Point, Matrix33, PathDirection } from 'arktsx.graphics'

function width(this: Rect): float {
    return this.right - this.left
}

function height(this: Rect): float {
    return this.bottom - this.top
}

export function main(): void {
    suite('PathMeasure') {
        test('Set Path to PathMeasure') {
            let p = Path.make()
            let r = Rect.create(0, 0, 50, 100)

            p.lineTo(0, 0).addRect(r, PathDirection.CLOCKWISE, 0)

            let measure = PathMeasure.make()
            Assert.equal(measure.length, 0)

            measure.setPath(p, false)
            Assert.notEqual(measure.length, 0)
            Assert.equal(measure.length, r.width() * 2 + r.height() * 2)
        }

        test('Get RSXForm, position, tangent for specific path point') {
            let r = Rect.create(0, 0, 50, 100)
            let p = Path.make()
            p.lineTo(0, 0).addRect(r, PathDirection.CLOCKWISE, 0)

            let measure = PathMeasure.makePath(p, false, 1)

            // Check coordinates for point on top border with getPosition method
            let pos = measure.getPosition(r.width() - 1)
            if (pos) {
                Assert.equal(pos.x, r.width() - 1)
                Assert.equal(pos.y, 0)
            }

            // Check getTangent method for top border
            let tan = measure.getTangent(r.width() - 1)
            if (tan) {
                Assert.equal(tan.x, 1)
                Assert.equal(tan.y, 0)
            }

            // Check coordinates for point on bottom border
            let posBottom = measure.getPosition(r.width() + r.height() + 1)
            if (posBottom) {
                Assert.equal(posBottom.x, r.width() - 1)
                Assert.equal(posBottom.y, r.height())
            }

            // Check getTangent method for bottom border (should be -1, 0)
            let tanBottom = measure.getTangent(r.width() + r.height() + 1)
            if (tanBottom) {
                Assert.equal(tanBottom.x, -1)
                Assert.equal(tanBottom.y, 0)
            }
        }

        test('Get matrix') {
            let r = Rect.create(0, 0, 50, 100)
            let p = Path.make()
            p.lineTo(0, 0).addRect(r, PathDirection.CLOCKWISE, 0)

            let measure = PathMeasure.makePath(p, false, 1)

            // Check matrix for point on top border
            let matrix1 = measure.getMatrix(r.width() - 1, true, true)
            if (matrix1) {
                // Matrix33 array: [scaleX, skewX, transX, skewY, scaleY, transY, persp0, persp1, persp2]
                Assert.equal(matrix1.toBuffer()[2], r.width() - 1)
                Assert.equal(matrix1.toBuffer()[5], 0)
            }

            // Check matrix for point on bottom border
            let matrix2 = measure.getMatrix(r.width() + r.height() + 1, true, true)
            if (matrix2) {
                Assert.equal(matrix2.toBuffer()[2], r.width() - 1)
                Assert.equal(matrix2.toBuffer()[5], r.height())
            }
        }

        test('Contour iterating using PathMeasure') {
            // Iterating through path with two contours
            let p = Path.make()
            p.moveTo(0, 0).lineTo(10, 0).lineTo(10, 10).lineTo(0, 10).closePath()
            p.moveTo(20, 20).lineTo(40, 20).lineTo(40, 40).lineTo(20, 40).closePath()

            let measContour = PathMeasure.makePath(p, false, 1)
            Assert.equal(measContour.length, 10 * 4)
            Assert.isTrue(measContour.nextContour())
            Assert.equal(measContour.length, 20 * 4)
            Assert.isFalse(measContour.nextContour())

            // Path with just one contour (may be with loops)
            let p1 = Path.make()
            p1.moveTo(0, 0).lineTo(10, 10).lineTo(0, 0).lineTo(20, 20).lineTo(0, 0)

            measContour.setPath(p1, false)
            Assert.isFalse(measContour.nextContour())
        }

        test('Get path segment') {
            let r = Rect.create(0, 0, 50, 100)
            let p = Path.make()
            p.lineTo(0, 0).addRect(r, PathDirection.CLOCKWISE, 0)

            let meas = PathMeasure.makePath(p, false, 1)
            let pathLength = r.width() * 2 + r.height() * 2

            // Check end index
            let segment = meas.getSegment(0, pathLength + 10000, true)
            if (segment) {
                let measSegment = PathMeasure.makePath(segment, false, 1)
                Assert.equal(measSegment.length, pathLength)
            }

            // Check start index
            segment = meas.getSegment(-1000, r.width(), true)
            if (segment) {
                let measSegment = PathMeasure.makePath(segment, false, 1)
                Assert.equal(measSegment.length, r.width())
            }

            // Check start and end index
            segment = meas.getSegment(15, 55, true)
            if (segment) {
                let measSegment = PathMeasure.makePath(segment, false, 1)
                Assert.equal(measSegment.length, 55 - 15)
            }
        }

        test('Get segments from Path with several contours') {
            let p = Path.make()
            p.moveTo(0, 0).lineTo(10, 0).lineTo(10, 10).lineTo(0, 10).closePath()
            p.moveTo(20, 20).lineTo(40, 20).lineTo(40, 40).lineTo(20, 40).closePath()

            // Get segment from first contour
            let meas = PathMeasure.makePath(p, false, 1)
            let segment = meas.getSegment(0, 10000, true)

            if (segment) {
                let measSegment = PathMeasure.makePath(segment, false, 1)
                Assert.equal(measSegment.length, 10 * 4)
            }

            // Get segment from second contour
            if (meas.nextContour()) {
                segment = meas.getSegment(0, 10000, true)
                if (segment) {
                    let measSegment = PathMeasure.makePath(segment, false, 1)
                    Assert.equal(measSegment.length, 20 * 4)
                }
            }
        }

        test('Check if path is closed') {
            let p = Path.make()
            p.moveTo(0, 0).lineTo(10, 0).lineTo(10, 10)

            // Check if PathMeasure::makePath param forceClosed is working
            let meas = PathMeasure.makePath(p, true, 1)
            Assert.isTrue(meas.closed)

            meas.setPath(p, false)
            Assert.isFalse(meas.closed)

            // Check just "looped" path
            p.lineTo(0, 0)
            meas.setPath(p, false)
            Assert.isFalse(meas.closed)

            // Check initially closed path
            p.closePath()
            meas.setPath(p, false)
            Assert.isTrue(meas.closed)
        }
    }
}
