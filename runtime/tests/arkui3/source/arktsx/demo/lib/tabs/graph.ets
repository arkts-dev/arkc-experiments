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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Alignment,
    Column,
    Row,
    TextStyle as ArkTextStyle,
    CheckBox,
    Color,
    indents,
    OrientedFlowStyle,
    SizePolicy,
    ScrollableColumn,
    Graph,
    GraphWidget,
    SeriesData,
    GraphStyle,
    GraphMarker,
    GraphMarkerPillPosition,
    OnBoundsChange,
    ComponentBoundsChangedEvent,
    tr,
} from "arktsx.ui"
import { rememberMutableState, remember, Repeat } from "arkui.incremental.runtime"
import { Title, Title3 } from "../utils/headers"

// Shared text style used by the graph axis labels and titles.
function makeTextStyle(): ArkTextStyle {
    return { color: Color.Gray, fontSize: 11 } as ArkTextStyle
}

// Builds a SeriesData by sampling `fn` over integer x indices.
function makeSeries(
    name: string,
    fn: (x: number) => number,
    count: number,
    color: Color
): SeriesData {
    const xValues: number[] = []
    const yValues: number[] = []
    for (let i = 0; i < count; i++) {
        xValues.push(i)
        yValues.push(fn(i))
    }
    return {
        name: name,
        xValues: xValues,
        yValues: yValues,
        color: color
    }
}

