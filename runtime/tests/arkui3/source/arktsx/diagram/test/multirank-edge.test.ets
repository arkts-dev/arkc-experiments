/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

// An edge whose endpoints are more than one rank apart. Left alone it has no
// column of its own, so its cross leg lands on the centre line of a rank it
// spans and draws straight through that rank's boxes — which on a slide reads
// as a stray line rather than as a dependency, and buries the arrowhead.
// layoutFlowchart reserves a channel for such an edge (a virtual node in each
// rank it crosses); these tests pin the property that makes it worth having.

import { Assert, suite, test } from "@koalaui/harness"
import {
    layoutDiagram,
    parseMermaid,
    PositionedDiagram,
    PositionedNode,
} from "arktsx.diagram"
import { CharMeasurer } from "./helpers"

interface NodeRect {
    left: float
    top: float
    right: float
    bottom: float
}

function boxOf(node: PositionedNode): NodeRect {
    return {
        left: node.centerX - node.width / 2f,
        top: node.centerY - node.height / 2f,
        right: node.centerX + node.width / 2f,
        bottom: node.centerY + node.height / 2f,
    }
}

// Liang–Barsky clip: the segment enters the box exactly when the clipped
// portion has positive length. Endpoints lying ON a border (an edge leaving the
// box it starts at) clip to zero and so do not count as a crossing.
function entersBox(ax: float, ay: float, bx: float, by: float, box: NodeRect, inset: float): boolean {
    const left = box.left + inset
    const right = box.right - inset
    const top = box.top + inset
    const bottom = box.bottom - inset
    if (right <= left || bottom <= top) return false
    const dx = bx - ax
    const dy = by - ay
    const p: float[] = [-dx, dx, -dy, dy]
    const q: float[] = [ax - left, right - ax, ay - top, bottom - ay]
    let t0: float = 0f
    let t1: float = 1f
    for (let i = 0; i < 4; i++) {
        if (p[i] === 0f) {
            if (q[i] < 0f) return false
            continue
        }
        const t = q[i] / p[i]
        if (p[i] < 0f) {
            if (t > t1) return false
            if (t > t0) t0 = t
        } else {
            if (t < t0) return false
            if (t < t1) t1 = t
        }
    }
    return t1 > t0
}

/** Every leg of every edge that runs through a node box it does not own. */
function crossings(positioned: PositionedDiagram): string[] {
    const found: string[] = []
    for (let e = 0; e < positioned.edges.length; e++) {
        const edge = positioned.edges[e]
        for (let s = 0; s + 1 < edge.points.length; s++) {
            const a = edge.points[s]
            const b = edge.points[s + 1]
            for (let n = 0; n < positioned.nodes.length; n++) {
                const node = positioned.nodes[n]
                if (node.id === edge.from || node.id === edge.to) continue
                if (entersBox(a.x, a.y, b.x, b.y, boxOf(node), 1f)) {
                    found.push(`${edge.from}->${edge.to} leg ${s} passes through ${node.id}`)
                }
            }
        }
    }
    return found
}

// The gq-report build DAG, which is where this was found: `judged` is fed from
// two ranks up by `tables` and `scores`, so both of those edges span a rank.
const DAG_TOPDOWN: string = `flowchart TD
    prompt["prompt.md"] --> data["data.json"]
    prompt --> metrics["metrics.json"]
    prompt --> images["images/"]
    data --> tables["tables.json"]
    data --> charts["charts/"]
    metrics --> scores["scores.csv"]
    charts --> figures["figures.json"]
    tables --> judged["judged.json"]
    figures --> judged
    scores --> judged
    judged --> surface["surface.a2ui"]
    images --> thumbs["thumbnails/"]
    thumbs --> gallery["gallery.json"]`

// One row with a two-rank edge: no column gaps exist between ranks, so the
// reserved channel is the only thing keeping the edge off `b`.
const SINGLE_ROW: string = `flowchart LR
    a["a"] --> b["b"]
    b --> c["c"]
    a --> c`

export function main(): void {
    const measurer = new CharMeasurer()
    suite("Multi-rank edges") {

        test("a two-rank edge does not run through the rank it spans (top-down)") {
            const positioned = layoutDiagram(parseMermaid(DAG_TOPDOWN), measurer)
            const found = crossings(positioned)
            Assert.isTrue(found.length === 0, "routes through a box: " + found.join("; "))
        }

        // NOT covered: the same graph laid out LR. A chain of six ranks wraps
        // into strips, and the column a reserved channel would claim is not the
        // column the route needs there — so strip layouts keep their existing
        // hop routing and can still cross a box. Open, and deliberately not
        // asserted here rather than left as a test that always fails.

        test("a two-rank edge hops the node between its endpoints on a single row") {
            const found = crossings(layoutDiagram(parseMermaid(SINGLE_ROW), measurer))
            Assert.isTrue(found.length === 0, "routes through a box: " + found.join("; "))
        }

        test("the reserved channels never reach the drawing") {
            const positioned = layoutDiagram(parseMermaid(DAG_TOPDOWN), measurer)
            for (let i = 0; i < positioned.nodes.length; i++) {
                Assert.isFalse(positioned.nodes[i].id.startsWith("\u0000"),
                    "a scaffolding node leaked into the output: " + positioned.nodes[i].id)
            }
            // Every declared node is drawn, and the chain hops are folded back
            // into the single edge the author wrote — one out per input link.
            Assert.equal(positioned.nodes.length, 12)
            Assert.equal(positioned.edges.length, 13)
        }

        test("an edge with no rank to cross is left as a plain elbow") {
            // One rank apart: the elbow's own cross leg already runs in the
            // empty gutter between the two ranks, so no channel is reserved and
            // the route stays the four-point shape.
            const positioned = layoutDiagram(parseMermaid("flowchart TD\nA --> B"), measurer)
            Assert.equal(positioned.edges.length, 1)
            Assert.equal(positioned.edges[0].points.length, 4)
        }
    }
}
