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
import { Region, RegionOp, IRect, Path } from "arktsx.graphics"

export function main(): void {
    suite("Region") {
        test("Default region") {
            let region = Region.make()
            Assert.isTrue(region.isEmpty)
            Assert.isFalse(region.isRect)
            Assert.isFalse(region.isComplex)
            let bounds = region.getBounds()
            Assert.equal(bounds.left, 0)
            Assert.equal(bounds.top, 0)
            Assert.equal(bounds.right, 0)
            Assert.equal(bounds.bottom, 0)
        }

        test("Basic region") {
            let region1 = Region.make()
            let rect = new IRect(0, 0, 800, 1200)
            Assert.isTrue(region1.setRect(rect))
            Assert.isFalse(region1.isEmpty)
            Assert.isTrue(region1.isRect)
            Assert.isFalse(region1.isComplex)
            let bounds = region1.getBounds()
            Assert.equal(bounds.left, 0)
            Assert.equal(bounds.top, 0)
            Assert.equal(bounds.right, 800)
            Assert.equal(bounds.bottom, 1200)
            Assert.equal(region1.computeRegionComplexity(), 1)

            let path = Path.make()
            Assert.isTrue(region1.getBoundaryPath(path))

            let region2 = Region.make()
            Assert.isTrue(region2.setRect(new IRect(100, 100, 200, 200)))
            Assert.isTrue(region2.set(region1))
            let bounds2 = region2.getBounds()
            Assert.equal(bounds2.left, bounds.left)
            Assert.equal(bounds2.top, bounds.top)
            Assert.equal(bounds2.right, bounds.right)
            Assert.equal(bounds2.bottom, bounds.bottom)

            Assert.isFalse(region2.setEmpty())
            let emptyBounds = region2.getBounds()
            Assert.equal(emptyBounds.left, 0)
            Assert.equal(emptyBounds.top, 0)
            Assert.equal(emptyBounds.right, 0)
            Assert.equal(emptyBounds.bottom, 0)

            Assert.isTrue(region2.setRegion(region1))
            let bounds3 = region2.getBounds()
            Assert.equal(bounds3.left, rect.left)
            Assert.equal(bounds3.top, rect.top)
            Assert.equal(bounds3.right, rect.right)
            Assert.equal(bounds3.bottom, rect.bottom)
        }

        test("Complex region") {
            let region = Region.make()
            let rectBase = new IRect(50, 150, 800, 1200)
            let rectInner = new IRect(100, 100, 200, 200)
            let rectOut = new IRect(1000, 1500, 1600, 1600)
            let rectArray = [rectBase, rectInner, rectOut]
            Assert.isTrue(region.setRects(rectArray))
            Assert.isFalse(region.isEmpty)
            Assert.isTrue(region.isComplex)
            Assert.isFalse(region.isRect)
            let bounds = region.getBounds()
            Assert.equal(bounds.left, 50)
            Assert.equal(bounds.top, 100)
            Assert.equal(bounds.right, 1600)
            Assert.equal(bounds.bottom, 1600)
        }

        test("Intersects/rejects region") {
            let region1 = Region.make()
            let rect1 = new IRect(-100, -100, 200, 200)
            Assert.isTrue(region1.setRect(rect1))
            let region2 = Region.make()
            let rect2 = new IRect(150, 150, 1000, 1000)
            Assert.isTrue(region2.setRect(rect2))
            let region3 = Region.make()
            let rect3 = new IRect(2000, 2000, 2200, 2200)
            Assert.isTrue(region3.setRect(rect3))

            Assert.isTrue(region1.intersectsIRect(rect1))
            Assert.isTrue(region1.intersectsIRect(rect2))
            Assert.isFalse(region1.intersectsIRect(rect3))
            Assert.isTrue(region1.intersectsRegion(region1))
            Assert.isTrue(region1.intersectsRegion(region2))
            Assert.isFalse(region1.intersectsRegion(region3))
            Assert.isFalse(region1.quickRejectIRect(rect1))
            Assert.isFalse(region1.quickRejectIRect(rect2))
            Assert.isTrue(region1.quickRejectIRect(rect3))
            Assert.isFalse(region1.quickRejectRegion(region1))
            Assert.isFalse(region1.quickRejectRegion(region2))
            Assert.isTrue(region1.quickRejectRegion(region3))
        }

        test("Contains region") {
            let region1 = Region.make()
            let rect1 = new IRect(-100, -100, 200, 200)
            Assert.isTrue(region1.setRect(rect1))
            let region2 = Region.make()
            let rect2 = new IRect(0, 50, 100, 150)
            Assert.isTrue(region2.setRect(rect2))
            let region3 = Region.make()
            let rect3 = new IRect(150, 150, 1000, 1000)
            Assert.isTrue(region3.setRect(rect3))

            Assert.isTrue(region1.containsIPoint(100, 100))
            Assert.isFalse(region1.containsIPoint(300, 300))
            Assert.isTrue(region1.containsIRect(rect1))
            Assert.isTrue(region1.containsIRect(rect2))
            Assert.isTrue(region1.containsRegion(region1))
            Assert.isTrue(region1.containsRegion(region2))
            Assert.isFalse(region1.containsRegion(region3))
            Assert.isFalse(region1.containsIRect(rect3))
            Assert.isTrue(region1.quickContains(rect1))
            Assert.isTrue(region1.quickContains(rect2))
            Assert.isFalse(region1.quickContains(rect3))

            region2.translate(100, 100)
            Assert.isFalse(region1.containsRegion(region2))
        }

        test("Op region") {
            let region1 = Region.make()
            let rect1 = new IRect(0, 0, 200, 200)
            Assert.isTrue(region1.setRect(rect1))
            let region2 = Region.make()
            let rect2 = new IRect(150, 150, 1000, 1000)
            Assert.isTrue(region2.setRect(rect2))
            let region3 = Region.make()
            let rect3 = new IRect(200, 200, 2200, 2200)
            Assert.isTrue(region3.setRect(rect3))

            Assert.isTrue(region1.opIRect(rect2, RegionOp.INTERSECT))
            let bounds = region1.getBounds()
            Assert.equal(bounds.left, 150)
            Assert.equal(bounds.top, 150)
            Assert.equal(bounds.right, 200)
            Assert.equal(bounds.bottom, 200)
            Assert.isFalse(region1.opIRect(rect2, RegionOp.DIFFERENCE))
            Assert.isTrue(region1.setRect(rect1))

            Assert.isTrue(region1.opRegion(region2, RegionOp.UNION))
            Assert.isTrue(region1.opRegion(region3, RegionOp.REVERSE_DIFFERENCE))
            let bounds2 = region1.getBounds()
            Assert.equal(bounds2.left, rect3.left)
            Assert.equal(bounds2.top, rect3.top)
            Assert.equal(bounds2.right, rect3.right)
            Assert.equal(bounds2.bottom, rect3.bottom)
            Assert.isTrue(region1.opRegion(region2, RegionOp.REPLACE))
            let bounds3 = region1.getBounds()
            Assert.equal(bounds3.left, rect2.left)
            Assert.equal(bounds3.top, rect2.top)
            Assert.equal(bounds3.right, rect2.right)
            Assert.equal(bounds3.bottom, rect2.bottom)
            Assert.isTrue(region1.setRect(rect1))

            Assert.isTrue(region1.opRegion(region2, RegionOp.REPLACE))
            let bounds4 = region1.getBounds()
            Assert.equal(bounds4.left, rect2.left)
            Assert.equal(bounds4.top, rect2.top)
            Assert.equal(bounds4.right, rect2.right)
            Assert.equal(bounds4.bottom, rect2.bottom)
            Assert.isTrue(region1.setRect(rect1))

            Assert.isTrue(region3.opIRectRegion(rect1, region2, RegionOp.INTERSECT))
            let bounds5 = region3.getBounds()
            Assert.equal(bounds5.left, 150)
            Assert.equal(bounds5.top, 150)
            Assert.equal(bounds5.right, 200)
            Assert.equal(bounds5.bottom, 200)
            Assert.isTrue(region3.setRect(rect3))

            Assert.isTrue(region3.opRegionIRect(region1, rect2, RegionOp.INTERSECT))
            let bounds6 = region3.getBounds()
            Assert.equal(bounds6.left, 150)
            Assert.equal(bounds6.top, 150)
            Assert.equal(bounds6.right, 200)
            Assert.equal(bounds6.bottom, 200)
            Assert.isTrue(region3.setRect(rect3))

            Assert.isTrue(region3.opRegionRegion(region1, region2, RegionOp.INTERSECT))
            let bounds7 = region3.getBounds()
            Assert.equal(bounds7.left, 150)
            Assert.equal(bounds7.top, 150)
            Assert.equal(bounds7.right, 200)
            Assert.equal(bounds7.bottom, 200)
        }
    }
}
