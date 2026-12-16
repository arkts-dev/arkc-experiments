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

// ER: entities as ClassBox nodes (name in the title band, attributes in the
// body) arranged in a grid; relationships as straight edge-to-edge lines with
// crow's-foot markers and cardinality labels at each end.
export function layoutEr(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const entities = diagram.erEntities
    if (entities.length === 0) {
        return { width: options.margin * 2 + 200, height: options.margin * 2 + 100, nodes: [], edges: [] }
    }

    const sizes: Map<string, BoxMeasure> = new Map<string, BoxMeasure>()
    let maxWidth: float = 0
    let maxHeight: float = 0
    for (let i = 0; i < entities.length; i++) {
        const entity = entities[i]
        const size = measureBox(entity.name, entity.attributes, measurer, options, entity.icon)
        sizes.set(entity.name, size)
        if (size.width > maxWidth) maxWidth = size.width
        if (size.height > maxHeight) maxHeight = size.height
    }

    const columns = Math.max(1, Math.ceil(Math.sqrt(entities.length)).toInt())
    const cellWidth = maxWidth + options.nodeGap
    const cellHeight = maxHeight + options.rankGap

    const nodes: PositionedNode[] = []
    const centers: Map<string, Pt> = new Map<string, Pt>()
    for (let i = 0; i < entities.length; i++) {
        const entity = entities[i]
        const column = i % columns
        const row = Math.floor(i / columns).toInt()
        const centerX: float = (options.margin + cellWidth / 2f + column * cellWidth).toFloat()
        const centerY: float = (options.margin + cellHeight / 2f + row.toFloat() * cellHeight).toFloat()
        const center: Pt = { x: centerX, y: centerY }
        centers.set(entity.name, center)
        nodes.push(makeBoxNode(entity.name, entity.name, entity.attributes.join("\n"), centerX, centerY, sizes.get(entity.name)!, entity.icon, iconSizeFor(options.fontSize), entity.iconColor))
    }

    const edges: PositionedEdge[] = []
    for (let i = 0; i < diagram.erRelations.length; i++) {
        const relation = diagram.erRelations[i]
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
            kind: relation.identifying ? EdgeKind.SolidLine : EdgeKind.DottedLine,
            labelX: (fromPoint.x + toPoint.x) / 2f,
            labelY: (fromPoint.y + toPoint.y) / 2f,
            startMark: relation.fromMark,
            endMark: relation.toMark,
            startLabel: relation.fromCard,
            endLabel: relation.toCard,
        })
    }

    const rows = Math.ceil(entities.length / columns).toInt()
    return {
        width: (options.margin * 2 + columns * cellWidth - options.nodeGap).toFloat(),
        height: (options.margin * 2 + rows.toFloat() * cellHeight - options.rankGap).toFloat(),
        nodes: nodes,
        edges: edges,
    }
}
