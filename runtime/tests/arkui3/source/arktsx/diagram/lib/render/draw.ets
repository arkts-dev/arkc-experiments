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

import {
    CanvasBase,
    FontCollection,
    Paint,
    PaintMode,
    PaintStrokeCap,
    PaintStrokeJoin,
    Paragraph,
    ParagraphBuilder,
    ParagraphStyle,
    Path,
    PathEffect,
    Platform,
    Rect,
    RoundedRectangle,
    TextStyle,
    makeScale,
    makeTranslate
} from "arktsx.graphics"
import { EdgeKind, EndMarker, NodeShape } from "../model/diagram"
import { ICON_GAP, PositionedDiagram, PositionedEdge, PositionedFrame, PositionedNode, iconSizeFor } from "../layout/layout"
import { DiagramProgress, trimPolyline } from "../animation/interpolate"

export interface DiagramTheme {
    background: int
    nodeFill: int
    nodeStroke: int
    edgeColor: int
    textColor: int
    fontSize: float
    strokeWidth: float
    // Default glyph color for node icons; falls back to [textColor] when unset.
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
    // Edge-label font size as a fraction of [fontSize] — edge text should sit
    // below node text; one hardcode never satisfies every deck, so themes tune it.
    // @SuppressWarnings("optional-interface-property")
    edgeLabelScale?: float
}

export function defaultTheme(): DiagramTheme {
    return {
        background: 0xFFFFFFFF.toInt(),
        nodeFill: 0xFFECECFF.toInt(),   // mermaid default primaryColor (lavender)
        nodeStroke: 0xFF9370DB.toInt(), // mermaid default primaryBorderColor (purple)
        edgeColor: 0xFF333333.toInt(),  // mermaid default lineColor
        textColor: 0xFF000000.toInt(),  // mermaid default primaryTextColor
        fontSize: 14f,
        strokeWidth: 1.5f,
        edgeLabelScale: 0.4f,
    }
}

const ARROW_ANGLE: float = 0.4f

// Pastel fill per node shape (used when the node has no explicit fill), so a
// diagram reads by element kind at a glance: decisions gold, states green,
// start/stop stadiums blue, data cylinders orange. Rectangles keep the
// mermaid lavender.
function shapeFill(shape: NodeShape, theme: DiagramTheme): int {
    if (shape === NodeShape.Diamond) return 0xFFFFF2CC.toInt()
    if (shape === NodeShape.Rounded) return 0xFFD5E8D4.toInt()
    if (shape === NodeShape.Stadium) return 0xFFDAE8FC.toInt()
    if (shape === NodeShape.Cylinder) return 0xFFFFE6CC.toInt()
    return theme.nodeFill
}

// Mermaid's edgeLabelBackground: the pale yellow pill behind edge labels.
const EDGE_LABEL_BACKGROUND: int = 0xFFFFFFDE.toInt()

// Title band fill for ClassBox (class/entity name header).
const TITLE_FILL: int = 0xFFE0E0EC.toInt()

// Native objects hoisted for the whole draw pass: this code runs on every
// redraw, so per-shape Paint/Path construction would churn the native heap
// (hundreds of construct/destroy pairs per frame on a mid-size diagram).
class DiagramPainter {
    readonly fillPaint: Paint = Paint.make()
    readonly strokePaint: Paint = Paint.make()
    readonly edgePaint: Paint = Paint.make()
    readonly markerPaint: Paint = Paint.make()
    readonly labelBackgroundPaint: Paint = Paint.make()
    readonly path: Path = Path.make()
    readonly dashEffect: PathEffect | undefined

    constructor() {
        this.fillPaint.mode = PaintMode.FILL
        this.fillPaint.isAntiAlias = true

        this.strokePaint.mode = PaintMode.STROKE
        this.strokePaint.isAntiAlias = true
        this.strokePaint.strokeJoin = PaintStrokeJoin.ROUND

        this.edgePaint.mode = PaintMode.STROKE
        this.edgePaint.isAntiAlias = true
        this.edgePaint.strokeCap = PaintStrokeCap.ROUND
        this.edgePaint.strokeJoin = PaintStrokeJoin.ROUND

        this.markerPaint.isAntiAlias = true

        this.labelBackgroundPaint.mode = PaintMode.FILL
        this.labelBackgroundPaint.isAntiAlias = true

        this.dashEffect = PathEffect.makeDash([5f, 4f], 2, 0f)
    }

    dispose(): void {
        this.fillPaint.close()
        this.strokePaint.close()
        this.edgePaint.close()
        this.markerPaint.close()
        this.labelBackgroundPaint.close()
        this.path.close()
        this.dashEffect?.close()
    }
}

/**
 * How one edge should be drawn instead of the way its kind says: a colour, and
 * whether it is solid. The animated graph uses it to take a dotted grey link
 * and stand it up as a solid coloured one as the wave arrives — a change of
 * *style*, not just of hue, which is what makes the propagation legible at
 * slide distance.
 */
