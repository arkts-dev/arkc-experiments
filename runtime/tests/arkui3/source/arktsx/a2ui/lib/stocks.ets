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
    Component,
    UseStyle,
    OnBoundsChange,
    Text,
    TextStyle as ArkUITextStyle,
    Row,
    Column,
    OrientedFlowStyle,
    SizePolicy,
    ThemeStyle,
    AmbientTheme,
    AmbientThemeState,
    ThemeStyleFrom,
    indents,
    Container,
    Color,
    LinearGradient,
    ComponentBoundsChangedEvent,
    GraphWidget,
    GraphStyle,
    GraphMarker,
    GraphMarkerPillPosition,
    SeriesData
} from "arktsx.ui"
import {
    memoize,
    rememberMutableState,
    Repeat
} from "arkui.incremental.runtime"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicStringList,
    Action,
    ActionParser
} from "./types"
import {
    currentDynamicValueResolver
} from "./state"

/**
 * A2UI Stocks component options.
 * Supports dynamic values for series data and chart appearance.
 *
 * Series data format: each string in series array is a JSON object:
 *   { "name": "AAPL", "color": "#FF0000", "values": [100, 105, 110, 108, 115], "timestamps": [1704067200, ...] }
 * If timestamps are omitted, sequential indices (0, 1, 2, ...) are used.
 */
export class StocksOptions extends CatalogComponentCommonOptions {
    description?: DynamicString
    /** Chart title */
    title?: DynamicString
    separate: boolean = false
    /** Array of series definitions as JSON strings */
    series: DynamicStringList
    /** Chart type: "line" (default), "area", "bar" */
    chartType?: DynamicString
    /** Show grid lines */
    showGrid?: boolean
    /** Show legend */
    showLegend?: boolean
    /** Show data point dots */
    showDots?: boolean
    /** Background color as hex string (default: dark theme) */
    backgroundColor?: DynamicString
    /** Grid line color as hex string */
    gridColor?: DynamicString
    /** Text color for labels as hex string */
    textColor?: DynamicString
    /** Interaction event handler */
    onInteraction?: Action

    constructor() {
        super()
        this.series = []
    }
    constructor(id: string = "", series: DynamicStringList = [] as string[]) {
        super(id)
        this.series = series
    }

    /** Parse from JSON element following A2UI schema */
    static fromJSON(jsonElement: jsonx.JsonElement): StocksOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Parse required series field - DynamicStringList
        const seriesElem = jsonElement.tryGetElement("series")
        if (seriesElem === undefined) {
            return undefined
        }
        const series = DynamicParser.parseDynamicStringList(seriesElem)
        if (series === undefined) {
            return undefined
        }

        const options = new StocksOptions(commonOptions.id, series)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional title field
        const titleElem = jsonElement.tryGetElement("title")
        if (titleElem !== undefined) {
            const title = DynamicParser.parseDynamicString(titleElem)
            if (title !== undefined) {
                options.title = title
            }
        }

        const descriptionElem = jsonElement.tryGetElement("description")
        if (descriptionElem !== undefined) {
            const description = DynamicParser.parseDynamicString(descriptionElem)
            if (description !== undefined) {
                options.description = description
            }
        }

        const separateElem = jsonElement.tryGetElement("separate")
        if (separateElem !== undefined && separateElem.jsonType === jsonx.JsonType.JsonTrue) {
            options.separate = true
        } else if (separateElem !== undefined && separateElem.jsonType === jsonx.JsonType.JsonFalse) {
            options.separate = false
        }

        // Parse optional chartType field
        const chartTypeElem = jsonElement.tryGetElement("chartType")
        if (chartTypeElem !== undefined) {
            const chartType = DynamicParser.parseDynamicString(chartTypeElem)
            if (chartType !== undefined) {
                options.chartType = chartType
            }
        }

        // Parse optional boolean fields
        const showGridElem = jsonElement.tryGetElement("showGrid")
        if (showGridElem !== undefined && showGridElem.jsonType === jsonx.JsonType.JsonTrue) {
            options.showGrid = true
        } else if (showGridElem !== undefined && showGridElem.jsonType === jsonx.JsonType.JsonFalse) {
            options.showGrid = false
        }

        const showLegendElem = jsonElement.tryGetElement("showLegend")
        if (showLegendElem !== undefined && showLegendElem.jsonType === jsonx.JsonType.JsonTrue) {
            options.showLegend = true
        } else if (showLegendElem !== undefined && showLegendElem.jsonType === jsonx.JsonType.JsonFalse) {
            options.showLegend = false
        }

