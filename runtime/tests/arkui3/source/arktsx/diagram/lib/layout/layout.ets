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

import { DiagramModel, DiagramKind, EdgeKind, EndMarker, NodeShape } from "../model/diagram"
import { TextMeasurer } from "./measure"
import { layoutFlowchart } from "./flowchart"
import { layoutSequence } from "./sequence"
import { layoutGantt } from "./gantt"
import { layoutPie } from "./pie"
import { layoutEr } from "./er"
import { layoutClass } from "./class"

export interface Pt {
    x: float
    y: float
}

export interface PositionedNode {
    id: string
    centerX: float
    centerY: float
    width: float
    height: float
    shape: NodeShape
    label: string
    fill: int
    stroke: int
    strokeWidth: float
    dashed: boolean
    /** Id of the Mermaid `subgraph` this node belongs to, when it is in one. */
    // @SuppressWarnings("optional-interface-property")
    subgraph?: string
    // Pie: the wedge's start/sweep angle in degrees (0° = 3-o'clock, clockwise).
    // @SuppressWarnings("optional-interface-property")
    startAngle?: float
    // @SuppressWarnings("optional-interface-property")
    sweepAngle?: float
    // ClassBox: the member/method block drawn in the body under the title bar,
    // and the title band height (the body starts at top + titleHeight).
    // @SuppressWarnings("optional-interface-property")
    bodyText?: string
    // @SuppressWarnings("optional-interface-property")
    titleHeight?: float
    // Optional SVG icon drawn inside the box (left of the label / title band);
    // `iconSize` is the square edge the renderer draws it at, `iconColor` an
    // optional ARGB override of the theme's icon color.
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // @SuppressWarnings("optional-interface-property")
    iconSize?: float
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
}

export interface PositionedEdge {
    from: string
    to: string
    points: Pt[]
    label: string
    kind: EdgeKind
    labelX: float
    labelY: float
    // Relationship endpoint decorations (ER crow's foot / class markers).
    // @SuppressWarnings("optional-interface-property")
    startMark?: EndMarker
    // @SuppressWarnings("optional-interface-property")
    endMark?: EndMarker
    // Cardinality text drawn beside each endpoint (ER only).
    // @SuppressWarnings("optional-interface-property")
    startLabel?: string
    // @SuppressWarnings("optional-interface-property")
    endLabel?: string
}

export interface PositionedFrame {
    x: float
    y: float
    width: float
    height: float
    label: string
    kind: string
}

export interface PositionedDiagram {
    width: float
    height: float
    nodes: PositionedNode[]
    edges: PositionedEdge[]
    // @SuppressWarnings("optional-interface-property")
    frames?: PositionedFrame[]
}

export interface LayoutOptions {
    nodePaddingX: float
    nodePaddingY: float
    rankGap: float
    nodeGap: float
    fontSize: float
    lineGap: float
    margin: float
    /**
     * Width/height the flowchart layout aims for when it wraps a long
     * single-line chain into strips (see [layoutFlowchart]). Diagrams that
     * render "fit to box" — a slide, a card — pass their box aspect so an
     * eight-node pipeline wraps to two rows instead of one unreadable strip.
     * Horizontal chains of five ranks or more wrap; others lay out unchanged.
     */
    // @SuppressWarnings("optional-interface-property")
    targetAspect?: float
}

// Icon square edge, derived from the node font size so the icon and label track
// each other when a diagram is scaled. Single source of truth for both layout
// (node width/height budget) and render (drawIcon size).
export function iconSizeFor(fontSize: float): float {
    return fontSize * 1.5f
}

// Horizontal gap between the icon and the label (or title band) inside a box.
export const ICON_GAP: float = 6f

export function defaultLayoutOptions(): LayoutOptions {
    return {
        nodePaddingX: 12,
        nodePaddingY: 8,
        rankGap: 56,
        nodeGap: 22,
        fontSize: 14,
        lineGap: 3,
        margin: 16,
    }
}

export function layoutDiagram(diagram: DiagramModel, measurer: TextMeasurer, options?: LayoutOptions): PositionedDiagram {
    const resolved = options !== undefined ? options : defaultLayoutOptions()
    if (diagram.kind === DiagramKind.Sequence) {
        return layoutSequence(diagram, measurer, resolved)
    }
    if (diagram.kind === DiagramKind.Gantt) {
        return layoutGantt(diagram, measurer, resolved)
    }
    if (diagram.kind === DiagramKind.Pie) {
        return layoutPie(diagram, measurer, resolved)
    }
    if (diagram.kind === DiagramKind.Er) {
        return layoutEr(diagram, measurer, resolved)
    }
    if (diagram.kind === DiagramKind.Class) {
        return layoutClass(diagram, measurer, resolved)
    }
    return layoutFlowchart(diagram, measurer, resolved)
}
