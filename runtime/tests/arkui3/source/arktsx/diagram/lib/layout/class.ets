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

import { DiagramModel, EdgeKind } from "../model/diagram"
import { TextMeasurer } from "./measure"
import { LayoutOptions, PositionedDiagram, PositionedEdge, PositionedNode, Pt, iconSizeFor } from "./layout"
import { anchor, BoxMeasure, makeBoxNode, measureBox } from "./box"

// Class: classes as ClassBox nodes (name in the title band, members then
// methods in the body) arranged in a grid; relationships as straight
// edge-to-edge lines with the relationship marker at the appropriate end.
export function layoutClass(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const classes = diagram.classes
    if (classes.length === 0) {
        return { width: options.margin * 2 + 200, height: options.margin * 2 + 100, nodes: [], edges: [] }
    }

    const sizes: Map<string, BoxMeasure> = new Map<string, BoxMeasure>()
    let maxWidth: float = 0
    let maxHeight: float = 0
    for (let i = 0; i < classes.length; i++) {
        const spec = classes[i]
        const bodyLines = spec.members.concat(spec.methods)
        const size = measureBox(spec.name, bodyLines, measurer, options, spec.icon)
        sizes.set(spec.name, size)
        if (size.width > maxWidth) maxWidth = size.width
        if (size.height > maxHeight) maxHeight = size.height
    }

    const columns = Math.max(1, Math.ceil(Math.sqrt(classes.length)).toInt())
    const cellWidth = maxWidth + options.nodeGap
    const cellHeight = maxHeight + options.rankGap

    const nodes: PositionedNode[] = []
    const centers: Map<string, Pt> = new Map<string, Pt>()
    for (let i = 0; i < classes.length; i++) {
        const spec = classes[i]
        const column = i % columns
        const row = Math.floor(i / columns).toInt()
        const centerX: float = (options.margin + cellWidth / 2f + column * cellWidth).toFloat()
        const centerY: float = (options.margin + cellHeight / 2f + row.toFloat() * cellHeight).toFloat()
        const center: Pt = { x: centerX, y: centerY }
        centers.set(spec.name, center)
        const bodyText = spec.members.concat(spec.methods).join("\n")
        nodes.push(makeBoxNode(spec.name, spec.name, bodyText, centerX, centerY, sizes.get(spec.name)!, spec.icon, iconSizeFor(options.fontSize), spec.iconColor))
    }

    const edges: PositionedEdge[] = []
    for (let i = 0; i < diagram.classRelations.length; i++) {
        const relation = diagram.classRelations[i]
        const fromCenter = centers.get(relation.from)
        const toCenter = centers.get(relation.to)
        if (fromCenter === undefined || toCenter === undefined) continue
        const fromPoint = anchor(fromCenter, sizes.get(relation.from)!, toCenter)
        const toPoint = anchor(toCenter, sizes.get(relation.to)!, fromCenter)
        edges.push({
            from: relation.from,
            to: relation.to,
            points: [fromPoint, toPoint],
            label: relation.label,
            kind: relation.dashed ? EdgeKind.DottedLine : EdgeKind.SolidLine,
            labelX: (fromPoint.x + toPoint.x) / 2f,
            labelY: (fromPoint.y + toPoint.y) / 2f,
            startMark: relation.fromMark,
            endMark: relation.toMark,
        })
    }

    const rows = Math.ceil(classes.length / columns).toInt()
    return {
        width: (options.margin * 2 + columns * cellWidth - options.nodeGap).toFloat(),
        height: (options.margin * 2 + rows.toFloat() * cellHeight - options.rankGap).toFloat(),
        nodes: nodes,
        edges: edges,
    }
}