        const showDotsElem = jsonElement.tryGetElement("showDots")
        if (showDotsElem !== undefined && showDotsElem.jsonType === jsonx.JsonType.JsonTrue) {
            options.showDots = true
        } else if (showDotsElem !== undefined && showDotsElem.jsonType === jsonx.JsonType.JsonFalse) {
            options.showDots = false
        }

        // Parse optional color fields
        const bgColorElem = jsonElement.tryGetElement("backgroundColor")
        if (bgColorElem !== undefined) {
            const bgColor = DynamicParser.parseDynamicString(bgColorElem)
            if (bgColor !== undefined) {
                options.backgroundColor = bgColor
            }
        }

        const gridColorElem = jsonElement.tryGetElement("gridColor")
        if (gridColorElem !== undefined) {
            const gridColor = DynamicParser.parseDynamicString(gridColorElem)
            if (gridColor !== undefined) {
                options.gridColor = gridColor
            }
        }

        const textColorElem = jsonElement.tryGetElement("textColor")
        if (textColorElem !== undefined) {
            const textColor = DynamicParser.parseDynamicString(textColorElem)
            if (textColor !== undefined) {
                options.textColor = textColor
            }
        }

        // Parse optional onInteraction field
        const onInteractionElem = jsonElement.tryGetElement("onInteraction")
        if (onInteractionElem !== undefined) {
            const action = ActionParser.parseAction(onInteractionElem)
            if (action !== undefined) {
                options.onInteraction = action
            }
        }

        return options
    }
}

// Default color palette for series
const SERIES_COLORS: Color[] = [
    Color.rgb(0, 180, 216),   // Cyan blue
    Color.rgb(255, 107, 107), // Coral red
    Color.rgb(78, 205, 96),   // Green
    Color.rgb(255, 190, 11),  // Amber
    Color.rgb(170, 120, 250), // Purple
    Color.rgb(255, 159, 67),  // Orange
    Color.rgb(0, 210, 160),   // Teal
]

function parseSeriesColor(colorStr: string | undefined, index: int): Color {
    return Color.parseSafely(colorStr) ?? SERIES_COLORS[index % SERIES_COLORS.length]
}

function parseSeriesFromStrings(seriesStrings: string[]): SeriesData[] {
    const result: SeriesData[] = []

    for (let i = 0; i < seriesStrings.length; i++) {
        try {
            const seriesElement = JSON.parseJsonElement(seriesStrings[i])
            if (seriesElement.jsonType !== jsonx.JsonType.JsonObject) continue

            // Parse name
            const nameElem = seriesElement.tryGetElement("name")
            let name = `Series ${i}`
            if (nameElem !== undefined && nameElem.jsonType === jsonx.JsonType.JsonString) {
                name = nameElem.asString()
            }

            // Parse color
            const colorElem = seriesElement.tryGetElement("color")
            let colorStr: string | undefined = undefined
            if (colorElem !== undefined && colorElem.jsonType === jsonx.JsonType.JsonString) {
                colorStr = colorElem.asString()
            }

            // Parse values array
            const valuesElem = seriesElement.tryGetElement("values")
            if (valuesElem === undefined || valuesElem.jsonType !== jsonx.JsonType.JsonArray) continue
            const valuesArr = valuesElem.asArray()
            const values: number[] = []
            for (let j = 0; j < valuesArr.length; j++) {
                const valElem = valuesArr[j]
                if (valElem.jsonType === jsonx.JsonType.JsonNumber) {
                    values.push(valElem.asDouble())
                } else if (valElem.jsonType === jsonx.JsonType.JsonString) {
                    const parsed = Number.parseFloat(valElem.asString())
                    if (!isNaN(parsed)) values.push(parsed)
                }
            }
            if (values.length === 0) continue

            // Parse timestamps array (optional, defaults to sequential indices)
            const timestamps: number[] = []
            const tsElem = seriesElement.tryGetElement("timestamps")
            if (tsElem !== undefined && tsElem.jsonType === jsonx.JsonType.JsonArray) {
                const tsArr = tsElem.asArray()
                for (let j = 0; j < tsArr.length; j++) {
                    const tElem = tsArr[j]
                    if (tElem.jsonType === jsonx.JsonType.JsonNumber) {
                        timestamps.push(tElem.asDouble())
                    } else if (tElem.jsonType === jsonx.JsonType.JsonString) {
                        const parsed = Number.parseFloat(tElem.asString())
                        if (!isNaN(parsed)) timestamps.push(parsed)
                    }
                }
            }
            // Fallback to sequential indices
            if (timestamps.length < values.length) {
                while (timestamps.length < values.length) {
                    timestamps.push(timestamps.length.toFloat())
                }
            }

            result.push({
                name,
                color: parseSeriesColor(colorStr, i),
                yValues: values,
                xValues: timestamps
            })
        } catch (e) {
            console.error("Failed to parse series JSON:", e)
        }
    }

    return result
}

