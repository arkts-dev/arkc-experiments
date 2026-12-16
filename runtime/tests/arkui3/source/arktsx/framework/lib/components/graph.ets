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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Color,
    roundedCorners
} from "../graphics"
import {
    Alignment,
    Container,
    Column,
    Row,
    SizePolicy,
    ScrollableColumn,
    Grid,
    GridDirection,
    OrientedFlowStyle,
    Indents,
    indents
} from "../layout"
import {
    HorizontalSpace
} from "./spacer"
import {
    AmbientTheme,
    Shapes,
    Styles,
    ThemeStyle
} from "../theme"
import {
    Text,
    TextStyle as ArkTextStyle,
    TextAlignment
} from "./text"
import {
    ImageByPathSVG
} from "./image"
import { CanvasCore } from "./canvas"
import {
    OnClick,
    OnPointerLeave,
    OnPointerMove,
    rememberHoveredState,
    UseStyle,
    Component
} from "./component"
import {
    Style
} from "./style"
import { FontLoader } from "../graphics/fonts"
import {
    Repeat
} from "arkui.incremental.runtime"
import {
    Canvas,
    ClipMode,
    Paint,
    Paragraph,
    ParagraphBuilder,
    ParagraphStyle,
    Path,
    PaintMode,
    PaintStrokeCap,
    PaintStrokeJoin,
    Platform,
    Point,
    Rectangle,
    RoundedRectangle,
    TextStyle
} from "arktsx.graphics"

/**
 * Computed geometry of the plotted area (internal — built in `drawSeriesGraph`).
 * `minX/maxX/minY/maxY` hold the data range after manual limits and padding are applied;
 * `scaleX/scaleY` are pixels-per-data-unit, derived from the canvas size.
 */
interface GlobalsData {
    minX: number
    maxX: number
    minY: number
    maxY: number
    scaleX: number
    scaleY: number
}

/** One plotted series: parallel x/y value arrays plus its display color and legend name. */
export interface SeriesData {
    /** Legend / summary label. */
    name: string
    /** X coordinates (e.g. timestamps or integer indices). */
    xValues: number[]
    /** Plotted Y values, parallel to `xValues`. */
    yValues: number[]
    /** Line, dot and area-fill color. */
    color: Color
}

export enum GraphMarkerPillPosition {
    Above = "above",
    Right = "right",
}

/** A point to emphasize on the chart: a bold dot with an optional label pill above it. */
export interface GraphMarker {
    /** Index of the series the point belongs to. */
    seriesIndex: int
    /** Index of the point within that series. */
    pointIndex: int
    /** Pre-formatted label text drawn in the pill (caller formats). */
    // @SuppressWarnings("optional-interface-property")
    label?: string
    /** Pill/dot color; defaults to the series color. */
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    /** Draw the colored pill behind the label (default true). */
    // @SuppressWarnings("optional-interface-property")
    showPill?: boolean
    /** Pill placement: "above" the point (default) or at the "right" edge of the plot. */
    // @SuppressWarnings("optional-interface-property")
    pillPosition?: GraphMarkerPillPosition
}

/**
 * Style options for `Graph` / `GraphWidget`. Inherits geometry and look fields from `Style`
 * (e.g. `width`, `height`, `backgroundColor`). All fields below are optional.
 */
