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

import { Assert, test } from "@koalaui/harness"
import {
    defaultLayoutOptions,
    EndMarker,
    layoutDiagram,
    NodeShape,
    parseMermaid,
    PositionedDiagram,
    PositionedNode,
} from "arktsx.diagram"
import { SvgIcons } from "arktsx.ui"
import { centerOf, CharMeasurer } from "./helpers"

export function main(): void {
    const measurer = new CharMeasurer()

    test("LR ranks run left-to-right", () => {
        const model = parseMermaid("flowchart LR\nA --> B --> C")
        const positioned = layoutDiagram(model, measurer)
        Assert.equal(positioned.nodes.length, 3)
        const centerA = centerOf(positioned, "A")
        const centerB = centerOf(positioned, "B")
        const centerC = centerOf(positioned, "C")
        if (centerA !== undefined && centerB !== undefined && centerC !== undefined) {
            Assert.isTrue(centerA.x < centerB.x)
            Assert.isTrue(centerB.x < centerC.x)
        } else {
            Assert.fail("missing node centers")
        }
        Assert.isTrue(positioned.width > 0)
        Assert.isTrue(positioned.height > 0)
    })

    test("long LR chains wrap into strips with no overlapping boxes", () => {
        const model = parseMermaid("flowchart LR\nA --> B --> C --> D --> E --> F --> G --> H")
        const options = defaultLayoutOptions()
        options.targetAspect = 2.2f
        const positioned = layoutDiagram(model, measurer, options)
        Assert.equal(positioned.nodes.length, 8)
        // More than one row of distinct centers: the chain wrapped.
        const rows: float[] = []
        for (let i = 0; i < positioned.nodes.length; i++) {
            const y = positioned.nodes[i].centerY
            let found = false
            for (let j = 0; j < rows.length; j++) {
                if (Math.abs(rows[j] - y).toDouble() < 0.5) found = true
            }
            if (!found) rows.push(y)
        }
        Assert.isTrue(rows.length > 1)
        // No two node boxes intersect anywhere in the layout.
        for (let i = 0; i < positioned.nodes.length; i++) {
            for (let j = i + 1; j < positioned.nodes.length; j++) {
                const a = positioned.nodes[i]
                const b = positioned.nodes[j]
                const overlapX = Math.abs(a.centerX - b.centerX).toDouble() < (a.width + b.width) / 2f.toDouble() - 0.5f
                const overlapY = Math.abs(a.centerY - b.centerY).toDouble() < (a.height + b.height) / 2f.toDouble() - 0.5f
                Assert.isFalse(overlapX && overlapY)
            }
        }
        // Reading order is preserved: strip rows advance downward and each
        // row's nodes run left to right.
        rows.sort((p: float, q: float): int => p < q ? -1 : (p > q ? 1 : 0))
        const row0 = nodesAtRow(positioned, rows[0])
        const rowLast = nodesAtRow(positioned, rows[rows.length - 1])
        Assert.isTrue(row0.length > 0 && rowLast.length > 0)
        Assert.isTrue(row0[0].centerY < rowLast[0].centerY)
        Assert.isTrue(row0[0].centerX < row0[row0.length - 1].centerX)
        // Adjacent strips keep the rank gap between their boxes — boxes
        // merely touching (zero gap) is the regression this guards.
        for (let r = 1; r < rows.length; r++) {
            const above = nodesAtRow(positioned, rows[r - 1])
            const below = nodesAtRow(positioned, rows[r])
            let minBelowTop: float = Infinity.toFloat()
            let maxAboveBottom: float = -Infinity.toFloat()
            for (let i = 0; i < above.length; i++) {
                const bottom = above[i].centerY + above[i].height / 2f
                if (bottom > maxAboveBottom) maxAboveBottom = bottom
            }
            for (let i = 0; i < below.length; i++) {
                const top = below[i].centerY - below[i].height / 2f
                if (top < minBelowTop) minBelowTop = top
            }
            Assert.isTrue(minBelowTop - maxAboveBottom >= options.rankGap - 1f)
        }
    })

    test("TD ranks run top-to-bottom", () => {
        const model = parseMermaid("flowchart TD\nA --> B")
        const positioned = layoutDiagram(model, measurer)
        const centerA = centerOf(positioned, "A")
        const centerB = centerOf(positioned, "B")
        if (centerA !== undefined && centerB !== undefined) {
            Assert.isTrue(centerA.y < centerB.y)
        } else {
            Assert.fail("missing node centers")
        }
    })

    test("all nodes stay within bounds", () => {
        const model = parseMermaid("flowchart LR\nA --> B\nA --> C\nB --> D\nC --> D")
        const positioned = layoutDiagram(model, measurer)
        for (let i = 0; i < positioned.nodes.length; i++) {
            const node = positioned.nodes[i]
            Assert.isTrue(node.centerX - node.width / 2f >= -0.5f)
            Assert.isTrue(node.centerX + node.width / 2f <= positioned.width + 0.5f)
            Assert.isTrue(node.centerY - node.height / 2f >= -0.5f)
            Assert.isTrue(node.centerY + node.height / 2f <= positioned.height + 0.5f)
        }
    })

    test("edges reference known nodes", () => {
        const model = parseMermaid("flowchart LR\nA --> B\nB --> C")
        const positioned = layoutDiagram(model, measurer)
        const ids: string[] = []
        for (let i = 0; i < positioned.nodes.length; i++) ids.push(positioned.nodes[i].id)
        for (let i = 0; i < positioned.edges.length; i++) {
            Assert.isTrue(ids.indexOf(positioned.edges[i].from) >= 0)
            Assert.isTrue(ids.indexOf(positioned.edges[i].to) >= 0)
            Assert.isTrue(positioned.edges[i].points.length >= 2)
        }
    })

    test("nodes do not overlap", () => {
        const model = parseMermaid("flowchart LR\nA --> B\nA --> C\nB --> D\nC --> D\nD --> E")
        const positioned = layoutDiagram(model, measurer)
        for (let i = 0; i < positioned.nodes.length; i++) {
            for (let j = i + 1; j < positioned.nodes.length; j++) {
                const first = positioned.nodes[i]
                const second = positioned.nodes[j]
                const overlapX = first.centerX - first.width / 2f < second.centerX + second.width / 2f
                    && second.centerX - second.width / 2f < first.centerX + first.width / 2f
                const overlapY = first.centerY - first.height / 2f < second.centerY + second.height / 2f
                    && second.centerY - second.height / 2f < first.centerY + first.height / 2f
                Assert.isFalse(overlapX && overlapY)
            }
        }
    })

    test("pie lays out slices with sweep angles", () => {
        const model = parseMermaid("pie\n\"A\" : 1\n\"B\" : 1")
        const positioned = layoutDiagram(model, measurer)
        Assert.isTrue(positioned.width > 0)
        Assert.isTrue(positioned.height > 0)
        let slices = 0
        for (let i = 0; i < positioned.nodes.length; i++) {
            if (positioned.nodes[i].shape === NodeShape.PieSlice) slices++
        }
        Assert.equal(slices, 2)
    })

    test("er and class layouts produce boxes and markers", () => {
        const erModel = parseMermaid("erDiagram\nA {\nint x\n}\nB {\nint y\n}\nA ||--o{ B : r")
        const erPos = layoutDiagram(erModel, measurer)
        Assert.isTrue(erPos.width > 0)
        Assert.isTrue(erPos.height > 0)
        Assert.equal(erPos.nodes.length, 2)
        Assert.equal(erPos.edges.length, 1)
        Assert.equal(erPos.edges[0].startMark, EndMarker.One)
        Assert.equal(erPos.edges[0].endMark, EndMarker.Many)

        const classModel = parseMermaid("classDiagram\nclass A {\n+x()\n}\nclass B {\n+y()\n}\nA <|-- B")
        const classPos = layoutDiagram(classModel, measurer)
        Assert.isTrue(classPos.width > 0)
        Assert.isTrue(classPos.height > 0)
        Assert.equal(classPos.edges.length, 1)
        Assert.equal(classPos.edges[0].startMark, EndMarker.HollowTriangle)
    })

    test("sequence frames produce frame regions", () => {
        const model = parseMermaid("sequenceDiagram\nparticipant A\nparticipant B\nA->>B: go\nloop retry\nB->>B: try\nend")
        const positioned = layoutDiagram(model, measurer)
        Assert.isTrue(positioned.width > 0)
        const frames = positioned.frames
        if (frames !== undefined) {
            Assert.equal(frames.length, 1)
            Assert.equal(frames[0].kind, "loop")
        } else {
            Assert.fail("frames missing")
        }
    })

    test("a node with an icon budgets extra width and carries the icon through", () => {
        const plain = parseMermaid("flowchart LR\nA[Label]")
        const iconic = parseMermaid("flowchart LR\nA[Label]\nicon A Lock")
        const colored = parseMermaid("flowchart LR\nA[Label]\nicon A Lock #2166D1")
        const plainPos = layoutDiagram(plain, measurer)
        const iconicPos = layoutDiagram(iconic, measurer)
        const coloredPos = layoutDiagram(colored, measurer)
        const plainNode = positionedNodeOf(plainPos, "A")
        const iconicNode = positionedNodeOf(iconicPos, "A")
        const coloredNode = positionedNodeOf(coloredPos, "A")
        if (plainNode !== undefined && iconicNode !== undefined && coloredNode !== undefined) {
            Assert.isTrue(iconicNode.width > plainNode.width)
            Assert.equal(iconicNode.icon, SvgIcons.Lock.valueOf())
            Assert.isTrue(iconicNode.iconSize !== undefined && iconicNode.iconSize! > 0)
            Assert.equal(iconicNode.iconColor, undefined)
            if (coloredNode.iconColor !== undefined) {
                Assert.isTrue(coloredNode.iconColor! == 0xFF2166D1.toInt())
            } else {
                Assert.fail("iconColor missing from layout")
            }
        } else {
            Assert.fail("node A missing from layout")
        }
    })

    test("class and er boxes with icons reserve title-band width", () => {
        const classModel = parseMermaid("classDiagram\nclass A {\n+x()\n}\nicon A Lock")
        const classPos = layoutDiagram(classModel, measurer)
        const classNode = positionedNodeOf(classPos, "A")
        if (classNode !== undefined) {
            Assert.equal(classNode.icon, SvgIcons.Lock.valueOf())
            Assert.isTrue(classNode.width > 0)
        } else {
            Assert.fail("class node A missing")
        }

        const erModel = parseMermaid("erDiagram\nA {\nint x\n}\nicon A Lock")
        const erPos = layoutDiagram(erModel, measurer)
        const erNode = positionedNodeOf(erPos, "A")
        if (erNode !== undefined) {
            Assert.equal(erNode.icon, SvgIcons.Lock.valueOf())
            Assert.isTrue(erNode.width > 0)
        } else {
            Assert.fail("er node A missing")
        }
    })
}

function positionedNodeOf(positioned: PositionedDiagram, id: string): PositionedNode | undefined {
    for (let i = 0; i < positioned.nodes.length; i++) {
        if (positioned.nodes[i].id === id) return positioned.nodes[i]
    }
    return undefined
}

function nodesAtRow(positioned: PositionedDiagram, y: float): PositionedNode[] {
    const result: PositionedNode[] = []
    for (let i = 0; i < positioned.nodes.length; i++) {
        if (Math.abs(positioned.nodes[i].centerY - y).toDouble() < 0.5) result.push(positioned.nodes[i])
    }
    result.sort((a: PositionedNode, b: PositionedNode): int => a.centerX < b.centerX ? -1 : 1)
    return result
}
