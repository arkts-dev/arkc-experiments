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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    Color,
    Column,
    Container,
    GraphWidget,
    indents,
    SeriesData,
    SizePolicy,
} from "arktsx.ui"
import { SlideHeader } from "./slides"
import { currentSlideTheme, SlideTheme } from "./theme"

/** Charts for slides: `Chart`/`ChartSlide` compose the framework `Graph` plus its bar mode, themed by the slide theme. */

export enum ChartType {
    Line = 0,
    Bar = 1,
}

/** Maps a wire name to a [ChartType]; throws on unknown values (the agent-facing boundary). */
export function parseChartType(name: string): ChartType {
    switch (name) {
        case "line": return ChartType.Line
        case "bar": return ChartType.Bar
        default: throw new Error(`unknown chart type "${name}" (expected line or bar)`)
    }
}

/** One named series; `values` are the Y values, x is the point index. */
export interface ChartSeries {
    name: string
    values: Array<double>
}

// The framework `SeriesData` contract uses `number[]`; preso keeps its public
// `ChartSeries.values` as `Array<double>` and copies across here so the two
// boundaries stay explicit rather than relying on the double↔number alias.
function graphSeriesFor(series: Array<ChartSeries>, seriesColors: Array<Color>): Array<SeriesData> {
    const result = new Array<SeriesData>()
    for (let i = 0; i < series.length; i++) {
        const source = series[i].values
        const xValues: number[] = []
        const yValues: number[] = []
        for (let j = 0; j < source.length; j++) {
            xValues.push(j.toDouble())
            yValues.push(source[j])
        }
        result.push({
            name: series[i].name,
            xValues: xValues,
            yValues: yValues,
            color: seriesColors[i % seriesColors.length],
        })
    }
    return result
}

/**
 * A line or bar chart filling its parent, themed to the active slide theme.
 * `yMin` pins the axis floor (e.g. 0 for counts) instead of the padded data
 * minimum; bar charts default the floor to 0 — a bar drawn from the data
 * minimum would hide every category below it. `labels` name the x categories
 * (one per point index) instead of raw indices.
 */
@memo
/**
 * A chart in a slide body.
 *
 * The axis limits are the graph component's own (`GraphStyle.yMin`/`yMax`/
 * `xMin`/`xMax`), passed through. Setting `yMin`/`yMax` also suppresses the
 * default 10% padding above the data, which is what a caller wants when a bar's
 * value label would otherwise be clipped by the top of the plot.
 */
export function Chart(series: Array<ChartSeries>, type: ChartType = ChartType.Line, yMin?: double, labels?: Array<string>, showValues?: boolean, xAxisName?: string, yAxisName?: string, yMax?: double, xMin?: double, xMax?: double): void {
    const theme = currentSlideTheme()
    const graphSeries = graphSeriesFor(series, theme.seriesColors)
    const barFloor: double = 0.0
    const resolvedYMin: double | undefined = yMin !== undefined ? yMin : (type == ChartType.Bar ? barFloor : undefined)
    // @SuppressWarnings("redundant-non-null-assertion")
    const hasLabels = labels !== undefined && labels!.length > 0
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        GraphWidget(graphSeries, {
            showGrid: true,
            showDots: series.length == 1 && type == ChartType.Line,
            showLegend: series.length > 1,
            showAxisLabels: true,
            gridColor: theme.surfaceBorder,
            lineStrokeWidth: 3.0,
            bar: type == ChartType.Bar,
            yMin: resolvedYMin,
            yMax: yMax,
            xMin: xMin,
            xMax: xMax,
            showBarValues: showValues == true && type == ChartType.Bar,
            barValueFormatter: (value: number): string => formatChartValue(value),
            xAxisLabel: xAxisName,
            yAxisLabel: yAxisName,
            xAxisFormatter: hasLabels
                ? (value: number): string => {
                    const index = value.toInt()
                    // @SuppressWarnings("redundant-non-null-assertion")
                    return index >= 0 && index < labels!.length ? labels![index] : value.toInt().toString()
                }
                : (value: number): string => value.toInt().toString(),
        })
    }
}

/** Compact per-bar value: integers plain, fractions to one decimal. */
function formatChartValue(value: number): string {
    const rounded = Math.round(value)
    if (Math.abs(value - rounded.toDouble()) < 0.05) return rounded.toString()
    return value.toFixed(1)
}

/** Full-slide chart: themed background + optional header, then [Chart] fills the rest. */
@memo
export function ChartSlide(
    title: string,
    series: Array<ChartSeries>,
    type: ChartType = ChartType.Line,
    kicker: string = "",
    subtitle: string = "",
    labels?: Array<string>,
    showValues?: boolean,
    xAxisName?: string,
    yAxisName?: string,
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            SlideHeader(title, kicker, subtitle)
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Chart(series, type, undefined, labels, showValues, xAxisName, yAxisName)
            }
        }
    }
}