export class EdgeOverride {
    readonly color: int
    readonly solid: boolean

    constructor(color: int, solid: boolean) {
        this.color = color
        this.solid = solid
    }
}

/**
 * How one node should be painted instead of the way its own fill and stroke
 * say. The counterpart of [EdgeOverride] for boxes: an animated graph restyles
 * the nodes a change reaches, not only the links leading out of them.
 */
export class NodeRestyle {
    readonly fill: int
    readonly stroke: int

    constructor(fill: int, stroke: int) {
        this.fill = fill
        this.stroke = stroke
    }
}

export function drawDiagram(
    canvas: CanvasBase,
    rect: RoundedRectangle,
    positioned: PositionedDiagram,
    theme: DiagramTheme,
    fontCollection: FontCollection,
    zoom?: float,
    progress?: DiagramProgress,
    edgeTint?: Map<int, EdgeOverride>,
    nodeTint?: Map<string, NodeRestyle>
): void {
    const painter = new DiagramPainter()
    try {
        canvas.save()
        if ((theme.background >>> 24) > 0) {
            painter.fillPaint.color = theme.background
            canvas.drawRect(rect.left, rect.top, rect.right, rect.bottom, painter.fillPaint)
        }
        const fit = Math.min(rect.width / positioned.width, rect.height / positioned.height).toFloat()
        const scale = (fit * (zoom !== undefined && zoom > 0 ? zoom : 1.0f)).toFloat()
        const offsetX = (rect.left + (rect.width - positioned.width * scale) / 2f).toFloat()
        const offsetY = (rect.top + (rect.height - positioned.height * scale) / 2f).toFloat()
        canvas.translate(offsetX, offsetY)
        canvas.scale(scale, scale)

        const frames = positioned.frames
        if (frames !== undefined) {
            for (let i = 0; i < frames.length; i++) {
                drawFrame(painter, canvas, frames[i], theme, fontCollection)
            }
        }
        // Effective border width per node (node override or theme), so edge
        // arrowheads stop exactly at each target's visible border.
        const nodeStrokes: Map<string, float> = new Map<string, float>()
        for (let i = 0; i < positioned.nodes.length; i++) {
            const node = positioned.nodes[i]
            nodeStrokes.set(node.id, node.strokeWidth > 0 ? node.strokeWidth : theme.strokeWidth)
        }
        // Three passes. Pass 1 draws every edge line, arrowhead and endpoint
        // marker. Pass 2 draws the nodes. Pass 3 draws every edge label on its
        // opaque pill — LAST, so labels sit in front of both the lines and the
        // node blocks: any earlier order lets a later line run through a label,
        // or a node fill paint over it.
        for (let i = 0; i < positioned.edges.length; i++) {
            const drawn = progress !== undefined ? (progress.edgeProgress.get(i) ?? 1f) : 1f
            if (drawn <= 0.005f) continue
            drawEdge(painter, canvas, positioned.edges[i], theme, fontCollection, nodeStrokes, drawn,
                false, edgeTint !== undefined ? edgeTint.get(i) : undefined)
        }
        for (let i = 0; i < positioned.nodes.length; i++) {
            const node = positioned.nodes[i]
            const appear = progress !== undefined ? (progress.nodeProgress.get(node.id) ?? 1f) : 1f
            if (appear <= 0.005f) continue
            if (appear < 0.995f) {
                // Pop in around the node center: translate so the center stays
                // fixed under the scale (p ↦ s·p + c·(1−s)). Clamped at BOTH
                // ends: the lower bound keeps the canvas matrix non-degenerate at
                // appear ≈ 0, and the upper bound keeps the node inside the box it
                // was laid out in. An easing that overshoots 1 (Bubble) would
                // otherwise paint outside that box — and the box is the only thing
                // a damage region or a clip knows about, so the overflow is cut.
                const factor = Math.min(Math.max(appear, 0.05f), 1f).toFloat()
                canvas.save()
                canvas.translate(node.centerX * (1f - factor), node.centerY * (1f - factor))
                canvas.scale(factor, factor)
                drawNode(painter, canvas, node, theme, fontCollection,
                    nodeTint !== undefined ? nodeTint.get(node.id) : undefined)
                canvas.restore()
            } else {
                drawNode(painter, canvas, node, theme, fontCollection,
                    nodeTint !== undefined ? nodeTint.get(node.id) : undefined)
            }
        }
        for (let i = 0; i < positioned.edges.length; i++) {
            // A label describes the whole route, so it waits for the wipe to
            // finish — the same bar the line pass uses to stop trimming.
            const drawn = progress !== undefined ? (progress.edgeProgress.get(i) ?? 1f) : 1f
            if (drawn < 0.995f) continue
            drawEdge(painter, canvas, positioned.edges[i], theme, fontCollection, nodeStrokes, 1f, true)
        }
        canvas.restore()
    } finally {
        painter.dispose()
    }
}