export interface GraphStyle extends Style {
    /** Draw horizontal + vertical grid lines across the plot area. */
    // @SuppressWarnings("optional-interface-property")
    showGrid?: boolean
    /** Draw a dot at every data point. */
    // @SuppressWarnings("optional-interface-property")
    showDots?: boolean
    /** Render the legend row (color swatch + series name per series). */
    // @SuppressWarnings("optional-interface-property")
    showLegend?: boolean
    /** Plot-area insets for compact (sparkline) mode. */
    // @SuppressWarnings("optional-interface-property")
    compactIndents?: Indents
    /** TODO: implement!! Plot-area insets for full mode; `start` also reserves the Y-label rail width. */
    // @SuppressWarnings("optional-interface-property")
    viewIndents?: Indents
    /** Stroke width of the series line. */
    // @SuppressWarnings("optional-interface-property")
    lineStrokeWidth?: float
    /** Alpha (0–255) of the area fill drawn under the line in compact mode. */
    // @SuppressWarnings("optional-interface-property")
    areaFillAlpha?: int
    /** Color of grid lines and the chart border. */
    // @SuppressWarnings("optional-interface-property")
    gridColor?: Color
    /** Stroke width of grid lines. */
    // @SuppressWarnings("optional-interface-property")
    gridStrokeWidth?: float
    /** Component text style for the axis tick labels and titles. */
    // @SuppressWarnings("optional-interface-property")
    textStyle?: ArkTextStyle
    /** Stroke width of the chart border (left + bottom axis lines). */
    // @SuppressWarnings("optional-interface-property")
    borderStrokeWidth?: float
    /** Outer radius of data point dots. */
    // @SuppressWarnings("optional-interface-property")
    dotRadius?: float
    /** Inner (background-colored) radius of data point dots. */
    // @SuppressWarnings("optional-interface-property")
    dotCenterRadius?: float
    /** When set, render a single compact sparkline for `seriesData[showParticularIdx]`. */
    // @SuppressWarnings("optional-interface-property")
    showParticularIdx?: int
    /** Show numeric tick labels along both axes. Styled via `textStyle`, defaulting to gray 11px. */
    // @SuppressWarnings("optional-interface-property")
    showAxisLabels?: boolean
    /** Formatter for X-axis tick values (defaults to a plain number). */
    // @SuppressWarnings("optional-interface-property")
    xAxisFormatter?: (value: number) => string
    /** Formatter for Y-axis tick values (defaults to a plain number). */
    // @SuppressWarnings("optional-interface-property")
    yAxisFormatter?: (value: number) => string
    /** Axis title drawn under the X axis. */
    // @SuppressWarnings("optional-interface-property")
    xAxisLabel?: string
    /** Axis title for the Y axis, drawn horizontally above the chart (rotation deferred). */
    // @SuppressWarnings("optional-interface-property")
    yAxisLabel?: string
    /** Lower bound of the X range; defaults to the data minimum. */
    // @SuppressWarnings("optional-interface-property")
    xMin?: number
    /** Upper bound of the X range; defaults to the data maximum. */
    // @SuppressWarnings("optional-interface-property")
    xMax?: number
    /** Lower bound of the Y range; defaults to the (10%-padded) data minimum. */
    // @SuppressWarnings("optional-interface-property")
    yMin?: number
    /** Upper bound of the Y range; defaults to the (10%-padded) data maximum. */
    // @SuppressWarnings("optional-interface-property")
    yMax?: number
    /** Points to emphasize with a bold dot + label pill (see `GraphMarker`). */
    // @SuppressWarnings("optional-interface-property")
    markers?: GraphMarker[]
    /** Render bars (one category per point index) instead of line/area. */
    // @SuppressWarnings("optional-interface-property")
    bar?: boolean
    /** Bar mode: draw a value label pill centered above each bar top. */
    // @SuppressWarnings("optional-interface-property")
    showBarValues?: boolean
    /** Bar mode: formats the per-bar value label (caller formats). */
    // @SuppressWarnings("optional-interface-property")
    barValueFormatter?: (value: number) => string
}

@memo
function seriesData(
    name: string,
    xValue: (index: number) => number,
    yValue: (x: number) => number,
    count: number = 10
): SeriesData {
    const xValues: number[] = []
    const yValues: number[] = []
    for (let idx = 0; idx < count; idx++) {
        const x = xValue(idx)
        xValues.push(x)
        yValues.push(yValue(x))
    }
    return {
        name: name,
        xValues: xValues,
        yValues: yValues,
        color: Color.Red
    }
}

@memo
export function Graph(
    name: string,
    xValue: (index: number) => number,
    yValue: (x: number) => number,
    style: GraphStyle
): void {
    GraphWidget(
        [seriesData(name, xValue, yValue)],
        style,
    )
}