// Value formatters for the stock chart axes (passed into the generic Graph as formatters).
function formatPrice(n: number): string {
    if (n >= 10000) return (n / 1000).toFixed(1) + "K"
    if (n >= 1000) return n.toFixed(0)
    if (n >= 100) return n.toFixed(1)
    return n.toPrecision(4)
}

function formatTimestamp(ts: number): string {
    // ts is in seconds; Date constructor expects milliseconds
    const d = new Date((ts * 1000).toLong())
    const month = ("0" + (d.getMonth() + 1)).slice(-2)
    const day = ("0" + d.getDate()).slice(-2)
    return month + "/" + day
}

function lastPointMarkers(seriesData: SeriesData[]): GraphMarker[] {
    const markers: GraphMarker[] = []
    for (let i: int = 0; i < seriesData.length; i++) {
        const s = seriesData[i]
        const n: int = s.yValues.length
        if (n === 0) continue
        markers.push({
            seriesIndex: i,
            pointIndex: n - 1,
            label: "$" + formatPrice(s.yValues[n - 1]),
            color: s.color,
            showPill: true,
            pillPosition: GraphMarkerPillPosition.Right
        } as GraphMarker)
    }
    return markers
}

function getLastChange(values: number[]): string {
    if (values.length < 2) return "0.00%"
    const first = values[0]
    const last = values[values.length - 1]
    const sign = last >= first ? "+" : ""
    const change = first !== 0 ? ((last - first) / first) * 100.0 : 0.0
    return sign + change.toFixed(2) + "%"
}

/**
 * A2UI Stocks chart component.
 * Composes the designer-approved card chrome (Title, Description, Legend, SummaryRow)
 * on top of the generic framework Graph component.
 */