function drawNode(
    painter: DiagramPainter,
    canvas: CanvasBase,
    node: PositionedNode,
    theme: DiagramTheme,
    fontCollection: FontCollection,
    restyle?: NodeRestyle
): void {
    const baseFill = node.fill !== 0 ? node.fill : shapeFill(node.shape, theme)
    const baseStroke = node.stroke !== 0 ? node.stroke : theme.nodeStroke
    painter.fillPaint.color = restyle !== undefined ? restyle.fill : baseFill
    painter.strokePaint.color = restyle !== undefined ? restyle.stroke : baseStroke
    painter.strokePaint.strokeWidth = node.strokeWidth > 0 ? node.strokeWidth : theme.strokeWidth
    painter.strokePaint.pathEffect = node.dashed ? painter.dashEffect : undefined

    if (node.shape === NodeShape.PieSlice) {
        drawPieSlice(painter, canvas, node)
    } else if (node.shape === NodeShape.ClassBox) {
        drawClassBox(painter, canvas, node, theme, fontCollection)
    } else if (node.shape === NodeShape.TextOnly) {
        // Label-only node: no box, text drawn below.
    } else {
        const left = node.centerX - node.width / 2f
        const top = node.centerY - node.height / 2f
        drawNodeShape(painter, canvas, node.shape, left, top, node.width, node.height)
    }

    painter.strokePaint.pathEffect = undefined
    if (node.label.length > 0 && node.shape !== NodeShape.ClassBox) {
        let labelCenterX = node.centerX
        if (node.icon !== undefined) {
            const iconSize = node.iconSize !== undefined ? node.iconSize! : iconSizeFor(theme.fontSize)
            const left = node.centerX - node.width / 2f
            drawIcon(painter, canvas, left + ICON_GAP, node.centerY - iconSize / 2f, iconSize, node.icon!, iconPaintColor(node, theme))
            labelCenterX = node.centerX + (iconSize + ICON_GAP) / 2f
        }
        drawText(canvas, node.label, labelCenterX, node.centerY, theme, fontCollection)
    }
}