// Number of tick/grid segments — single source of truth shared by the layout rails and the canvas grid.
const TICKS: int = 5

interface Range {
    minX: number
    maxX: number
    minY: number
    maxY: number
}

/** Data range (min/max) with manual limits and the default 10% Y padding applied. Pure — no layout size. */
function computeRange(
    seriesData: SeriesData[],
    style: GraphStyle
): Range {
    let minX = Infinity
    let maxX = -Infinity
    let minY = Infinity
    let maxY = -Infinity
    for (const series of seriesData) {
        for (let i = 0; i < series.yValues.length; i++) {
            const x = series.xValues[i]
            const y = series.yValues[i]
            if (x < minX) minX = x
            if (x > maxX) maxX = x
            if (y < minY) minY = y
            if (y > maxY) maxY = y
        }
    }
    if (style.xMin !== undefined) minX = style.xMin!
    if (style.xMax !== undefined) maxX = style.xMax!
    if (style.yMin !== undefined || style.yMax !== undefined) {
        minY = style.yMin !== undefined ? style.yMin! : minY
        maxY = style.yMax !== undefined ? style.yMax! : maxY
    } else {
        const yRange = maxY - minY
        const yPadding = yRange * 0.1
        minY -= yPadding
        maxY += yPadding
    }
    return { minX: minX, maxX: maxX, minY: minY, maxY: maxY }
}

/** Y tick values, top -> bottom (i/TICKS). */
function yTicks(r: Range): number[] {
    const out: number[] = []
    for (let i = 0; i <= TICKS; i++) {
        out.push(r.maxY - (r.maxY - r.minY) * i / TICKS)
    }
    return out
}

/** X tick values, left -> right (i/TICKS). Empty when the X range is degenerate. */
function xTicks(r: Range): number[] {
    const range = r.maxX - r.minX
    if (range <= 0) return [] as number[]
    const step = range / TICKS
    const out: number[] = []
    for (let i = 0; i <= TICKS; i++) {
        out.push(r.minX + step * i)
    }
    return out
}

function pointInRange(x: number, y: number, r: Range): boolean {
    return x >= r.minX && x <= r.maxX && y >= r.minY && y <= r.maxY
}

function formatNumber(n: number): string {
    const abs = Math.abs(n)
    if (abs >= 10000) return (n / 1000).toFixed(1) + "K"
    if (abs >= 1) return n.toFixed(1)
    return n.toPrecision(3)
}

function makeParagraph(text: string, style: TextStyle): Paragraph {
    return ParagraphBuilder.make(ParagraphStyle.make(), FontLoader.fontCollection)
        .pushStyle(style)
        .addText(text)
        .popStyle()
        .build()
}

/**
 * General-purpose chart. Vector geometry (line/area, dots, grid, border) is drawn on the
 * canvas; all text (tick labels, axis title) is laid out as real components around it.
 * Compact mode (showParticularIdx) renders a single sparkline on the canvas only.
 */
