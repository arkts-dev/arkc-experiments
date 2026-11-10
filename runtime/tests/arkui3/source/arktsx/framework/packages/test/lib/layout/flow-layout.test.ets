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
import { Layout } from "arktsx.ui"
import { FlowLayoutImpl } from "arktsx.ui"
import { Orientation } from "arktsx.ui"
import { SizePolicy } from "arktsx.ui"
import { Indents, indents } from "arktsx.ui"
import { Alignment } from "arktsx.ui"
import { createTestNode, performLayout, performLayoutWithBounds } from "./layout-test-helpers.test"

export function testFlowLayout(): void {
    suite("FlowLayout", () => {
        suite("Fixed Size Children", () => {
            test("Row with fixed size children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)
                const child3 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 450) // 100 + 150 + 200
                Assert.equal(result.containerHeight, 100) // max(50, 75, 100)

                // Children sizes
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[0].height, 50)
                Assert.equal(result.children[1].width, 150)
                Assert.equal(result.children[1].height, 75)
                Assert.equal(result.children[2].width, 200)
                Assert.equal(result.children[2].height, 100)

                // Children positions along main axis (x for Row)
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 100) // after child1
                Assert.equal(result.children[2].x, 250) // after child1 + child2
            })

            test("Column with fixed size children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)
                const child3 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 800, 1000, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 200) // max(100, 150, 200)
                Assert.equal(result.containerHeight, 225) // 50 + 75 + 100

                // Children sizes
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[0].height, 50)
                Assert.equal(result.children[1].width, 150)
                Assert.equal(result.children[1].height, 75)
                Assert.equal(result.children[2].width, 200)
                Assert.equal(result.children[2].height, 100)

                // Children positions along main axis (y for Column)
                Assert.equal(result.children[0].y, 0)
                Assert.equal(result.children[1].y, 50) // after child1
                Assert.equal(result.children[2].y, 125) // after child1 + child2
            })
        })

        suite("Gaps", () => {
            test("Row with gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 260) // 100 + 10 + 150
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Children positions along main axis (x for Row) with gaps
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
            })

            test("Column with gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 800, 1000, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 150) // max(100, 150)
                Assert.equal(result.containerHeight, 135) // 50 + 10 + 75

                // Children positions along main axis (y for Column) with gaps
                Assert.equal(result.children[0].y, 0)
                Assert.equal(result.children[1].y, 60) // 50 + 10 gap
            })
        })

        suite("Stretched Children", () => {
            test("Row with stretched children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 150, 75)
                const child3 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 800, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 800) // fills available width
                Assert.equal(result.containerHeight, 100) // max(50, 75, 100)

                // Children sizes
                Assert.equal(result.children[0].width, 100) // fixed
                Assert.equal(result.children[1].width, 350) // stretched: (800-100)/2
                Assert.equal(result.children[2].width, 350) // stretched: (800-100)/2

                // Children positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 100)
                Assert.equal(result.children[2].x, 450) // 100 + 350
            })

            test("Column with stretched children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Stretched, 150, 75)
                const child3 = createTestNode(SizePolicy.Fixed, SizePolicy.Stretched, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 200, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 200) // max(100, 150, 200)
                Assert.equal(result.containerHeight, 800) // fills available height

                // Children sizes
                Assert.equal(result.children[0].height, 50) // fixed
                Assert.equal(result.children[1].height, 375) // stretched: (800-50)/2
                Assert.equal(result.children[2].height, 375) // stretched: (800-50)/2

                // Children positions
                Assert.equal(result.children[0].y, 0)
                Assert.equal(result.children[1].y, 50)
                Assert.equal(result.children[2].y, 425) // 50 + 375
            })

            test("Mixed fixed and stretched children in Row", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartCenter, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                const child3 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 600, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 600) // fills available width
                Assert.equal(result.containerHeight, 100) // max(50, 75, 100)

                // Children sizes
                Assert.equal(result.children[0].width, 100) // fixed
                Assert.equal(result.children[1].width, 280) // stretched: (600-100-200-2*10)
                Assert.equal(result.children[2].width, 200) // fixed

                // Children positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
                Assert.equal(result.children[2].x, 400) // 110 + 280 + 10 gap
            })

            test("Stretched children with gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartCenter, 10)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)

                const result = performLayout(layout, [child1, child2], 800, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 800)

                // Each child gets (800 - 10) / 2 = 395
                Assert.equal(result.children[0].width, 395)
                Assert.equal(result.children[1].width, 395)

                // Positions with gap
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 405) // 395 + 10
            })
        })

        suite("Edge Cases", () => {
            test("Empty children list", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const result = performLayout(layout, [], 1000, 800)

                Assert.equal(result.containerWidth, 0)
                Assert.equal(result.containerHeight, 0)
                Assert.equal(result.children.length, 0)
            })

            test("Single child", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)

                const result = performLayout(layout, [child1], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                Assert.equal(result.containerWidth, 100)
                Assert.equal(result.containerHeight, 50)
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[0].y, 0)
            })

            test("Invisible children are ignored", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartCenter, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)
                child2.style.visible = false
                const child3 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 200, 100)

                const result = performLayout(layout, [child1, child2, child3], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Only visible children: 100 + 200 + 1 gap = 310
                Assert.equal(result.containerWidth, 310)
                Assert.equal(result.containerHeight, 100) // max(50, 100)

                // Only child1 and child3 should be in results
                Assert.equal(result.children.length, 3) // all children are in array
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[2].width, 200)

                // Positions: no gap between child1 and child3 (child2 is invisible)
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[2].x, 110) // 100 + 10 gap
            })
        })

        suite("Gap Calculation", () => {
            test("Gap count is calculated before measuring", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartCenter, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)
                const child3 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 100)

                const result = performLayout(layout, [child1, child2, child3], 600, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 600)

                // Fixed: 100 + 150 = 250
                // Gaps: 2 * 10 = 20
                // Remaining for stretched: 600 - 250 - 20 = 330
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[1].width, 150)
                Assert.equal(result.children[2].width, 330)

                // Positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10
                Assert.equal(result.children[2].x, 270) // 110 + 150 + 10
            })
        })

        suite("Weighted Distribution", () => {
            test("Row splits space proportionally to flowWeight", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                child1.style.flowWeight = 2
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = 1

                const result = performLayout(layout, [child1, child2], 600, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 600) // fills available width
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Weighted split of 600 by 2:1
                Assert.equal(result.children[0].width, 400)
                Assert.equal(result.children[1].width, 200)

                // Positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 400)
            })

            test("Column splits space proportionally to flowWeight", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Stretched, 100, 0)
                child1.style.flowWeight = 1
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Stretched, 150, 0)
                child2.style.flowWeight = 3

                const result = performLayout(layout, [child1, child2], 200, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 150) // max(100, 150)
                Assert.equal(result.containerHeight, 800) // fills available height

                // Weighted split of 800 by 1:3
                Assert.equal(result.children[0].height, 200)
                Assert.equal(result.children[1].height, 600)

                // Positions
                Assert.equal(result.children[0].y, 0)
                Assert.equal(result.children[1].y, 200)
            })

            test("Missing or non-positive flowWeight counts as equal share", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                // no flowWeight set — defaults to 0, counts as 1
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = -5
                const child3 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 100)
                child3.style.flowWeight = 1

                const result = performLayout(layout, [child1, child2, child3], 900, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // All effective weights are 1: equal split of 900
                Assert.equal(result.children[0].width, 300)
                Assert.equal(result.children[1].width, 300)
                Assert.equal(result.children[2].width, 300)
            })

            test("Mixed fixed and weighted stretched children with gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = 3
                const child3 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 100)
                child3.style.flowWeight = 1

                const result = performLayout(layout, [child1, child2, child3], 710, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Remaining after fixed child and 2 gaps: 710 - 100 - 20 = 590, split 3:1
                Assert.equal(result.children[1].width, 442.5)
                Assert.equal(result.children[2].width, 147.5)

                // Positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
                Assert.equal(result.children[2].x, 562.5) // 110 + 442.5 + 10 gap
            })

            test("Weighted distribution respects container padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)
                const padding = Indents.dp(20, 30, 40, 50) // start, top, end, bottom

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                child1.style.flowWeight = 1
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = 3

                const result = performLayout(layout, [child1, child2], 800, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Available for children: 800 - (20 + 40) - 10 gap = 730, split 1:3
                Assert.equal(result.children[0].width, 182.5)
                Assert.equal(result.children[1].width, 547.5)

                // Positions with padding and gap
                Assert.equal(result.children[0].x, 20) // padding.start
                Assert.equal(result.children[1].x, 212.5) // 20 + 182.5 + 10 gap
            })

            test("Fractional flowWeights", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                child1.style.flowWeight = 0.5
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = 1.5

                const result = performLayout(layout, [child1, child2], 400, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Split of 400 by 0.5:1.5 (= 1:3)
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[1].width, 300)
            })

            test("Weighted children with container gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 20)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                child1.style.flowWeight = 1
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)
                child2.style.flowWeight = 3

                const result = performLayout(layout, [child1, child2], 860, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 860) // fills available width
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Distributable after the gap: 860 - 20 = 840, split 1:3
                Assert.equal(result.children[0].width, 210)
                Assert.equal(result.children[1].width, 630)

                // Positions
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 230) // 210 + 20 gap
            })

            test("Weighted split after fixed and wrapped children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                // Interleaved order: stretched / fixed / stretched / wrapped / stretched
                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                child1.style.flowWeight = 1
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 40)
                // A bare Wrapped node measures at its padding: start 30 + end 30 = 60 wide
                const child3 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 30)
                child3.style.flowWeight = 2
                const child4 = createTestNode(SizePolicy.Wrapped, SizePolicy.Fixed, 0, 20)
                child4.style.padding = Indents.dp(30, 0, 30, 0)
                const child5 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 10)
                child5.style.flowWeight = 1

                const result = performLayout(layout, [child1, child2, child3, child4, child5], 1000, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 1000) // fills available width
                Assert.equal(result.containerHeight, 50) // max(50, 40, 30, 20, 10)

                // Remaining after fixed (100) + wrapped (60) and 4 gaps (40): 800,
                // split across weights 1:2:1
                Assert.equal(result.children[0].width, 200)
                Assert.equal(result.children[2].width, 400)
                Assert.equal(result.children[4].width, 200)

                // Fixed and wrapped children are unaffected by the weighted split
                Assert.equal(result.children[1].width, 100)
                Assert.equal(result.children[3].width, 60)

                // Positions in DOM order
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 210) // 200 + 10 gap
                Assert.equal(result.children[2].x, 320) // 210 + 100 + 10 gap
                Assert.equal(result.children[3].x, 730) // 320 + 400 + 10 gap
                Assert.equal(result.children[4].x, 800) // 730 + 60 + 10 gap
            })
        })

        suite("Cross-axis Alignment", () => {
            test("Cross-axis alignment in Row", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.Center, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 100)

                const result = performLayout(layout, [child1, child2], 1000, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 250) // 100 + 150
                Assert.equal(result.containerHeight, 100) // max(50, 100)

                // Child1 should be centered vertically: (100 - 50) / 2 = 25
                Assert.equal(result.children[0].y, 25)

                // Child2 should be at top: (100 - 100) / 2 = 0
                Assert.equal(result.children[1].y, 0)
            })

            test("Cross-axis alignment in Column", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.Center, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 100)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 150)

                const result = performLayout(layout, [child1, child2], 200, 1000, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped })

                // Container dimensions
                Assert.equal(result.containerWidth, 100) // max(50, 100)
                Assert.equal(result.containerHeight, 250) // 100 + 150

                // Child1 should be centered horizontally: (100 - 50) / 2 = 25
                Assert.equal(result.children[0].x, 25)

                // Child2 should be at left: (100 - 100) / 2 = 0
                Assert.equal(result.children[1].x, 0)
            })
        })

        suite("Padding", () => {
            test("Row with container padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)
                const padding = Indents.dp(20, 30, 40, 50) // start, top, end, bottom

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container dimensions: content (100 + 10 + 150) + padding (20 + 40) = 320
                Assert.equal(result.containerWidth, 320)
                // Content height (75) + padding (30 + 50) = 155
                Assert.equal(result.containerHeight, 155)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[0].height, 50)
                Assert.equal(result.children[1].width, 150)
                Assert.equal(result.children[1].height, 75)

                // Children positions should account for padding
                Assert.equal(result.children[0].x, 20) // padding.start
                Assert.equal(result.children[1].x, 130) // 20 + 100 + 10 gap
                // Y positions with StartTop alignment: padding.top + (contentHeight - childHeight) / 2
                // contentHeight = 75, child1.height = 50, child2.height = 75
                Assert.equal(result.children[0].y, 42.5) // 30 + (75-50)/2 = 30 + 12.5
                Assert.equal(result.children[1].y, 30) // 30 + (75-75)/2 = 30 + 0
            })

            test("Column with container padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 10)
                const padding = Indents.dp(20, 30, 40, 50) // start, top, end, bottom

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container dimensions: content width (150) + padding (20 + 40) = 210
                Assert.equal(result.containerWidth, 210)
                // Content height (50 + 10 + 75) + padding (30 + 50) = 215
                Assert.equal(result.containerHeight, 215)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 100)
                Assert.equal(result.children[0].height, 50)
                Assert.equal(result.children[1].width, 150)
                Assert.equal(result.children[1].height, 75)

                // Children positions should account for padding
                // X positions with StartTop alignment: padding.start + (contentWidth - childWidth) / 2
                // contentWidth = 150, child1.width = 100, child2.width = 150
                Assert.equal(result.children[0].x, 45) // 20 + (150-100)/2 = 20 + 25
                Assert.equal(result.children[1].x, 20) // 20 + (150-150)/2 = 20 + 0
                // Y positions with padding
                Assert.equal(result.children[0].y, 30) // padding.top
                Assert.equal(result.children[1].y, 90) // 30 + 50 + 10 gap
            })

            test("Stretched children with container padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)
                const padding = Indents.dp(20, 30, 40, 50) // start, top, end, bottom

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)

                const result = performLayout(layout, [child1, child2], 800, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container fills available width
                Assert.equal(result.containerWidth, 800)

                // Available width for children: 800 - (20 + 40) - 10 gap = 730
                // Each child gets: 730 / 2 = 365
                Assert.equal(result.children[0].width, 365)
                Assert.equal(result.children[1].width, 365)

                // Positions with padding and gap
                Assert.equal(result.children[0].x, 20) // padding.start
                Assert.equal(result.children[1].x, 395) // 20 + 365 + 10 gap
            })

            test("Row with uniform padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.Center, 0)
                const padding = indents(15) // all sides 15

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 100)

                const result = performLayout(layout, [child1, child2], 1000, 200, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container dimensions: content (100 + 150) + padding (15 + 15) = 280
                Assert.equal(result.containerWidth, 280)
                // Content height (100) + padding (15 + 15) = 130
                Assert.equal(result.containerHeight, 130)

                // Children positions with padding
                Assert.equal(result.children[0].x, 15)
                Assert.equal(result.children[1].x, 115) // 15 + 100

                // Child1 should be centered vertically within content area (130 - 15*2 = 100 content height)
                // (100 - 50) / 2 = 25, but positioned within padded area
                Assert.equal(result.children[0].y, 40) // 15 padding + (100-50)/2 = 15 + 25 = 40
                Assert.equal(result.children[1].y, 15) // padding.top (child is 100, content is 100)
            })

            test("Column with uniform padding", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.Center, 10)
                const padding = indents(20) // all sides 20

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 80, 60)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 120, 90)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container dimensions: content width (120) + padding (20 + 20) = 160
                Assert.equal(result.containerWidth, 160)
                // Content height (60 + 10 + 90) + padding (20 + 20) = 200
                Assert.equal(result.containerHeight, 200)

                // Children sizes unchanged
                Assert.equal(result.children[0].width, 80)
                Assert.equal(result.children[1].width, 120)

                // X positions: centered within content area (160 - 40 = 120 content width)
                // child1: 20 + (120-80)/2 = 20 + 20 = 40
                // child2: 20 + (120-120)/2 = 20 + 0 = 20
                Assert.equal(result.children[0].x, 40)
                Assert.equal(result.children[1].x, 20)

                // Y positions with padding
                Assert.equal(result.children[0].y, 20) // padding.top
                Assert.equal(result.children[1].y, 90) // 20 + 60 + 10 gap
            })

            test("Row with padding and zero gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)
                const padding = Indents.dp(10, 15, 10, 15)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Container: 100 + 150 + 10 + 10 = 270
                Assert.equal(result.containerWidth, 270)
                // Height: 75 + 15 + 15 = 105
                Assert.equal(result.containerHeight, 105)

                // Positions: no gaps between children
                Assert.equal(result.children[0].x, 10) // padding.start
                Assert.equal(result.children[1].x, 110) // 10 + 100
            })

            test("Column with padding and zero gaps", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)
                const padding = Indents.dp(10, 15, 10, 15)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(layout, [child1, child2], 1000, 800, { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding })

                // Width: 150 + 10 + 10 = 170
                Assert.equal(result.containerWidth, 170)
                // Height: 50 + 75 + 15 + 15 = 155
                Assert.equal(result.containerHeight, 155)

                // Positions: no gaps between children
                Assert.equal(result.children[0].y, 15) // padding.top
                Assert.equal(result.children[1].y, 65) // 15 + 50
            })
        })

        suite("Container Size Policies", () => {
            test("Wrapped container with fixed children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    1000, // Available space
                    800,
                    {
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Wrapped
                    }
                )

                // Container should wrap to content size: 100 + 10 + 150 = 260
                Assert.equal(result.containerWidth, 260)
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Children should be positioned correctly
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
            })

            test("Stretched container fills available width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    1000, // Available space
                    800,
                    {
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped
                    }
                )

                // Container should stretch to fill available width
                Assert.equal(result.containerWidth, 1000)
                Assert.equal(result.containerHeight, 75) // Wrapped height

                // Children should be positioned at start
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
            })

            test("Fully stretched container fills available space", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.Center, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    800,
                    600,
                    {
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched
                    }
                )

                // Container should fill all available space
                Assert.equal(result.containerWidth, 800)
                Assert.equal(result.containerHeight, 600)

                // Children should be centered in the stretched container
                // Content is 260 wide, container is 800, so offset is (800 - 260) / 2 = 270
                Assert.equal(result.children[0].x, 270)
                Assert.equal(result.children[1].x, 380) // 270 + 100 + 10 gap
            })

            test("Stretched container with stretched children", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    1000,
                    200,
                    {
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped
                    }
                )

                // Container fills available width
                Assert.equal(result.containerWidth, 1000)
                Assert.equal(result.containerHeight, 75) // Wrapped: max(50, 75)

                // Children share available width equally: 1000 / 2 = 500 each
                Assert.equal(result.children[0].width, 500)
                Assert.equal(result.children[1].width, 500)

                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 500)
            })

            test("Fixed container size", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    1000, // Available space (larger than fixed)
                    800,
                    {
                        widthPolicy: SizePolicy.Fixed,
                        heightPolicy: SizePolicy.Fixed,
                        width: 400,
                        height: 300
                    }
                )

                // Container should use fixed size
                Assert.equal(result.containerWidth, 400)
                Assert.equal(result.containerHeight, 300)

                // Children should be positioned within fixed container
                Assert.equal(result.children[0].x, 0)
                Assert.equal(result.children[1].x, 110) // 100 + 10 gap
            })

            test("Column with stretched container", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 75)

                const result = performLayout(
                    layout,
                    [child1, child2],
                    400,
                    1000, // Available height
                    {
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Stretched
                    }
                )

                // Container width wraps to content, height stretches
                Assert.equal(result.containerWidth, 150) // max(100, 150)
                Assert.equal(result.containerHeight, 1000) // Stretched to available

                // Children positions along main axis (y)
                Assert.equal(result.children[0].y, 0)
                Assert.equal(result.children[1].y, 60) // 50 + 10 gap
            })
        })

        suite("Minimum Size Constraints", () => {
            test("Row with content smaller than min width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 60, 75)

                // Content is 110 (50 + 60), but min width is 200
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    200, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should respect min width: max(200, 110) = 200
                Assert.equal(result.containerWidth, 200)
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 50)
                Assert.equal(result.children[1].width, 60)
            })

            test("Row with content larger than min width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 200, 75)

                // Content is 360 (150 + 10 + 200), min width is 200
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    200, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should use content size: max(200, 360) = 360
                Assert.equal(result.containerWidth, 360)
                Assert.equal(result.containerHeight, 75) // max(50, 75)
            })

            test("Column with content smaller than min height", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 40)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 150, 50)

                // Content is 90 (40 + 50), but min height is 150
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    0,   // minWidth
                    1000, // maxWidth
                    150, // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should respect min height: max(150, 90) = 150
                Assert.equal(result.containerWidth, 150) // max(100, 150)
                Assert.equal(result.containerHeight, 150)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].height, 40)
                Assert.equal(result.children[1].height, 50)
            })

            test("Column with content smaller than both min width and min height", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 30)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 60, 40)

                // Content is 80 (50 + 10 + 60) wide, 70 (30 + 10 + 40) tall
                // Min width is 100, min height is 150
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    100, // minWidth
                    1000, // maxWidth
                    150, // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should respect both min constraints
                Assert.equal(result.containerWidth, 100) // max(100, 80) = 100
                Assert.equal(result.containerHeight, 150) // max(150, 70) = 150

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 50)
                Assert.equal(result.children[0].height, 30)
                Assert.equal(result.children[1].width, 60)
                Assert.equal(result.children[1].height, 40)
            })

            test("Row respects both min and max constraints", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 60, 75)

                // Content is 120 (50 + 10 + 60)
                // Min width is 150, max width is 200
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    150, // minWidth
                    200, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should clamp to [150, 200]: max(150, min(120, 200)) = 150
                Assert.equal(result.containerWidth, 150)
                Assert.equal(result.containerHeight, 75) // max(50, 75)
            })

            test("Wrapped column reports content height beyond maxHeight", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 300)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 200)

                // Content is 500, maxHeight is 400: a Wrapped flow is
                // intrinsically sized, so its box reports the content (500) —
                // clamping down to 400 would make the box lie about the
                // content it draws and mis-position later siblings.
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    0,   // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    400, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                Assert.equal(result.containerHeight, 500)
                Assert.equal(result.children[1].y, 300) // siblings stack on true sizes
            })

            test("Wrapped column still expands to minHeight", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 100, 60)

                // Content 60, minHeight 150: the parent's minimum expands the
                // smaller content — only the max clamp is gone.
                const result = performLayoutWithBounds(
                    layout,
                    [child1],
                    0,
                    1000,
                    150,
                    1000,
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                Assert.equal(result.containerHeight, 150)
            })

            test("Row with stretched children and min width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 50)
                const child2 = createTestNode(SizePolicy.Stretched, SizePolicy.Fixed, 0, 75)

                // Min width is 300, max width is 1000
                // Stretched children will fill available space up to max width
                // Since stretched children expand to fill space, container grows to max width (1000)
                // Min width constraint is satisfied: 1000 >= 300
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    300, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container grows to max width due to stretched children
                Assert.equal(result.containerWidth, 1000)
                Assert.equal(result.containerHeight, 75) // max(50, 75)

                // Children should share the max width: (1000 - 10) / 2 = 495 each
                Assert.equal(result.children[0].width, 495)
                Assert.equal(result.children[1].width, 495)
            })

            test("Row with padding respects min width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 10)
                const padding = Indents.dp(20, 30, 40, 50)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 50)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 60, 75)

                // Content with padding: 50 + 10 + 60 + (20 + 40) = 180
                // Min width is 250
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    250, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped, padding: padding }
                )

                // Container should respect min width: max(250, 180) = 250
                Assert.equal(result.containerWidth, 250)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 50)
                Assert.equal(result.children[1].width, 60)

                // Children positions with padding
                Assert.equal(result.children[0].x, 20) // padding.start
                Assert.equal(result.children[1].x, 80) // 20 + 50 + 10 gap
            })

            test("Column cross-axis respects min width", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Vertical, Alignment.StartTop, 10)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 40)
                const child2 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 60, 50)

                // Cross-axis (width) content is 60 (max of children widths)
                // Min width is 100, so container should be max(100, 60) = 100
                // Main-axis (height) content is 40 + 10 + 50 = 100
                const result = performLayoutWithBounds(
                    layout,
                    [child1, child2],
                    100, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should respect min width on cross axis
                // Width: max(100, 60) = 100
                // Height: 40 + 10 + 50 = 100
                Assert.equal(result.containerWidth, 100)
                Assert.equal(result.containerHeight, 100)

                // Children sizes should be unchanged
                Assert.equal(result.children[0].width, 50)
                Assert.equal(result.children[1].width, 60)
            })

            test("Single child with min width larger than child", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const child1 = createTestNode(SizePolicy.Fixed, SizePolicy.Fixed, 50, 50)

                const result = performLayoutWithBounds(
                    layout,
                    [child1],
                    150, // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Container should respect min width: max(150, 50) = 150
                Assert.equal(result.containerWidth, 150)
                Assert.equal(result.containerHeight, 50)

                // Child size should be unchanged
                Assert.equal(result.children[0].width, 50)
                Assert.equal(result.children[0].height, 50)
            })

            test("Empty container defaults to zero when no min constraints", () => {
                const layout: Layout = new FlowLayoutImpl(Orientation.Horizontal, Alignment.StartTop, 0)

                const result = performLayoutWithBounds(
                    layout,
                    [],
                    0,   // minWidth
                    1000, // maxWidth
                    0,   // minHeight
                    1000, // maxHeight
                    { widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }
                )

                // Empty container with minSize=0 should have zero size
                Assert.equal(result.containerWidth, 0)
                Assert.equal(result.containerHeight, 0)
                Assert.equal(result.children.length, 0)
            })
        })
    })
}
