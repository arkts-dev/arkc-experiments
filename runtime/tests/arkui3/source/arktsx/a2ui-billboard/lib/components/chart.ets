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
import { ComponentCommonOptions } from "arktsx.a2ui"
import { Container, SizePolicy } from "arktsx.ui"
import { Chart as PresoChart, ChartSeries, ChartType, parseChartType } from "arktsx.preso"

// The chart draws in a fixed-height band: as a stretched child of a content
// column it could collapse to 0 or push siblings off-screen.
const CHART_HEIGHT: int = 220

// Themed line/bar chart (preso Chart): billboard catalog accepts a plain
// {name, values[]} series list; colors come from the billboard theme.

function parseSeries(elem: jsonx.JsonElement): ChartSeries | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const nameElem = elem.tryGetElement("name")
    if (nameElem === undefined || nameElem.jsonType !== jsonx.JsonType.JsonString) return undefined
    const valuesElem = elem.tryGetElement("values")
    if (valuesElem === undefined || valuesElem.jsonType !== jsonx.JsonType.JsonArray) return undefined
    const series: ChartSeries = { name: nameElem.asString(), values: new Array<double>() }
    const arr = valuesElem.asArray()
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonNumber) series.values.push(arr[i].asDouble())
    }
    return series
}

export class BillboardChartOptions extends ComponentCommonOptions {
    type: string = "line"
    series: ChartSeries[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardChartOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardChartOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const typeElem = jsonElement.tryGetElement("type")
        if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString) options.type = typeElem.asString()
        const seriesElem = jsonElement.tryGetElement("series")
        if (seriesElem !== undefined && seriesElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = seriesElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const series = parseSeries(arr[i])
                if (series !== undefined) options.series.push(series)
            }
        }
        return options
    }
}

@memo
export function BillboardChart(options: BillboardChartOptions): void {
    // LLM-generated data must not kill the surface: preso's parser throws on
    // unknown type names — degrade to bar instead of failing the render.
    let type: ChartType = ChartType.Bar
    try { type = parseChartType(options.type) } catch (_) {}
    // Pin the axis floor at 0 for count-like data — the default pads 10% below
    // the data minimum, drawing a meaningless negative range. LLM-generated
    // series may be empty — seed the scan from the first actual value.
    let minValue: double = 0.0
    let hasValues = false
    for (const series of options.series) {
        for (const value of series.values) {
            if (!hasValues) {
                minValue = value
                hasValues = true
            } else if (value < minValue) {
                minValue = value
            }
        }
    }
    const axisFloor: double | undefined = minValue >= 0.0 ? 0.0 : undefined
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: CHART_HEIGHT,
    }) {
        PresoChart(options.series, type, axisFloor)
    }
}