@memo
export function GraphWidget(
    seriesData: SeriesData[],
    style: GraphStyle,
): void {
    Container(ThemeStyle("Graph")) {
        UseStyle(style)

        const index: int | undefined = style.showParticularIdx

        if (index !== undefined) {
            // Compact (sparkline) mode: canvas only, no rails, no labels.
            CanvasCore({}, (canvas: Canvas, rect: RoundedRectangle): void => {
                drawSeriesGraph(canvas, rect, seriesData, style, undefined)
            })
        } else {
            Column({
                color: Color.Transparent,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: 4,
            } as OrientedFlowStyle) {
                if (style.showLegend === true) {
                    Row({
                        contentGapStretched: true,
                        color: Color.Transparent
                    } as OrientedFlowStyle) {
                        UseStyle(ThemeStyle("Graph", "Description") as OrientedFlowStyle)
                        Repeat(seriesData.length, (index: int) => {
                            Row({
                                widthPolicy: SizePolicy.Wrapped,
                                heightPolicy: SizePolicy.Wrapped,
                                contentGap: AmbientTheme().spacing.md
                            }) {
                                Component(ThemeStyle("Graph", "Legend")) {
                                    UseStyle({ color: seriesData[index].color })
                                }
                                // The chart's own label style, not the app's `Text`
                                // sub-style. A legend is part of the chart: reading
                                // `Text/h4` meant any theme that overlays a `Text`
                                // builder — a2ui's, on a presentation theme —
                                // restyled the chart legend at the app's heading
                                // size, and the labels came out larger than the
                                // same chart's own title.
                                Text(seriesData[index].name, ThemeStyle("Graph", "LegendLabel") as ArkTextStyle)
                            }
                        })
                    }
                }

                const showLabels = style.showAxisLabels === true
                const range = computeRange(seriesData, style)
                const yFmt = style.yAxisFormatter ?? ((v: number) => formatNumber(v))
                const xFmt = style.xAxisFormatter ?? ((v: number) => formatNumber(v))
                const ys = showLabels ? yTicks(range) : [] as number[]
                const xs = showLabels ? xTicks(range) : [] as number[]
                const railWidth = 40
                const labelColor = style.textStyle !== undefined ? style.textStyle!.color : Color.Gray
                const labelFontSize = style.textStyle !== undefined ? style.textStyle!.fontSize : 11.0
                const yLabelStyle: ArkTextStyle = {
                    color: labelColor,
                    fontSize: labelFontSize,
                    textAlign: TextAlignment.End
                } as ArkTextStyle
                const xLabelStyle: ArkTextStyle = {
                    color: labelColor,
                    fontSize: labelFontSize,
                    textAlign: TextAlignment.Center
                } as ArkTextStyle

                // Chart row: Y-rail (its height matches the canvas) + canvas. Stretches to fill leftover height.
                Row({
                    color: Color.Transparent,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched
                } as OrientedFlowStyle) {
                    // Y axis title 
                    // @SuppressWarnings("implicit-truthiness")
                    if (style.yAxisLabel) {
                        Text(style.yAxisLabel!, {
                            color: labelColor,
                            fontSize: labelFontSize,
                            textAlign: TextAlignment.Center
                        } as ArkTextStyle)
                    }

                    if (showLabels) {
                        Column({
                            width: railWidth,
                            heightPolicy: SizePolicy.Stretched,
                            contentGapStretched: true,
                            padding: indents(0, 0, 6, 0),
                            color: Color.Transparent
                        } as OrientedFlowStyle) {
                            Repeat(ys.length, (i: int) => {
                                Text(yFmt(ys[i]), yLabelStyle)
                            })
                        }
                    }

                    CanvasCore({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        clippable: false
                    }, (canvas: Canvas, rect: RoundedRectangle): void => {
                        drawSeriesGraph(canvas, rect, seriesData, style, range)
                    })
                }

                // X-axis row: corner cell (matches the Y-rail width) + X-rail (width == canvas width).
                if (showLabels) {
                    Row({
                        color: Color.Transparent,
                        heightPolicy: SizePolicy.Wrapped,
                    } as OrientedFlowStyle) {
                        HorizontalSpace(railWidth)
                        Row({
                            color: Color.Transparent,
                            contentGapStretched: true,
                            padding: indents(0, 12, 0, 0),
                            heightPolicy: SizePolicy.Wrapped,
                        } as OrientedFlowStyle) {
                            Repeat(xs.length, (i: int) => {
                                Text(xFmt(xs[i]), xLabelStyle)
                            })
                        }
                    }
                }

                // X axis title (centered).
                // @SuppressWarnings("implicit-truthiness")
                if (style.xAxisLabel) {
                    Text(style.xAxisLabel!, {
                        color: labelColor,
                        fontSize: labelFontSize,
                        textAlign: TextAlignment.Center,
                        widthPolicy: SizePolicy.Stretched
                    } as ArkTextStyle)
                }
                // TODO: yAxisLabel rendering deferred — needs rotated Text (no rotation API yet).
            }
        }
    }
}

