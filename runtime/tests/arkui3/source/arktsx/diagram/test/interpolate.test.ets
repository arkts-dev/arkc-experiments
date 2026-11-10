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
import { Easing } from "arkui.incremental.runtime"
import {
    EdgeKind,
    interpolateDiagrams,
    NodeShape,
    PositionedDiagram,
    PositionedEdge,
    PositionedNode,
    Pt,
    revealDiagram,
    revealTotalMs,
    resolveRevealTiming,
    trimPolyline,
} from "arktsx.diagram"

function makeNode(id: string, centerX: float, centerY: float, width: float, height: float): PositionedNode {
    return {
        id: id,
        centerX: centerX,
        centerY: centerY,
        width: width,
        height: height,
        shape: NodeShape.Rectangle,
        label: id,
        fill: 0,
        stroke: 0,
        strokeWidth: 1f,
        dashed: false,
    }
}

function makeEdge(from: string, to: string, points: Pt[]): PositionedEdge {
    return {
        from: from,
        to: to,
        points: points,
        label: "",
        kind: EdgeKind.SolidArrow,
        labelX: 0f,
        labelY: 0f,
    }
}

function makeDiagram(nodes: PositionedNode[], edges: PositionedEdge[]): PositionedDiagram {
    let width: float = 0f
    let height: float = 0f
    for (let i = 0; i < nodes.length; i++) {
        width = Math.max(width, nodes[i].centerX + nodes[i].width / 2f).toFloat()
        height = Math.max(height, nodes[i].centerY + nodes[i].height / 2f).toFloat()
    }
    return { width: width, height: height, nodes: nodes, edges: edges }
}

function nodeById(positioned: PositionedDiagram, id: string): PositionedNode | undefined {
    for (let i = 0; i < positioned.nodes.length; i++) {
        if (positioned.nodes[i].id === id) return positioned.nodes[i]
    }
    return undefined
}