@memo
export function Stocks(options: StocksOptions): void {
    const resolver = currentDynamicValueResolver()

    // Track viewport for reactive redraws
    const viewportWidth = rememberMutableState(0.0)
    const viewportHeight = rememberMutableState(0.0)

    Column(ThemeStyle("Stocks") as OrientedFlowStyle) {
        OnBoundsChange((e: ComponentBoundsChangedEvent) => {
            viewportWidth.value = e.width
            viewportHeight.value = e.height
        })

        const themeState = AmbientThemeState()
        // @SuppressWarnings("implicit-truthiness")
        const backgroundColorString = options.backgroundColor ? resolver.resolveDynamicString(options.backgroundColor!) : undefined
        // @SuppressWarnings("implicit-truthiness")
        const gridColorString = options.gridColor ? resolver.resolveDynamicString(options.gridColor!) : undefined
        // @SuppressWarnings("implicit-truthiness")
        const textColorString = options.textColor ? resolver.resolveDynamicString(options.textColor!) : undefined
        const title = options.title !== undefined ? (resolver.resolveDynamicString(options.title!) ?? "Untitled") : "Untitled"
        const description = options.description !== undefined ? (resolver.resolveDynamicString(options.description!) ?? "No description provided") : "No description provided"
        // Resolve series data
        // @SuppressWarnings("implicit-truthiness")
        const seriesStrings = options.series ? resolver.resolveDynamicStringList(options.series) : undefined

        Row(ThemeStyle("Stocks", "Description") as OrientedFlowStyle) {
            Text(title, ThemeStyle("Stocks", "Title") as ArkUITextStyle)
        }
        Row(ThemeStyle("Stocks", "Description") as OrientedFlowStyle) {
            Text(description, ThemeStyle("Text", "h4") as ArkUITextStyle)
        }

        // Parse series data from strings
        let seriesData: SeriesData[] = memoize(() => seriesStrings ? parseSeriesFromStrings(seriesStrings) : [] as SeriesData[])
        // Resolve optional values
        const showGrid = options.showGrid !== false
        const showDots = options.showDots !== false

        if (options.separate == true) {
            Row({
                color: Color.Transparent,
                height: viewportWidth.value / Math.min(seriesData.length, 3),
                contentGap: AmbientTheme().spacing.md
            }) {
                Repeat(Math.min(seriesData.length, 3).toInt(), (index: int) => {
                    Container(ThemeStyle("Stocks", "Separate")) {
                        let bgColor = Color.parseSafely(backgroundColorString) ?? themeState!.value.colors.background.primary
                        let gridCol = Color.parseSafely(gridColorString) ?? themeState!.value.colors.foreground.level2.withAlpha(50)
                        GraphWidget(
                            seriesData,
                            {
                                showParticularIdx: index,
                                height: viewportWidth.value / Math.min(seriesData.length, 3),
                                compactIndents: ThemeStyleFrom(themeState!.value, "Stocks", "Compact").padding ?? indents(2),
                                gradient: LinearGradient.makeForAngle(
                                    180,
                                    [seriesData[0].color.withAlpha(30), seriesData[0].color.withAlpha(0)],
                                    [0, 1]
                                ),
                                showGrid: showGrid,
                                showDots: showDots,
                                showLegend: false,
                                showAxisLabels: false,
                                gridColor: gridCol,
                                backgroundColor: bgColor
                            } as GraphStyle
                        )
                        Column(ThemeStyle("Stocks", "SummaryRow") as OrientedFlowStyle) {
                            Row({ color: Color.Transparent, heightPolicy: SizePolicy.Wrapped, contentGapStretched: true }) {
                                Text(seriesData[index].name, ThemeStyle("Text", "h3") as ArkUITextStyle) {
                                    UseStyle({ color: AmbientTheme().colors.foreground.level2 })
                                }
                                Text(getLastChange(seriesData[index].yValues), ThemeStyle("Text", "h5") as ArkUITextStyle) {
                                    UseStyle({ color: seriesData[0].color })
                                }
                            }
                            Row({ color: Color.Transparent, heightPolicy: SizePolicy.Wrapped }) {
                                Text(seriesData[index].yValues[seriesData[index].yValues.length - 1].toFixed(2), ThemeStyle("Text", "h2") as ArkUITextStyle) {
                                    UseStyle({ color: seriesData[0].color })
                                }
                            }
                        }
                    }
                })
            }
        } else {
            // Legend
            if (options.showLegend !== false) {
                Row({ contentGapStretched: true } as OrientedFlowStyle) {
                    UseStyle(ThemeStyle("Stocks", "Description") as OrientedFlowStyle)
                    Repeat(seriesData.length, (index: int) => {
                        Row({
                            color: Color.Transparent,
                            sizePolicy: SizePolicy.Wrapped,
                            contentGap: AmbientTheme().spacing.md
                        }) {
                            Component(ThemeStyle("Stocks", "Legend")) {
                                UseStyle({ color: seriesData[index].color })
                            }
                            Text(seriesData[index].name, ThemeStyle("Text", "h4") as ArkUITextStyle)
                        }
                    })
                }
            }
            Row(ThemeStyle("Stocks", "Description") as OrientedFlowStyle) {
                let bgColor = Color.parseSafely(backgroundColorString) ?? themeState!.value.colors.background.primary
                let gridCol = Color.parseSafely(gridColorString) ?? themeState!.value.colors.foreground.level2.withAlpha(50)
                let textCol = Color.parseSafely(textColorString) ?? themeState!.value.colors.foreground.level2
                GraphWidget(
                    seriesData,
                    {
                        height: viewportWidth.value * 0.5 > 200 ? 200 : viewportWidth.value * 0.5,
                        widthPolicy: SizePolicy.Stretched,
                        viewIndents: ThemeStyleFrom(themeState!.value, "Stocks", "View").padding ?? indents(52, 0, 0, 32),
                        showAxisLabels: true,
                        textStyle: { color: textCol, fontSize: 10 } as ArkUITextStyle,
                        xAxisFormatter: formatTimestamp,
                        yAxisFormatter: formatPrice,
                        showGrid: showGrid,
                        showDots: showDots,
                        showLegend: false,
                        gridColor: gridCol,
                        backgroundColor: bgColor,
                        markers: lastPointMarkers(seriesData)
                    } as GraphStyle
                )
            }
        }
    }
}