/**
 * Canvas draw: vector geometry only (line/area, dots, grid, border). No text.
 * `range` is precomputed by the caller (full mode); in compact mode it is computed inline.
 */
function drawSeriesGraph(
    canvas: Canvas,
    rect: RoundedRectangle,
    seriesData: SeriesData[],
    style: GraphStyle,
    range?: Range
): void {
    const width = rect.width
    const height = rect.height
    const index: int | undefined = style.showParticularIdx

    if (width <= 0 || height <= 0 || seriesData.length === 0) return

    // Plot area: compact insets into the lower half; full mode = whole canvas (rails carry the labels).
    let graphRect: Rectangle
    if (index !== undefined) {
        const margins = style.compactIndents ?? indents(8, 8, 8, 8)
        graphRect = Rectangle.makeLTRB(
            (rect.left + margins.start).toFloat(),
            (rect.top + margins.top).toFloat() + (height / 2f).toFloat(),
            (rect.right - margins.end).toFloat(),
            (rect.bottom - margins.bottom).toFloat()
        )
    } else {
        const endInset = 12
        graphRect = Rectangle.makeLTRB(rect.left, rect.top, (rect.right - endInset).toFloat(), rect.bottom)
    }
    if (graphRect.width <= 0 || graphRect.height <= 0) return

    const r = range ?? computeRange(seriesData, style)
    const globals: GlobalsData = {
        minX: r.minX,
        maxX: r.maxX,
        minY: r.minY,
        maxY: r.maxY,
        scaleX: 1,
        scaleY: 1
    }
    const xRange = r.maxX - r.minX
    globals.scaleX = xRange > 0 ? graphRect.width / xRange : 1.0
    globals.scaleY = (r.maxY - r.minY) > 0 ? graphRect.height / (r.maxY - r.minY) : 1.0

    const linePaint = Paint.make()
    linePaint.mode = PaintMode.STROKE
    linePaint.strokeCap = PaintStrokeCap.ROUND
    linePaint.strokeJoin = PaintStrokeJoin.ROUND
    linePaint.isAntiAlias = true

    const fillPaint = Paint.make()
    fillPaint.mode = PaintMode.FILL

    if (index !== undefined && index >= 0) {
        // compact sparkline
        linePaint.strokeWidth = style.lineStrokeWidth ?? 3
        linePaint.color = seriesData[0].color.value
        fillPaint.color = seriesData[0].color.withAlpha(style.areaFillAlpha ?? 40).value
        drawSeries(canvas, seriesData[index], graphRect, globals, linePaint, fillPaint)
        return
    }

    // Full mode: grid + border + series. Labels/titles are layout components, not drawn here.
    const gridPaint = Paint.make()
    gridPaint.color = style.gridColor ? style.gridColor!.value : Color.LightGray.value
    gridPaint.mode = PaintMode.STROKE
    gridPaint.strokeWidth = style.gridStrokeWidth ?? 1

    // Grid (H + V), at i/TICKS fractions of the plot area — same fractions as the layout rails.
    if (style.showGrid === true) {
        for (let i = 0; i <= TICKS; i++) {
            const y = (graphRect.top + graphRect.height * i.toFloat() / TICKS.toFloat()).toFloat()
            canvas.drawLine(graphRect.left, y, graphRect.right, y, gridPaint)
        }
        if (xRange > 0) {
            const step = xRange / TICKS
            for (let i = 0; i <= TICKS; i++) {
                const x = r.minX + step * i
                const xCoord = (graphRect.left + (x - r.minX) * globals.scaleX).toFloat()
                canvas.drawLine(xCoord, graphRect.top, xCoord, graphRect.bottom, gridPaint)
            }
        }
    }

    // Chart border (left + bottom axis lines).
    linePaint.color = style.gridColor ? style.gridColor!.value : Color.LightGray.value
    linePaint.strokeWidth = style.borderStrokeWidth ?? 1
    canvas.drawLine(graphRect.left, graphRect.top, graphRect.left, graphRect.bottom, linePaint)
    canvas.drawLine(graphRect.left, graphRect.bottom, graphRect.right, graphRect.bottom, linePaint)

    // Bar mode: one category per point index, grouped bars per series. Branches
    // before the line/area path — bars share the grid, border and axis rails
    // already laid out above, only the series geometry differs.
    if (style.bar === true) {
        canvas.save()
        canvas.clipRect(graphRect.left, graphRect.top, graphRect.right, graphRect.bottom, ClipMode.INTERSECT, true, false)
        drawBars(canvas, graphRect, seriesData, globals)
        canvas.restore()
        // Value pills drawn unclipped: a tall bar's label must be allowed to
        // sit above the plot's top gridline, not be sheared off by it.
        if (style.showBarValues === true) {
            drawBarValues(canvas, graphRect, seriesData, globals, style)
        }
        return
    }

    // Clip series to the plot area so out-of-range points (e.g. with manual limits) don't overflow.
    canvas.save()
    canvas.clipRect(
        graphRect.left,
        graphRect.top,
        graphRect.right,
        graphRect.bottom,
        ClipMode.INTERSECT,
        true,
        false
    )

    // Line/area: clipped to the plot frame (so out-of-range segments don't overflow).
    linePaint.strokeWidth = style.lineStrokeWidth ?? 3
    for (const series of seriesData) {
        if (series.yValues.length === 0) continue
        linePaint.color = series.color.value
        drawSeries(canvas, series, graphRect, globals, linePaint)
    }
    canvas.restore()

    // Overlay layer (after `restore()`, canvas is `clippable:false`): dots + markers are NOT clipped
    // to the plot frame and may overflow it. Points outside the visible range are filtered out.
    if (style.showDots === true) {
        for (const series of seriesData) {
            if (series.yValues.length === 0) continue
            fillPaint.color = series.color.value
            fillPaint.isAntiAlias = true
            for (let i = 0; i < series.yValues.length; i++) {
                if (!pointInRange(series.xValues[i], series.yValues[i], r)) continue
                const x = (graphRect.left + (series.xValues[i] - globals.minX) * globals.scaleX).toFloat()
                const y = (graphRect.bottom - (series.yValues[i] - globals.minY) * globals.scaleY).toFloat()
                canvas.drawCircle(x, y, style.dotRadius ?? 4, fillPaint)
            }
            fillPaint.color = style.backgroundColor ? style.backgroundColor!.value : Color.White.value
            for (let i = 0; i < series.yValues.length; i++) {
                if (!pointInRange(series.xValues[i], series.yValues[i], r)) continue
                const x = (graphRect.left + (series.xValues[i] - globals.minX) * globals.scaleX).toFloat()
                const y = (graphRect.bottom - (series.yValues[i] - globals.minY) * globals.scaleY).toFloat()
                canvas.drawCircle(x, y, style.dotCenterRadius ?? 2, fillPaint)
            }
        }
    }

    if (style.markers !== undefined && style.markers!.length > 0) {
        drawMarkers(canvas, graphRect, globals, seriesData, style, r)
    }
}