function drawNodeShape(
    painter: DiagramPainter,
    canvas: CanvasBase,
    shape: NodeShape,
    left: float,
    top: float,
    width: float,
    height: float
): void {
    if (shape === NodeShape.Rectangle || shape === NodeShape.Subroutine) {
        canvas.drawRect(left, top, left + width, top + height, painter.fillPaint)
        canvas.drawRect(left, top, left + width, top + height, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Rounded || shape === NodeShape.Stadium || shape === NodeShape.Cylinder) {
        const radius = shape === NodeShape.Stadium
            ? height / 2f
            : (Math.min(width, height) * (shape === NodeShape.Cylinder ? 0.3f : 0.25f)).toFloat()
        const rounded = RoundedRectangle.makeXYWH(left, top, width, height, [radius])
        canvas.drawRRect(rounded, painter.fillPaint)
        canvas.drawRRect(rounded, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Circle) {
        canvas.drawOval(left, top, left + width, top + height, painter.fillPaint)
        canvas.drawOval(left, top, left + width, top + height, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Diamond) {
        const path = painter.path.rewind()
        path.moveTo(left + width / 2f, top)
        path.lineTo(left + width, top + height / 2f)
        path.lineTo(left + width / 2f, top + height)
        path.lineTo(left, top + height / 2f)
        path.closePath()
        canvas.drawPath(path, painter.fillPaint)
        canvas.drawPath(path, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Parallelogram || shape === NodeShape.ParallelogramAlt) {
        const skew = width * 0.15f
        const path = painter.path.rewind()
        path.moveTo(left + skew, top)
        path.lineTo(left + width, top)
        path.lineTo(left + width - skew, top + height)
        path.lineTo(left, top + height)
        path.closePath()
        canvas.drawPath(path, painter.fillPaint)
        canvas.drawPath(path, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Trapezoid) {
        const path = painter.path.rewind()
        path.moveTo(left + width * 0.15f, top)
        path.lineTo(left + width, top)
        path.lineTo(left + width, top + height)
        path.lineTo(left, top + height)
        path.closePath()
        canvas.drawPath(path, painter.fillPaint)
        canvas.drawPath(path, painter.strokePaint)
        return
    }
    if (shape === NodeShape.Flag) {
        const path = painter.path.rewind()
        path.moveTo(left, top)
        path.lineTo(left + width, top + height * 0.2f)
        path.lineTo(left + width, top + height)
        path.lineTo(left, top + height)
        path.closePath()
        canvas.drawPath(path, painter.fillPaint)
        canvas.drawPath(path, painter.strokePaint)
        return
    }
}

// A pie slice: a wedge of the node's bounding oval, from startAngle through
// sweepAngle degrees (0° at 3-o'clock, clockwise — the drawArc convention).
function drawPieSlice(painter: DiagramPainter, canvas: CanvasBase, node: PositionedNode): void {
    const left = node.centerX - node.width / 2f
    const top = node.centerY - node.height / 2f
    const start = node.startAngle !== undefined ? node.startAngle! : 0.0f
    const sweep = node.sweepAngle !== undefined ? node.sweepAngle! : 0.0f
    if (sweep <= 0) return
    canvas.drawArc(left, top, left + node.width, top + node.height, start, sweep, true, painter.fillPaint)
    canvas.drawArc(left, top, left + node.width, top + node.height, start, sweep, false, painter.strokePaint)
}

// A class/entity box: title band (filled TITLE_FILL) + body + outer border and
// a rule under the title. The name is drawn in the title band, members/attrs in
// the body.
function drawClassBox(
    painter: DiagramPainter,
    canvas: CanvasBase,
    node: PositionedNode,
    theme: DiagramTheme,
    fontCollection: FontCollection
): void {
    const left = node.centerX - node.width / 2f
    const top = node.centerY - node.height / 2f
    const titleHeight = node.titleHeight !== undefined ? node.titleHeight! : (theme.fontSize + 16f)
    const bodyFill = node.fill !== 0 ? node.fill : theme.nodeFill
    const stroke = node.stroke !== 0 ? node.stroke : theme.nodeStroke

    painter.fillPaint.color = bodyFill
    canvas.drawRect(left, top + titleHeight, left + node.width, top + node.height, painter.fillPaint)
    painter.fillPaint.color = TITLE_FILL
    canvas.drawRect(left, top, left + node.width, top + titleHeight, painter.fillPaint)
    painter.strokePaint.color = stroke
    canvas.drawRect(left, top, left + node.width, top + node.height, painter.strokePaint)
    canvas.drawLine(left, top + titleHeight, left + node.width, top + titleHeight, painter.strokePaint)

    let titleCenterX = node.centerX
    if (node.icon !== undefined) {
        const iconSize = node.iconSize !== undefined ? node.iconSize! : iconSizeFor(theme.fontSize)
        drawIcon(painter, canvas, left + ICON_GAP, top + (titleHeight - iconSize) / 2f, iconSize, node.icon!, iconPaintColor(node, theme))
        titleCenterX = node.centerX + (iconSize + ICON_GAP) / 2f
    }
    if (node.label.length > 0) {
        drawText(canvas, node.label, titleCenterX, top + titleHeight / 2f, theme, fontCollection)
    }
    if (node.bodyText !== undefined && node.bodyText!.length > 0) {
        const paragraph = buildLaidOutParagraph(node.bodyText!, theme, fontCollection)
        paragraph.paint(canvas, left + 8f, top + titleHeight + 6f)
    }
}

// A sequence fragment frame: dashed rounded border with a label pill straddling
// the top edge.
function drawFrame(
    painter: DiagramPainter,
    canvas: CanvasBase,
    frame: PositionedFrame,
    theme: DiagramTheme,
    fontCollection: FontCollection
): void {
    painter.strokePaint.color = theme.edgeColor
    painter.strokePaint.strokeWidth = 1.2f
    painter.strokePaint.pathEffect = painter.dashEffect
    canvas.drawRRect(RoundedRectangle.makeXYWH(frame.x, frame.y, frame.width, frame.height, [6f]), painter.strokePaint)
    painter.strokePaint.pathEffect = undefined

    if (frame.label.length > 0) {
        const paragraph = buildLaidOutParagraph(frame.label, theme, fontCollection)
        const paddingX: float = 6f
        const paddingY: float = 3f
        const width = paragraph.longestLine + paddingX * 2f
        const height = paragraph.height + paddingY * 2f
        painter.fillPaint.color = EDGE_LABEL_BACKGROUND
        canvas.drawRRect(RoundedRectangle.makeXYWH(frame.x + 10f, frame.y - height / 2f, width, height, [3f]), painter.fillPaint)
        paragraph.paint(canvas, frame.x + 10f + paddingX, frame.y - height / 2f + paddingY)
    }
}

function drawEdge(
    painter: DiagramPainter,
    canvas: CanvasBase,
    edge: PositionedEdge,
    theme: DiagramTheme,
    fontCollection: FontCollection,
    nodeStrokes?: Map<string, float>,
    appear: float = 1f,
    labelsOnly: boolean = false,
    restyle?: EdgeOverride
): void {
    // The labels-only pass: the route was drawn in an earlier pass, so nothing
    // is trimmed or stroked here — the pill just has to land above every line.
    if (labelsOnly) {
        if (edge.label.length > 0) {
            drawEdgeLabel(painter, canvas, edge.label, edge.labelX, edge.labelY, theme, fontCollection)
        }
        return
    }
    if (edge.points.length < 2) return
    // While appearing (< 1) the polyline is wiped on from its source: the
    // route is trimmed to the drawn arc-length fraction and the head slides
    // along at the wipe front. Endpoint decorations and the label describe the
    // FULL route, so they are held back until the wipe finishes.
    const points = appear < 0.995f ? trimPolyline(edge.points, appear) : edge.points
    if (points.length < 2) return
    const paint = painter.edgePaint
    // A caller-supplied override replaces this edge's colour and dash for this
    // edge alone — how an animated graph restyles the links a change has
    // reached without the draw code knowing anything about the animation.
    paint.color = restyle !== undefined ? restyle.color : theme.edgeColor
    const thick = edge.kind === EdgeKind.ThickArrow || edge.kind === EdgeKind.ThickLine
    const dotted = edge.kind === EdgeKind.DottedArrow || edge.kind === EdgeKind.DottedLine
    paint.strokeWidth = thick ? 2.5f : theme.strokeWidth
    paint.pathEffect = restyle !== undefined
        ? (restyle.solid ? undefined : painter.dashEffect)
        : (dotted ? painter.dashEffect : undefined)

    const path = painter.path.rewind()
    const last = points[points.length - 1]
    const prev = points[points.length - 2]
    const angle = Math.atan2(last.y - prev.y, last.x - prev.x).toFloat()
    const firstPt = points[0]
    const secondPt = points[1]
    const reverseAngle = Math.atan2(firstPt.y - secondPt.y, firstPt.x - secondPt.x).toFloat()
    const arrowSize: float = thick ? 12f : 9f
    // The arrowhead is a filled triangle tapering to its apex, so a line run
    // all the way to the tip shows through the head's thin top — the tip then
    // reads thinner than the line. Stop the line at the head's BASE (the
    // triangle is full-width there) and let the solid head own the tip: pull
    // the final point back by the apex→base extent, clamped to the segment so
    // a very short edge never backs the line up past its own corner.
    const headBase: float = (arrowSize * Math.cos(ARROW_ANGLE)).toFloat()
    const endSegLen: float = Math.sqrt((last.x - prev.x) * (last.x - prev.x) + (last.y - prev.y) * (last.y - prev.y)).toFloat()
    const startSegLen: float = Math.sqrt((firstPt.x - secondPt.x) * (firstPt.x - secondPt.x) + (firstPt.y - secondPt.y) * (firstPt.y - secondPt.y)).toFloat()
    const endPull = isArrowKind(edge.kind) || edge.kind === EdgeKind.BidirectionalArrow
        ? Math.min(headBase, endSegLen).toFloat()
        : 0f
    const startPull = edge.kind === EdgeKind.BidirectionalArrow
        ? Math.min(headBase, startSegLen).toFloat()
        : 0f
    path.moveTo(
        (firstPt.x + Math.cos(reverseAngle) * startPull).toFloat(),
        (firstPt.y + Math.sin(reverseAngle) * startPull).toFloat())
    for (let i = 1; i < points.length - 1; i++) {
        path.lineTo(points[i].x, points[i].y)
    }
    path.lineTo(
        (last.x - Math.cos(angle) * endPull).toFloat(),
        (last.y - Math.sin(angle) * endPull).toFloat())
    canvas.drawPath(path, paint)
    paint.pathEffect = undefined

    // Nodes paint after edges, so the target's border and fill cover anything
    // the arrowhead slides under — the head can only ever be visible up to the
    // border's OUTER face. A tip pulled back from the endpoint leaves its
    // anti-aliased fade stacked against the border's own fade, which reads as
    // a several-pixel gap at export scale. Overshoot the apex by half the
    // *target's* border width (not the theme's edge width — flowchart boxes
    // carry a 1px border while edges draw at theme width) so it tucks under
    // the border and the head meets the box at full opacity.
    const targetStroke = nodeStrokes !== undefined ? nodeStrokes.get(edge.to) : undefined
    const tipOverhang = (targetStroke ?? theme.strokeWidth) / 2f
    const sourceStroke = nodeStrokes !== undefined ? nodeStrokes.get(edge.from) : undefined
    const tailOverhang = (sourceStroke ?? theme.strokeWidth) / 2f
    if (isArrowKind(edge.kind)) {
        drawArrowhead(painter, canvas,
            (last.x + Math.cos(angle) * tipOverhang).toFloat(),
            (last.y + Math.sin(angle) * tipOverhang).toFloat(),
            angle, arrowSize, theme.edgeColor)
    } else if (edge.kind === EdgeKind.BidirectionalArrow) {
        // Arrowhead at both ends: the forward tip at `last`, plus a reverse tip
        // at the first point pointing back along the line toward `last`.
        drawArrowhead(painter, canvas,
            (last.x + Math.cos(angle) * tipOverhang).toFloat(),
            (last.y + Math.sin(angle) * tipOverhang).toFloat(),
            angle, arrowSize, theme.edgeColor)
        drawArrowhead(painter, canvas,
            (firstPt.x + Math.cos(reverseAngle) * tailOverhang).toFloat(),
            (firstPt.y + Math.sin(reverseAngle) * tailOverhang).toFloat(),
            reverseAngle, arrowSize, theme.edgeColor)
    } else if (edge.kind === EdgeKind.CircleArrow) {
        drawEndpointDot(painter, canvas, last.x, last.y, 4f, theme.edgeColor)
    } else if (edge.kind === EdgeKind.CrossArrow) {
        drawEndpointCross(painter, canvas, last.x, last.y, 4f, theme.edgeColor)
    }

    // Relationship endpoint decorations (ER crow's foot / class markers). The
    // direction handed to drawEndMarker points toward the marker's owning
    // entity, so start markers use the line's reverse direction.
    const first = points[0]
    const ux = last.x - first.x
    const uy = last.y - first.y
    const ulen: double = Math.sqrt(ux * ux + uy * uy)
    if (ulen >= 0.001) {
        const nx: float = (ux / ulen).toFloat()
        const ny: float = (uy / ulen).toFloat()
        if (appear >= 0.995f) {
            if (edge.startMark !== undefined && edge.startMark! !== EndMarker.None) {
                drawEndMarker(painter, canvas, first.x, first.y, -nx, -ny, edge.startMark!, theme.edgeColor)
            }
            if (edge.endMark !== undefined && edge.endMark! !== EndMarker.None) {
                drawEndMarker(painter, canvas, last.x, last.y, nx, ny, edge.endMark!, theme.edgeColor)
            }
            if (edge.startLabel !== undefined && edge.startLabel!.length > 0) {
                drawEndpointLabel(painter, canvas, first.x, first.y, -nx, -ny, edge.startLabel!, theme, fontCollection)
            }
            if (edge.endLabel !== undefined && edge.endLabel!.length > 0) {
                drawEndpointLabel(painter, canvas, last.x, last.y, nx, ny, edge.endLabel!, theme, fontCollection)
            }
        }
    }

    // The mid-edge label belongs to the labels-only pass, drawn after every
    // line so its opaque pill sits on top (see drawDiagram).
}

// Draw a relationship endpoint glyph at (x, y). (ex, ey) is a unit vector
// pointing from the endpoint toward its owning entity; the glyph is oriented
// against it (crow's foot spreads away from the entity, triangles point into
// it).
function drawEndMarker(
    painter: DiagramPainter,
    canvas: CanvasBase,
    x: float,
    y: float,
    ex: float,
    ey: float,
    marker: EndMarker,
    color: int
): void {
    const S: float = 7f
    const px: float = -ey
    const py: float = ex
    painter.fillPaint.color = color
    painter.strokePaint.color = color
    painter.strokePaint.strokeWidth = 1.5f
    const path = painter.path.rewind()

    if (marker === EndMarker.One) {
        canvas.drawLine(x - px * S, y - py * S, x + px * S, y + py * S, painter.strokePaint)
    } else if (marker === EndMarker.Many) {
        drawCrowFoot(canvas, painter, x, y, ex, ey, px, py, S)
    } else if (marker === EndMarker.ZeroOrOne) {
        canvas.drawCircle(x - ex * S, y - ey * S, S * 0.55f, painter.strokePaint)
        canvas.drawLine(x - px * S, y - py * S, x + px * S, y + py * S, painter.strokePaint)
    } else if (marker === EndMarker.OneOrMany) {
        canvas.drawLine(x - px * S, y - py * S, x + px * S, y + py * S, painter.strokePaint)
        drawCrowFoot(canvas, painter, x - ex * S, y - ey * S, ex, ey, px, py, S)
    } else if (marker === EndMarker.HollowTriangle) {
        path.moveTo(x + ex * S, y + ey * S)
        path.lineTo(x - px * S, y - py * S)
        path.lineTo(x + px * S, y + py * S)
        path.closePath()
        canvas.drawPath(path, painter.strokePaint)
    } else if (marker === EndMarker.FilledDiamond) {
        path.moveTo(x + ex * S, y + ey * S)
        path.lineTo(x + px * S, y + py * S)
        path.lineTo(x - ex * S, y - ey * S)
        path.lineTo(x - px * S, y - py * S)
        path.closePath()
        canvas.drawPath(path, painter.fillPaint)
        canvas.drawPath(path, painter.strokePaint)
    } else if (marker === EndMarker.HollowDiamond) {
        path.moveTo(x + ex * S, y + ey * S)
        path.lineTo(x + px * S, y + py * S)
        path.lineTo(x - ex * S, y - ey * S)
        path.lineTo(x - px * S, y - py * S)
        path.closePath()
        canvas.drawPath(path, painter.strokePaint)
    } else if (marker === EndMarker.OpenArrow) {
        path.moveTo(x + ex * S, y + ey * S)
        path.lineTo(x - px * S, y - py * S)
        path.lineTo(x + px * S, y + py * S)
        canvas.drawPath(path, painter.strokePaint)
    }
}

// ER "many": three lines from a common heel point (on the line, away from the
// entity) back to three toes on the entity edge.
function drawCrowFoot(canvas: CanvasBase, painter: DiagramPainter, x: float, y: float, ex: float, ey: float, px: float, py: float, S: float): void {
    const heelX = x - ex * S
    const heelY = y - ey * S
    canvas.drawLine(heelX, heelY, x, y, painter.strokePaint)
    canvas.drawLine(heelX, heelY, x + px * S, y + py * S, painter.strokePaint)
    canvas.drawLine(heelX, heelY, x - px * S, y - py * S, painter.strokePaint)
}

// ER cardinality text, offset perpendicular to the line so it clears both the
// line and the marker.
function drawEndpointLabel(
    painter: DiagramPainter,
    canvas: CanvasBase,
    x: float,
    y: float,
    ex: float,
    ey: float,
    text: string,
    theme: DiagramTheme,
    fontCollection: FontCollection
): void {
    const px: float = -ey
    const py: float = ex
    const paragraph = buildLaidOutParagraph(text, theme, fontCollection)
    const paddingX: float = 3f
    const paddingY: float = 1f
    const width = paragraph.longestLine + paddingX * 2f
    const height = paragraph.height + paddingY * 2f
    const cx = x + px * 12f
    const cy = y + py * 12f
    painter.fillPaint.color = EDGE_LABEL_BACKGROUND
    canvas.drawRRect(RoundedRectangle.makeXYWH(cx - width / 2f, cy - height / 2f, width, height, [3f]), painter.fillPaint)
    paragraph.paint(canvas, cx - width / 2f + paddingX, cy - height / 2f + paddingY)
}

function isArrowKind(kind: EdgeKind): boolean {
    return kind === EdgeKind.SolidArrow || kind === EdgeKind.DottedArrow || kind === EdgeKind.ThickArrow
}

function drawArrowhead(
    painter: DiagramPainter,
    canvas: CanvasBase,
    tipX: float,
    tipY: float,
    angle: float,
    size: float,
    color: int
): void {
    const paint = painter.markerPaint
    paint.mode = PaintMode.FILL
    paint.color = color
    const path = painter.path.rewind()
    path.moveTo(tipX, tipY)
    path.lineTo((tipX - size * Math.cos(angle - ARROW_ANGLE)).toFloat(), (tipY - size * Math.sin(angle - ARROW_ANGLE)).toFloat())
    path.lineTo((tipX - size * Math.cos(angle + ARROW_ANGLE)).toFloat(), (tipY - size * Math.sin(angle + ARROW_ANGLE)).toFloat())
    path.closePath()
    canvas.drawPath(path, paint)
}

function drawEndpointDot(
    painter: DiagramPainter,
    canvas: CanvasBase,
    centerX: float,
    centerY: float,
    radius: float,
    color: int
): void {
    const paint = painter.markerPaint
    paint.mode = PaintMode.FILL
    paint.color = color
    canvas.drawCircle(centerX, centerY, radius, paint)
}

function drawEndpointCross(
    painter: DiagramPainter,
    canvas: CanvasBase,
    centerX: float,
    centerY: float,
    radius: float,
    color: int
): void {
    const paint = painter.markerPaint
    paint.mode = PaintMode.STROKE
    paint.strokeWidth = 1.5f
    paint.color = color
    canvas.drawLine(centerX - radius, centerY - radius, centerX + radius, centerY + radius, paint)
    canvas.drawLine(centerX - radius, centerY + radius, centerX + radius, centerY - radius, paint)
}

function drawEdgeLabel(
    painter: DiagramPainter,
    canvas: CanvasBase,
    text: string,
    centerX: float,
    centerY: float,
    theme: DiagramTheme,
    fontCollection: FontCollection
): void {
    // Red label text on an opaque white pill, drawn in the second edge pass
    // so it sits IN FRONT of every line. The brand red reads against both the
    // white pill and any line that would otherwise cross it, and never
    // disappears into the dark edge stroke the way the theme's black did.
    const EDGE_LABEL_TEXT: int = 0xFFC4161D.toInt()
    const labelStyle = TextStyle.make()
    labelStyle.setFontSize(theme.fontSize * (theme.edgeLabelScale ?? 0.4f))
    labelStyle.setFontFamilies(Platform.defaultFontFamilies)
    labelStyle.setColor(EDGE_LABEL_TEXT)
    const builder = ParagraphBuilder.make(ParagraphStyle.make(), fontCollection)
    const paragraph = builder.pushStyle(labelStyle).addText(text).popStyle().build()
    builder.close()
    paragraph.layout(Infinity.toFloat())
    const paddingX: float = 6f
    const paddingY: float = 4f
    const width = paragraph.longestLine + paddingX * 2f
    const height = paragraph.height + paddingY * 2f
    painter.labelBackgroundPaint.color = 0xFFFFFFFF.toInt()
    canvas.drawRRect(RoundedRectangle.makeXYWH(centerX - width / 2f, centerY - height / 2f, width, height, [3f]), painter.labelBackgroundPaint)
    painter.strokePaint.color = EDGE_LABEL_TEXT
    painter.strokePaint.strokeWidth = 1f
    canvas.drawRRect(RoundedRectangle.makeXYWH(centerX - width / 2f, centerY - height / 2f, width, height, [3f]), painter.strokePaint)
    paragraph.paint(canvas, centerX - width / 2f + paddingX, centerY - height / 2f + paddingY)
}

function drawText(
    canvas: CanvasBase,
    text: string,
    centerX: float,
    centerY: float,
    theme: DiagramTheme,
    fontCollection: FontCollection
): void {
    const paragraph = buildLaidOutParagraph(text, theme, fontCollection)
    paragraph.paint(canvas, centerX - paragraph.longestLine / 2f, centerY - paragraph.height / 2f)
}

// Per-node icon color: the node's own override, else the theme's icon color,
// else the label color.
function iconPaintColor(node: PositionedNode, theme: DiagramTheme): int {
    if (node.iconColor !== undefined) return node.iconColor!
    if (theme.iconColor !== undefined) return theme.iconColor!
    return theme.textColor
}

// A parsed, origin-normalized icon path plus its natural size — the expensive
// part of icon drawing (native SVG parse + bounds + normalize) done once per
// distinct path spec instead of once per node per repaint. The module-level
// cache is a documented deviation from the no-module-mutable rule: write-once,
// idempotent, bounded by the distinct icon strings a process ever draws.
class CachedIconPath {
    readonly path: Path
    readonly width: float
    readonly height: float

    constructor(path: Path, width: float, height: float) {
        this.path = path
        this.width = width
        this.height = height
    }
}

let iconPathCache: Map<string, CachedIconPath> | undefined = undefined

function cachedIconPath(pathSpec: string): CachedIconPath | undefined {
    if (iconPathCache === undefined) iconPathCache = new Map<string, CachedIconPath>()
    const cache = iconPathCache!
    const existing = cache.get(pathSpec)
    if (existing !== undefined) return existing
    const path = Path.makeFromSVGString(pathSpec)
    if (path === undefined) return undefined
    const bounds = Rect.empty()
    path.getBounds(bounds)
    const boundsWidth = (bounds.right - bounds.left).toFloat()
    const boundsHeight = (bounds.bottom - bounds.top).toFloat()
    if (boundsWidth <= 0f || boundsHeight <= 0f) {
        path.close()
        return undefined
    }
    // Normalize to the origin at natural scale; per-draw sizing rides on the
    // canvas transform, so the cached path is never mutated by a draw.
    path.transform(makeTranslate(-bounds.left, -bounds.top), path, true)
    const cached = new CachedIconPath(path, boundsWidth, boundsHeight)
    cache.set(pathSpec, cached)
    return cached
}

// Draw a raw SVG path `d` string centred inside the `size`×`size` square whose
// top-left corner is (x, y). Paths come from `SvgIcons` with varied coordinate
// spaces, so scale by the path's own bounds (never a hardcoded 24×24).
function drawIcon(
    painter: DiagramPainter,
    canvas: CanvasBase,
    x: float,
    y: float,
    size: float,
    pathSpec: string,
    color: int
): void {
    const icon = cachedIconPath(pathSpec)
    if (icon === undefined) return
    const scale = Math.min(size / icon.width, size / icon.height).toFloat()
    const drawWidth = icon.width * scale
    const drawHeight = icon.height * scale
    painter.fillPaint.color = color
    canvas.save()
    canvas.translate(x + (size - drawWidth) / 2f, y + (size - drawHeight) / 2f)
    canvas.scale(scale, scale)
    canvas.drawPath(icon.path, painter.fillPaint)
    canvas.restore()
}

// One build + one layout per label per draw; callers read longestLine/height
// from the same instance instead of building a second paragraph to measure.
function buildLaidOutParagraph(text: string, theme: DiagramTheme, fontCollection: FontCollection, fontSize: float = theme.fontSize): Paragraph {
    const style = TextStyle.make()
    style.setFontSize(fontSize)
    style.setFontFamilies(Platform.defaultFontFamilies)
    style.setColor(theme.textColor)
    const builder = ParagraphBuilder.make(ParagraphStyle.make(), fontCollection)
    const paragraph = builder.pushStyle(style).addText(text).popStyle().build()
    builder.close()
    paragraph.layout(Infinity.toFloat())
    return paragraph
}
