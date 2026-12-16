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

import { DiagramModel, EdgeKind, NodeShape } from "../model/diagram"
import { TextMeasurer } from "./measure"
import { ICON_GAP, LayoutOptions, PositionedDiagram, PositionedEdge, PositionedFrame, PositionedNode, iconSizeFor } from "./layout"

const ROW_GAP: float = 36
const FRAME_INSET: float = 12
const ACTIVATION_WIDTH: float = 10

export function layoutSequence(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const ids: string[] = []
    const labels: Map<string, string> = new Map<string, string>()
    const icons: Map<string, string> = new Map<string, string>()
    const iconColors: Map<string, int> = new Map<string, int>()
    for (let i = 0; i < diagram.participants.length; i++) {
        const participant = diagram.participants[i]
        ids.push(participant.id)
        labels.set(participant.id, participant.label)
        if (participant.icon !== undefined) icons.set(participant.id, participant.icon!)
        if (participant.iconColor !== undefined) iconColors.set(participant.id, participant.iconColor!)
    }
    const ensure = (id: string): void => {
        if (labels.get(id) === undefined) {
            ids.push(id)
            labels.set(id, id)
        }
    }
    for (let i = 0; i < diagram.messages.length; i++) {
        ensure(diagram.messages[i].from)
        ensure(diagram.messages[i].to)
    }

    const index: Map<string, int> = new Map<string, int>()
    const centers: float[] = []
    const widths: float[] = []
    let nextX = options.margin
    for (let i = 0; i < ids.length; i++) {
        index.set(ids[i], i)
        const size = measurer.measureLine(labels.get(ids[i])!, options.fontSize)
        let width = size.width + options.nodePaddingX * 2
        if (icons.get(ids[i]) !== undefined) width += iconSizeFor(options.fontSize) + ICON_GAP
        widths.push(width)
        centers.push(nextX + width / 2f)
        nextX += width + options.nodeGap
    }
    const totalWidth = nextX + options.margin

    let headerHeight = options.fontSize + options.nodePaddingY * 2 + 8
    for (let i = 0; i < ids.length; i++) {
        if (icons.get(ids[i]) !== undefined) {
            const iconHeight = iconSizeFor(options.fontSize) + options.nodePaddingY * 2
            if (iconHeight > headerHeight) headerHeight = iconHeight
        }
    }
    const nodes: PositionedNode[] = []
    for (let i = 0; i < ids.length; i++) {
        nodes.push({
            id: ids[i],
            centerX: centers[i],
            centerY: options.margin + headerHeight / 2f,
            width: widths[i],
            height: headerHeight,
            shape: NodeShape.Rectangle,
            label: labels.get(ids[i])!,
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
        if (icons.get(ids[i]) !== undefined) {
            nodes[nodes.length - 1].icon = icons.get(ids[i])
            nodes[nodes.length - 1].iconSize = iconSizeFor(options.fontSize)
            if (iconColors.get(ids[i]) !== undefined) nodes[nodes.length - 1].iconColor = iconColors.get(ids[i])
        }
    }

    // Y centre of message row i, shared by messages, frames and activations.
    const messageRowY = (i: int): float => options.margin + headerHeight + options.rankGap + i.toFloat() * ROW_GAP

    const edges: PositionedEdge[] = []
    for (let i = 0; i < diagram.messages.length; i++) {
        const message = diagram.messages[i]
        const fromIndex = index.get(message.from)
        const toIndex = index.get(message.to)
        if (fromIndex === undefined || toIndex === undefined) continue
        const rowY = messageRowY(i)
        const fromX = centers[fromIndex]
        const toX = centers[toIndex]
        edges.push({
            from: message.from,
            to: message.to,
            points: [{ x: fromX, y: rowY }, { x: toX, y: rowY }],
            label: message.text,
            kind: message.kind,
            labelX: (fromX + toX) / 2f,
            labelY: rowY,
        })
    }

    // Fragment frames (`loop`/`alt`/`opt`/...) span their message rows, inset
    // from the participant extents, with a label pill at the top-left corner.
    const frames: PositionedFrame[] = []
    let minCenter = centers.length > 0 ? centers[0] : options.margin
    let maxCenter = centers.length > 0 ? centers[0] : options.margin
    for (let i = 1; i < centers.length; i++) {
        if (centers[i] < minCenter) minCenter = centers[i]
        if (centers[i] > maxCenter) maxCenter = centers[i]
    }
    for (let i = 0; i < diagram.frames.length; i++) {
        const frame = diagram.frames[i]
        if (frame.endMsg < frame.startMsg) continue
        const top = messageRowY(frame.startMsg) - 18f
        const bottom = messageRowY(frame.endMsg) + 18f
        frames.push({
            x: minCenter - FRAME_INSET,
            y: top,
            width: (maxCenter - minCenter) + FRAME_INSET * 2f,
            height: bottom - top,
            label: frame.text.length > 0 ? frame.kind + " " + frame.text : frame.kind,
            kind: frame.kind,
        })
    }

    // Activation bars: a filled strip on the participant's lifeline between its
    // activation message rows.
    for (let i = 0; i < diagram.activations.length; i++) {
        const activation = diagram.activations[i]
        const participantIndex = index.get(activation.participant)
        if (participantIndex === undefined) continue
        const x = centers[participantIndex]
        const top = messageRowY(activation.startMsg) - 4f
        const bottom = messageRowY(activation.endMsg) + 8f
        nodes.push({
            id: "__activation__" + i,
            centerX: x,
            centerY: (top + bottom) / 2f,
            width: ACTIVATION_WIDTH,
            height: bottom - top,
            shape: NodeShape.Rectangle,
            label: "",
            fill: 0xFFDCE6F1.toInt(),
            stroke: 0xFFA0B4D0.toInt(),
            strokeWidth: 1,
            dashed: false,
        })
    }

    // Vertical lifelines from each participant box down past the last message.
    const lastRow = diagram.messages.length > 0 ? messageRowY(diagram.messages.length - 1) : options.margin + headerHeight + options.rankGap
    const lifelineTop = options.margin + headerHeight
    const lifelineBottom = lastRow + ROW_GAP
    for (let i = 0; i < ids.length; i++) {
        edges.push({
            from: ids[i],
            to: ids[i],
            points: [{ x: centers[i], y: lifelineTop }, { x: centers[i], y: lifelineBottom }],
            label: "",
            kind: EdgeKind.SolidLine,
            labelX: 0,
            labelY: 0,
        })
    }

    const totalHeight = lifelineBottom + options.margin
    return { width: totalWidth, height: totalHeight, nodes: nodes, edges: edges, frames: frames }
}