function drawSeries(
    canvas: Canvas,
    series: SeriesData,
    rect: Rectangle,
    globals: GlobalsData,
    linePaint: Paint,
    fillPaint?: Paint,
) {
    // TODO: support "bar" chart type — currently only line/area paths are drawn.
    // Line / Area chart - build path
    const linePath = Path.make()
    const areaPath = Path.make()

    const firstX = (rect.left + (series.xValues[0] - globals.minX) * globals.scaleX).toFloat()
    const firstY = (rect.bottom - (series.yValues[0] - globals.minY) * globals.scaleY).toFloat()
    linePath.moveTo(firstX, firstY)
    areaPath.moveTo(firstX, firstY)

    for (let i = 1; i < series.yValues.length; i++) {
        const x = (rect.left + (series.xValues[i] - globals.minX) * globals.scaleX).toFloat()
        const y = (rect.bottom - (series.yValues[i] - globals.minY) * globals.scaleY).toFloat()

        if (series.yValues.length > 2) {
            // Smooth cubic bezier for beautiful curves
            const prevX = (rect.left + (series.xValues[i - 1] - globals.minX) * globals.scaleX).toFloat()
            const prevY = (rect.bottom - (series.yValues[i - 1] - globals.minY) * globals.scaleY).toFloat()
            const cpx = ((prevX + x) / 2.0).toFloat()
            linePath.cubicTo(
                new Point(cpx, prevY),
                new Point(cpx, y),
                new Point(x, y)
            )
            areaPath.cubicTo(
                new Point(cpx, prevY),
                new Point(cpx, y),
                new Point(x, y)
            )
        } else {
            linePath.lineTo(x, y)
            areaPath.lineTo(x, y)
        }
    }

    // Draw area fill (gradient-like using transparency)
    if (fillPaint) {
        const lastX = (rect.left + (series.xValues[series.yValues.length - 1] - globals.minX) * globals.scaleX).toFloat()
        areaPath.lineTo(lastX, rect.bottom)
        areaPath.lineTo(firstX, rect.bottom)
        areaPath.closePath()

        canvas.drawPath(areaPath, fillPaint)
    }

    // Draw line
    canvas.drawPath(linePath, linePaint)
}