export function main(): void {
    suite("Diagram animation") {

        test("trimPolyline cuts a horizontal segment at its midpoint") {
            const trimmed = trimPolyline([{ x: 0f, y: 0f }, { x: 10f, y: 0f }], 0.5f)
            Assert.equal(trimmed.length, 2)
            Assert.isTrue(Math.abs(trimmed[1].x - 5f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(trimmed[1].y).toDouble() < 0.001)
        }

        test("trimPolyline keeps elbow vertices before the cut point") {
            const points: Pt[] = [
                { x: 0f, y: 0f },
                { x: 10f, y: 0f },
                { x: 10f, y: 10f },
            ]
            const trimmed = trimPolyline(points, 1f / 4f)
            // Total length 20; a quarter is 5 — inside the first segment.
            Assert.equal(trimmed.length, 2)
            Assert.isTrue(Math.abs(trimmed[1].x - 5f).toDouble() < 0.001)
            // Three quarters (15) is inside the second segment after the elbow.
            const later = trimPolyline(points, 0.75f)
            Assert.equal(later.length, 3)
            Assert.isTrue(Math.abs(later[2].y - 5f).toDouble() < 0.001)
        }

        test("matched nodes lerp center and size at the blend midpoint") {
            const from = makeDiagram([makeNode("A", 0f, 0f, 10f, 10f)], [])
            const to = makeDiagram([makeNode("A", 20f, 10f, 20f, 20f)], [])
            const interp = interpolateDiagrams(from, to, 0.5)
            const node = nodeById(interp.positioned, "A")
            if (node === undefined) {
                Assert.fail("node A missing from interpolation")
                return
            }
            Assert.isTrue(Math.abs(node!.centerX - 10f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(node!.centerY - 5f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(node!.width - 15f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(node!.height - 15f).toDouble() < 0.001)
            Assert.isFalse(interp.progress.nodeProgress.has("A"))
        }

        test("entering and exiting nodes ride the progress table") {
            const from = makeDiagram([makeNode("old", 0f, 0f, 10f, 10f)], [])
            const to = makeDiagram([makeNode("new", 100f, 0f, 12f, 12f)], [])
            const interp = interpolateDiagrams(from, to, 0.25)
            const entering = nodeById(interp.positioned, "new")
            if (entering === undefined) {
                Assert.fail("entering node missing")
                return
            }
            // Entering node sits at its target geometry, scaled by progress.
            Assert.isTrue(Math.abs(entering!.centerX - 100f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(interp.progress.nodeProgress.get("new")! - 0.25f).toDouble() < 0.001)
            const exiting = nodeById(interp.positioned, "old")
            if (exiting === undefined) {
                Assert.fail("exiting node missing")
                return
            }
            Assert.isTrue(Math.abs(exiting!.centerX).toDouble() < 0.001)
            Assert.isTrue(Math.abs(interp.progress.nodeProgress.get("old")! - 0.75f).toDouble() < 0.001)
        }

        test("matched edges morph by resampling both routes to a common count") {
            // Both routes are 20 long, so the half-fraction sample sits at the
            // elbow of the L-route and the midpoint of the straight route.
            const from = makeDiagram([], [
                makeEdge("A", "B", [{ x: 0f, y: 0f }, { x: 20f, y: 0f }]),
            ])
            const to = makeDiagram([], [
                makeEdge("A", "B", [{ x: 0f, y: 0f }, { x: 10f, y: 0f }, { x: 10f, y: 10f }]),
            ])
            const half = interpolateDiagrams(from, to, 0.5)
            Assert.equal(half.positioned.edges.length, 1)
            Assert.equal(half.positioned.edges[0].points.length, 3)
            // At the midpoint the route is halfway between the two shapes:
            // both half-length samples are (10, 0), so is their blend.
            const mid = half.positioned.edges[0].points[1]
            Assert.isTrue(Math.abs(mid.x - 10f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(mid.y).toDouble() < 0.001)
            Assert.isFalse(half.progress.edgeProgress.has(0))
            // At blend 1 the morph lands exactly on the target route.
            const done = interpolateDiagrams(from, to, 1.0)
            const end = done.positioned.edges[0].points[2]
            Assert.isTrue(Math.abs(end.x - 10f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(end.y - 10f).toDouble() < 0.001)
        }

        test("entering and exiting edges wipe via the progress table") {
            const from = makeDiagram([], [makeEdge("A", "B", [{ x: 0f, y: 0f }, { x: 8f, y: 0f }])])
            const to = makeDiagram([], [makeEdge("B", "C", [{ x: 0f, y: 0f }, { x: 4f, y: 0f }])])
            const interp = interpolateDiagrams(from, to, 0.5)
            Assert.equal(interp.positioned.edges.length, 2)
            // Target edge first (index 0), exiting edge appended after it.
            Assert.isTrue(Math.abs(interp.progress.edgeProgress.get(0)! - 0.5f).toDouble() < 0.001)
            Assert.isTrue(Math.abs(interp.progress.edgeProgress.get(1)! - 0.5f).toDouble() < 0.001)
        }

        test("reveal staggers nodes then edges in declaration order") {
            const nodes: PositionedNode[] = [
                makeNode("A", 0f, 0f, 10f, 10f),
                makeNode("B", 30f, 0f, 10f, 10f),
            ]
            const edges: PositionedEdge[] = [
                makeEdge("A", "B", [{ x: 5f, y: 0f }, { x: 25f, y: 0f }]),
            ]
            const target = makeDiagram(nodes, edges)
            const timing = resolveRevealTiming({ duration: 100, stagger: 50, edgeStagger: 25 })
            const start = revealDiagram(target, 0.0, timing)
            Assert.isTrue(Math.abs(start.progress.nodeProgress.get("A")!).toDouble() < 0.001)
            Assert.isTrue(Math.abs(start.progress.nodeProgress.get("B")!).toDouble() < 0.001)
            Assert.isTrue(Math.abs(start.progress.edgeProgress.get(0)!).toDouble() < 0.001)
            // Nodes finish at (n-1)*stagger + duration = 150ms.
            const nodesDone = revealDiagram(target, 150.0, timing)
            Assert.isTrue(Math.abs(nodesDone.progress.nodeProgress.get("B")! - 1f).toDouble() < 0.001)
            // The edge window only opens after the node wave.
            Assert.isTrue(nodesDone.progress.edgeProgress.get(0)! < 1f)
            const allDone = revealDiagram(target, 10000.0, timing)
            Assert.isTrue(Math.abs(allDone.progress.edgeProgress.get(0)! - 1f).toDouble() < 0.001)
            // Total = node wave 150 + edge wave (0*25 + 100) = 250ms.
            Assert.isTrue(Math.abs(revealTotalMs(target, timing) - 250.0).toDouble() < 0.001)
        }

        test("reveal is pure in elapsed time and reproducible") {
            const target = makeDiagram([makeNode("A", 0f, 0f, 10f, 10f)], [])
            const timing = resolveRevealTiming({ duration: 100, stagger: 0, easing: Easing.Linear })
            const first = revealDiagram(target, 50.0, timing)
            const second = revealDiagram(target, 50.0, timing)
            Assert.isTrue(Math.abs(first.progress.nodeProgress.get("A")! - 0.5f).toDouble() < 0.001)
            Assert.equal(first.progress.nodeProgress.get("A")!, second.progress.nodeProgress.get("A")!)
        }
    }
}
