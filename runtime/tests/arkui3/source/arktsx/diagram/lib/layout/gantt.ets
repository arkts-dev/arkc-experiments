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
import { LayoutOptions, PositionedDiagram, PositionedEdge, PositionedNode } from "./layout"

const LABEL_COLUMN_WIDTH: float = 220
const CHART_WIDTH: float = 700
const ROW_HEIGHT: float = 26

// One bar color per section, cycling — each phase of the plan gets its own hue.
const SECTION_BAR_COLORS: int[] = [
    0xFF4C8BF5.toInt(), // blue
    0xFF34A853.toInt(), // green
    0xFFFBBC04.toInt(), // amber
    0xFFEA4335.toInt(), // red
    0xFF8E44AD.toInt(), // purple
]

export function layoutGantt(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const tasks = diagram.ganttTasks
    // Init from the tasks themselves, not 0: date offsets are ~739711 days
    // (2026 epoch-relative), so a zero floor makes daySpan enormous and every
    // bar collapses to a sub-pixel sliver.
    let minDay: float = Infinity.toFloat()
    let maxDay: float = -Infinity.toFloat()
    for (let i = 0; i < tasks.length; i++) {
        const task = tasks[i]
        // @SuppressWarnings("mixed-numeric-comparison")
        if (task.startDay < minDay) minDay = task.startDay.toFloat()
        const end = task.startDay.toFloat() + task.durationDays
        if (end > maxDay) maxDay = end
    }
    if (tasks.length === 0) {
        const emptyWidth = options.margin * 2 + LABEL_COLUMN_WIDTH + CHART_WIDTH
        return { width: emptyWidth, height: options.margin * 2 + (diagram.ganttTitle.length > 0 ? 40f : 0f), nodes: [], edges: [] }
    }
    const daySpan = Math.max(maxDay - minDay, 1f).toFloat()
    const pixelsPerDay = CHART_WIDTH / daySpan

    const titleHeight: float = diagram.ganttTitle.length > 0 ? 40 : 0
    let rowY = options.margin + titleHeight
    const nodes: PositionedNode[] = []

    if (diagram.ganttTitle.length > 0) {
        const size = measurer.measureLine(diagram.ganttTitle, options.fontSize + 2f)
        nodes.push({
            id: "__title__",
            centerX: (options.margin + LABEL_COLUMN_WIDTH + CHART_WIDTH) / 2f,
            centerY: options.margin + titleHeight / 2f,
            width: size.width + options.nodePaddingX * 2f,
            height: titleHeight,
            shape: NodeShape.Rectangle,
            label: diagram.ganttTitle,
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
    }

    let previousSection = ""
    let sectionIndex = -1
    for (let i = 0; i < tasks.length; i++) {
        const task = tasks[i]
        if (task.section.length > 0 && task.section !== previousSection) {
            sectionIndex++
            nodes.push({
                id: "__section__" + i,
                centerX: options.margin + LABEL_COLUMN_WIDTH / 2f,
                centerY: rowY + ROW_HEIGHT / 2f,
                width: LABEL_COLUMN_WIDTH,
                height: ROW_HEIGHT,
                shape: NodeShape.Rectangle,
                label: task.section,
                fill: 0,
                stroke: 0,
                strokeWidth: 1,
                dashed: false,
            })
            rowY += ROW_HEIGHT + 4f
            previousSection = task.section
        }
        nodes.push({
            id: "__task__" + i,
            centerX: options.margin + LABEL_COLUMN_WIDTH / 2f,
            centerY: rowY + ROW_HEIGHT / 2f,
            width: LABEL_COLUMN_WIDTH,
            height: ROW_HEIGHT,
            shape: NodeShape.Rectangle,
            label: task.name,
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
        const barX = options.margin + LABEL_COLUMN_WIDTH + (task.startDay.toFloat() - minDay) * pixelsPerDay
        const barWidth = Math.max(task.durationDays * pixelsPerDay, 2f).toFloat()
        const barHeight = ROW_HEIGHT - 6f
        const colorIndex = (sectionIndex > 0 ? sectionIndex : 0) % SECTION_BAR_COLORS.length
        const barColor = SECTION_BAR_COLORS[colorIndex]
        nodes.push({
            id: "__bar__" + i,
            centerX: barX + barWidth / 2f,
            centerY: rowY + ROW_HEIGHT / 2f,
            width: barWidth,
            height: barHeight,
            shape: task.milestone ? NodeShape.Diamond : NodeShape.Rectangle,
            label: "",
            fill: barColor,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
        rowY += ROW_HEIGHT + 2f
    }

    const chartLeft = options.margin + LABEL_COLUMN_WIDTH
    const chartTop = options.margin + titleHeight
    const axisY = rowY + 4f
    const edges: PositionedEdge[] = []
    // Date axis + vertical grid lines so the bars read as a timeline.
    const tickCount = 5
    for (let tick = 0; tick <= tickCount; tick++) {
        const day = minDay + daySpan * tick.toFloat() / tickCount
        const x = chartLeft + (day - minDay) * pixelsPerDay
        edges.push({
            from: "__grid__" + tick,
            to: "__grid__" + tick,
            points: [{ x: x, y: chartTop }, { x: x, y: axisY }],
            label: "",
            kind: EdgeKind.SolidLine,
            labelX: 0,
            labelY: 0,
        })
        nodes.push({
            id: "__date__" + tick,
            centerX: x,
            centerY: axisY + 12f,
            width: 64f,
            height: 16f,
            shape: NodeShape.Rectangle,
            label: dayToDate(day.toInt()),
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
    }

    const totalWidth = options.margin + LABEL_COLUMN_WIDTH + CHART_WIDTH + options.margin
    const totalHeight = axisY + 32f + options.margin
    return { width: totalWidth, height: totalHeight, nodes: nodes, edges: edges }
}

// Reverse of the dateToDay offset used by the parser (365-day years, 30-day
// months): close enough for axis tick labels.
function dayToDate(day: int): string {
    const year = Math.floor(day / 365).toInt()
    const remainder = day - year * 365
    const monthIndex = Math.floor(remainder / 30).toInt()
    const dayOfMonth = remainder - monthIndex * 30
    return year + "-" + pad2(monthIndex + 1) + "-" + pad2(dayOfMonth)
}

function pad2(value: int): string {
    return value < 10 ? "0" + value : value.toString()
}