/** Draws grouped bars — one category per point index, each series a sub-bar; shares the line path's `globals`. */
function drawBars(
    canvas: Canvas,
    graphRect: Rectangle,
    seriesData: SeriesData[],
    globals: GlobalsData
): void {
    let pointCount: int = 0
    for (const series of seriesData) {
        if (series.yValues.length > pointCount) pointCount = series.yValues.length
    }
    if (pointCount <= 0 || seriesData.length === 0) return
    const fillPaint = Paint.make()
    fillPaint.mode = PaintMode.FILL
    fillPaint.isAntiAlias = true
    const groupWidth: float = graphRect.width / pointCount.toFloat()
    const innerBand: float = groupWidth * 0.7f
    const barWidth: float = innerBand / seriesData.length.toFloat()
    for (let si = 0; si < seriesData.length; si++) {
        const series = seriesData[si]
        fillPaint.color = series.color.value
        for (let i = 0; i < series.yValues.length; i++) {
            const groupLeft: float = graphRect.left + i.toFloat() * groupWidth
            const left: float = groupLeft + groupWidth * 0.15f + si.toFloat() * barWidth
            const top: float = (graphRect.bottom - (series.yValues[i] - globals.minY) * globals.scaleY).toFloat()
            canvas.drawRect(left, top, left + barWidth, graphRect.bottom, fillPaint)
        }
    }
}

/** Draws a value label pill above each bar top (bar mode, `showBarValues`). Mirrors the marker pill styling so bars and markers read as one system. */
function drawBarValues(
    canvas: Canvas,
    graphRect: Rectangle,
    seriesData: SeriesData[],
    globals: GlobalsData,
    style: GraphStyle
): void {
    let pointCount: int = 0
    for (const series of seriesData) {
        if (series.yValues.length > pointCount) pointCount = series.yValues.length
    }
    if (pointCount <= 0 || seriesData.length === 0) return
    const pillPaint = Paint.make()
    pillPaint.mode = PaintMode.FILL
    pillPaint.isAntiAlias = true
    const textStyle = TextStyle.make()
    // 13px: the value is the point of a bar chart at slide distance.
    textStyle.setFontSize(13)
    textStyle.setFontFamilies(Platform.defaultFontFamilies)
    const groupWidth: float = graphRect.width / pointCount.toFloat()
    const innerBand: float = groupWidth * 0.7f
    const barWidth: float = innerBand / seriesData.length.toFloat()
    for (let si = 0; si < seriesData.length; si++) {
        const series = seriesData[si]
        textStyle.color = Color.White.value
        for (let i = 0; i < series.yValues.length; i++) {
            const value = series.yValues[i]
            const label = style.barValueFormatter !== undefined ? style.barValueFormatter!(value) : value.toString()
            const groupLeft: float = graphRect.left + i.toFloat() * groupWidth
            const barLeft: float = groupLeft + groupWidth * 0.15f + si.toFloat() * barWidth
            const barTop: float = (graphRect.bottom - (value - globals.minY) * globals.scaleY).toFloat()
            const p = makeParagraph(label, textStyle).layout(Infinity.toFloat())
            const padX = 5
            const padY = 2
            const pillW: float = (p.longestLine + padX * 2).toFloat()
            const pillH: float = (p.height + padY * 2).toFloat()
            const pillLeft: float = (barLeft + barWidth / 2f - pillW / 2f).toFloat()
            const pillTop: float = (barTop - pillH - 4).toFloat()
            pillPaint.color = series.color.value
            canvas.drawRRect(RoundedRectangle.makeXYWH(pillLeft, pillTop, pillW, pillH, [pillH / 2f]), pillPaint)
            p.paint(canvas, (pillLeft + padX).toFloat(), (pillTop + padY).toFloat())
        }
    }
}