@memo
export function TabGraph(): void {
    const showGrid = rememberMutableState<boolean>(true)
    const showDots = rememberMutableState<boolean>(true)
    const showAxis = rememberMutableState<boolean>(true)

    // Viewport width is used to size the side-by-side sparklines.
    const viewportWidth = rememberMutableState(0.0)

    // GraphWidget renders several series side by side, each with its own color.
    const series: SeriesData[] = remember(() => [
        makeSeries("sin", (x: number) => Math.sin(x * 0.4) * 40 + 50, 24, Color.Blue),
        makeSeries("cos", (x: number) => Math.cos(x * 0.4) * 40 + 50, 24, Color.Red),
        makeSeries("trend", (x: number) => 50 + x * 1.2, 24, Color.Green),
    ])

    Column({
        contentAlignment: Alignment.CenterTop,
        color: Color.Transparent,
        padding: indents(10, 0),
        contentGap: 10
    } as OrientedFlowStyle) {
        Title("graph-title")

        // Toggles that drive every chart below (fixed header above the scroll area).
        Row({
            contentGap: 16,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            CheckBox(showGrid.value, {
                text: showGrid.value ? tr("grid-on") : tr("grid-off"),
                onClick: () => { showGrid.value = !showGrid.value }
            })
            CheckBox(showDots.value, {
                text: showDots.value ? tr("dots-on") : tr("dots-off"),
                onClick: () => { showDots.value = !showDots.value }
            })
            CheckBox(showAxis.value, {
                text: showAxis.value ? tr("axis-on") : tr("axis-off"),
                onClick: () => { showAxis.value = !showAxis.value }
            })
        }

        // Scrollable charts area.
        ScrollableColumn({
            contentGap: 16,
            color: Color.Transparent,
            heightPolicy: SizePolicy.Stretched,
        }) {
            OnBoundsChange((e: ComponentBoundsChangedEvent) => {
                viewportWidth.value = e.width
            })

            // 1. Multi-series line chart.
            Title3("graph-multi-series")
            GraphWidget(series, {
                showGrid: showGrid.value,
                showDots: showDots.value,
                showAxisLabels: showAxis.value,
                showLegend: false,
                textStyle: makeTextStyle(),
                lineStrokeWidth: 3,
                gridColor: Color.LightGray,
                gridStrokeWidth: 1,
                borderStrokeWidth: 1,
                dotRadius: 4,
                dotCenterRadius: 2,
                backgroundColor: Color.White,
                height: 200,
                widthPolicy: SizePolicy.Stretched,
            } as GraphStyle)

            // 2. Manual data limits — zoom into a sub-range of the data.
            Title3("graph-manual-limits")
            GraphWidget(series, {
                showGrid: showGrid.value,
                showDots: showDots.value,
                showAxisLabels: showAxis.value,
                showLegend: false,
                xMin: 5,
                xMax: 18,
                yMin: -10,
                yMax: 110,
                textStyle: makeTextStyle(),
                lineStrokeWidth: 3,
                gridColor: Color.LightGray,
                borderStrokeWidth: 1,
                dotRadius: 4,
                dotCenterRadius: 2,
                backgroundColor: Color.White,
                height: 200,
                widthPolicy: SizePolicy.Stretched,
            } as GraphStyle)

            // 3. Numeric tick labels with custom formatters on both axes.
            Title3("graph-tick-labels")
            GraphWidget(
                [makeSeries("sin(x)", (x: number) => Math.sin(x * 0.5) * 50, 40, Color.Blue)],
                {
                    showGrid: showGrid.value,
                    showDots: showDots.value,
                    showAxisLabels: showAxis.value,
                    showLegend: false,
                    xAxisFormatter: (v: number) => `X=${v.toFixed(0)}`,
                    yAxisFormatter: (v: number) => v.toFixed(0),
                    textStyle: makeTextStyle(),
                    lineStrokeWidth: 2.5,
                    gridColor: Color.LightGray,
                    borderStrokeWidth: 1,
                    backgroundColor: Color.White,
                    height: 200,
                    widthPolicy: SizePolicy.Stretched,
                } as GraphStyle
            )

            // 4. Axis titles (xAxisLabel under the X axis, yAxisLabel rotated on the left).
            Title3("graph-axis-titles")
            GraphWidget(
                [makeSeries("sin(x)", (x: number) => Math.sin(x * 0.5) * 50, 40, Color.Blue)],
                {
                    showGrid: showGrid.value,
                    showDots: showDots.value,
                    showAxisLabels: showAxis.value,
                    showLegend: false,
                    xAxisLabel: "x",
                    yAxisLabel: "sin(x)",
                    textStyle: makeTextStyle(),
                    lineStrokeWidth: 2.5,
                    gridColor: Color.LightGray,
                    borderStrokeWidth: 1,
                    backgroundColor: Color.White,
                    height: 200,
                    widthPolicy: SizePolicy.Stretched,
                } as GraphStyle
            )

            // 5. Compact sparklines (showParticularIdx) with area fill (areaFillAlpha),
            //    laid out side by side in a Row.
            Title3("graph-sparklines")
            Row({ contentGap: 12, heightPolicy: SizePolicy.Wrapped }) {
                Repeat(series.length, (index: int) => {
                    GraphWidget([series[index]], {
                        showParticularIdx: 0,
                        compactIndents: indents(4, 4, 4, 4),
                        areaFillAlpha: 50,
                        lineStrokeWidth: 3,
                        showLegend: false,
                        showGrid: showGrid.value,
                        showDots: showDots.value,
                        showAxisLabels: showAxis.value,
                        width: Math.max(80, (viewportWidth.value - 24) / 3),
                        height: 120,
                        backgroundColor: Color.White,
                    } as GraphStyle)
                })
            }

            // 6. Single-series chart built with the Graph helper, with titles + tick labels.
            Title3("graph-single-series")
            Graph("x^2", (i: number) => i, (x: number) => x * x, {
                showGrid: showGrid.value,
                showDots: showDots.value,
                showAxisLabels: showAxis.value,
                showLegend: false,
                xAxisLabel: "x",
                yAxisLabel: "x^2",
                xAxisFormatter: (v: number) => v.toFixed(0),
                textStyle: makeTextStyle(),
                lineStrokeWidth: 3,
                gridColor: Color.LightGray,
                borderStrokeWidth: 1,
                dotRadius: 4,
                dotCenterRadius: 2,
                backgroundColor: Color.White,
                height: 200,
                widthPolicy: SizePolicy.Stretched,
            } as GraphStyle)

            // 7. Point markers: bold dot + label pill. "right" anchors the pill at the right edge,
            //    "above" (default) centers it over the point.
            Title3("graph-point-markers")
            GraphWidget(
                [makeSeries("sin", (x: number) => Math.sin(x * 0.4) * 40 + 50, 24, Color.Blue)],
                {
                    showGrid: showGrid.value,
                    showDots: showDots.value,
                    showAxisLabels: showAxis.value,
                    showLegend: false,
                    textStyle: makeTextStyle(),
                    lineStrokeWidth: 3,
                    gridColor: Color.LightGray,
                    borderStrokeWidth: 1,
                    backgroundColor: Color.White,
                    height: 200,
                    widthPolicy: SizePolicy.Stretched,
                    markers: [
                        { seriesIndex: 0, pointIndex: 23, label: tr("graph-marker-last"), color: Color.Blue, pillPosition: GraphMarkerPillPosition.Right } as GraphMarker,
                        { seriesIndex: 0, pointIndex: 12, label: tr("graph-marker-mid"), color: Color.Red } as GraphMarker
                    ]
                } as GraphStyle
            )
        }
    }
}
