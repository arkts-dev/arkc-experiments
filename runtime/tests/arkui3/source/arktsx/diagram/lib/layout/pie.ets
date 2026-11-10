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

import { DiagramModel, NodeShape } from "../model/diagram"
import { TextMeasurer } from "./measure"
import { LayoutOptions, PositionedDiagram, PositionedNode } from "./layout"

const PIE_DIAMETER: float = 300

const SLICE_COLORS: int[] = [
    0xFF4C8BF5.toInt(),
    0xFF34A853.toInt(),
    0xFFFBBC04.toInt(),
    0xFFEA4335.toInt(),
    0xFF8E44AD.toInt(),
    0xFF00ACC1.toInt(),
    0xFFF4511E.toInt(),
    0xFF7CB342.toInt(),
]

// Pie: one wedge per slice (PieSlice shape carries start/sweep angle), a
// TextOnly label OUTSIDE each slice at its mid-angle (right-aligned when the
// slice sits on the left half, left-aligned on the right half, so labels never
// overlap the pie or each other), and an optional title. Angles are
// degrees clockwise from 3-o'clock, matching CanvasBase.drawArc.
export function layoutPie(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const slices = diagram.pieSlices
    const titleHeight: float = diagram.pieTitle.length > 0 ? 40 : 0
    if (slices.length === 0) {
        return { width: options.margin * 2 + PIE_DIAMETER, height: options.margin * 2 + titleHeight, nodes: [], edges: [] }
    }
    let total: double = 0
    for (let i = 0; i < slices.length; i++) total += slices[i].value
    if (total <= 0) total = 1

    const nodes: PositionedNode[] = []
    const centerX: float = options.margin + PIE_DIAMETER / 2f
    const centerY: float = options.margin + titleHeight + PIE_DIAMETER / 2f

    let angle: double = 0
    for (let i = 0; i < slices.length; i++) {
        const slice = slices[i]
        const sweep: float = (slice.value / total * 360.0).toFloat()
        nodes.push({
            id: "__slice__" + i,
            centerX: centerX,
            centerY: centerY,
            width: PIE_DIAMETER,
            height: PIE_DIAMETER,
            shape: NodeShape.PieSlice,
            label: "",
            fill: SLICE_COLORS[i % SLICE_COLORS.length],
            stroke: 0xFFFFFFFF.toInt(),
            strokeWidth: 1,
            dashed: false,
            startAngle: angle.toFloat(),
            sweepAngle: sweep,
        })
        const mid: double = angle + sweep / 2.0
        const radians: double = mid * Math.PI / 180.0
        const percent = Math.round(slice.value / total * 100.0).toInt()
        const text = slice.label + " (" + percent + "%)"
        // Measure the real label extent instead of a fixed 140px box — the
        // width feeds both the outside placement and the diagram bounds so
        // long labels widen the layout rather than overlap a neighbour.
        const measured = measurer.measureLine(text, options.fontSize)
        const labelW: float = measured.width.toFloat()
        const labelH: float = measured.height.toFloat()
        // Outside the rim: past the edge at mid-angle, on the slice's own
        // side of the circle. cos > 0 → right half → label's left edge at the
        // rim; cos < 0 → left half → label's right edge at the rim.
        const cos = Math.cos(radians)
        const rimX: float = (centerX + Math.cos(radians) * (PIE_DIAMETER / 2f + 8)).toFloat()
        const labelY: float = (centerY + Math.sin(radians) * (PIE_DIAMETER / 2f + 8)).toFloat()
        const labelCenterX: float = cos >= 0 ? rimX + labelW / 2f : rimX - labelW / 2f
        nodes.push({
            id: "__pielabel__" + i,
            centerX: labelCenterX,
            centerY: labelY,
            width: labelW,
            height: labelH,
            shape: NodeShape.TextOnly,
            label: text,
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
        angle += sweep
    }

    if (diagram.pieTitle.length > 0) {
        nodes.push({
            id: "__title__",
            centerX: centerX,
            centerY: options.margin + titleHeight / 2f,
            width: 400,
            height: titleHeight,
            shape: NodeShape.TextOnly,
            label: diagram.pieTitle,
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
    }

    // Bounds must include the outside labels, or the fit-to-region scale
    // would crop them. The label allowance is SYMMETRIC — max extend on the
    // wider side is reserved on both — so the pie itself stays centered in
    // the diagram (and therefore on the slide); an asymmetric allowance would
    // push the pie off-center toward the empty side.
    let maxLeftExtend: float = 0
    let maxRightExtend: float = 0
    for (let i = 0; i < nodes.length; i++) {
        const n = nodes[i]
        if (n.id.startsWith("__pielabel__")) {
            const left: float = n.centerX - n.width / 2f
            const right: float = n.centerX + n.width / 2f
            const pieLeft: float = options.margin
            const pieRight: float = options.margin + PIE_DIAMETER
            if (left < pieLeft && pieLeft - left > maxLeftExtend) maxLeftExtend = pieLeft - left
            if (right > pieRight && right - pieRight > maxRightExtend) maxRightExtend = right - pieRight
        }
    }
    const labelAllowance: float = Math.max(maxLeftExtend, maxRightExtend).toFloat()
    // Shift every node right by the allowance: the symmetric width reserves
    // `labelAllowance` on BOTH sides of the pie, so the pie (placed at
    // `margin + DIAMETER/2` in unshifted coordinates) must move right by the
    // same amount to sit at the true center of the widened diagram.
    for (let i = 0; i < nodes.length; i++) {
        nodes[i].centerX += labelAllowance
    }
    const width: float = options.margin * 2 + PIE_DIAMETER + labelAllowance * 2f
    // Labels outside the rim sit vertically where their slice is; the top and
    // bottom slices can push past the rim vertically too.
    let maxVerticalExtend: float = 0
    const pieTop: float = options.margin + titleHeight
    const pieBottom: float = pieTop + PIE_DIAMETER
    for (let i = 0; i < nodes.length; i++) {
        const n = nodes[i]
        if (n.id.startsWith("__pielabel__")) {
            const top: float = n.centerY - n.height / 2f
            const bottom: float = n.centerY + n.height / 2f
            if (top < pieTop && pieTop - top > maxVerticalExtend) maxVerticalExtend = pieTop - top
            if (bottom > pieBottom && bottom - pieBottom > maxVerticalExtend) maxVerticalExtend = bottom - pieBottom
        }
    }
    const height: float = options.margin * 2 + titleHeight + PIE_DIAMETER + maxVerticalExtend

    return {
        width: width,
        height: height,
        nodes: nodes,
        edges: [],
    }
}