/** Draw point markers (bold dot + label pill above the point) outside the plot clip. */
function drawMarkers(
    canvas: Canvas,
    rect: Rectangle,
    globals: GlobalsData,
    seriesData: SeriesData[],
    style: GraphStyle,
    range: Range
): void {
    const markers = style.markers
    if (markers === undefined) return
    const dotPaint = Paint.make()
    dotPaint.mode = PaintMode.FILL
    dotPaint.isAntiAlias = true
    const textStyle = TextStyle.make()
    // 14px: marker labels are read at slide distance; 10px rendered illegible.
    textStyle.setFontSize(14)
    textStyle.setFontFamilies(Platform.defaultFontFamilies)
    const bgValue = style.backgroundColor !== undefined ? style.backgroundColor!.value : Color.White.value
    for (const m of markers) {
        if (m.seriesIndex < 0 || m.seriesIndex >= seriesData.length) continue
        const series = seriesData[m.seriesIndex]
        if (m.pointIndex < 0 || m.pointIndex >= series.yValues.length) continue
        if (!pointInRange(series.xValues[m.pointIndex], series.yValues[m.pointIndex], range)) continue
        const px = (rect.left + (series.xValues[m.pointIndex] - globals.minX) * globals.scaleX).toFloat()
        const py = (rect.bottom - (series.yValues[m.pointIndex] - globals.minY) * globals.scaleY).toFloat()
        const color = m.color !== undefined ? m.color! : series.color

        // Bold dot: colored outer ring + background-colored inner.
        dotPaint.color = color.value
        canvas.drawCircle(px, py, 6, dotPaint)
        dotPaint.color = bgValue
        canvas.drawCircle(px, py, 3, dotPaint)

        // Label pill above the point.
        if (m.label !== undefined) {
            const showPill = m.showPill !== false
            textStyle.color = showPill ? Color.White.value : color.value
            const p = makeParagraph(m.label!, textStyle).layout(Infinity.toFloat())
            const padX = 6
            const padY = 3
            const pillW: float = (p.longestLine + padX * 2).toFloat()
            const pillH: float = (p.height + padY * 2).toFloat()
            const atRight = m.pillPosition === GraphMarkerPillPosition.Right
            const pillLeft: float = atRight ? (rect.right - pillW - 4).toFloat() : (px - pillW / 2f).toFloat()
            const pillTop: float = atRight ? (py - pillH - 6).toFloat() : (py - pillH - 12).toFloat()
            if (showPill) {
                dotPaint.color = color.value
                canvas.drawRRect(RoundedRectangle.makeXYWH(pillLeft, pillTop, pillW, pillH, [pillH / 2f]), dotPaint)
            }
            p.paint(canvas, (pillLeft + padX).toFloat(), (pillTop + padY).toFloat())
        }
    }
}
