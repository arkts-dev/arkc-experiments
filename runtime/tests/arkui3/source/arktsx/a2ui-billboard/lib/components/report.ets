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
import {
    FigureColumns,
    FigureColumn,
    MilestoneData,
    NumberedPoint,
    NumberedPoints,
    ScreenshotWall,
    Takeaway,
    Timeline,
    milestonesFromData,
} from "arktsx.preso"

// Status-report blocks wrapping preso's report kit (report.ets/timeline.ets/
// dense.ets): milestone timelines, screenshot walls, figure columns, takeaways,
// and numbered points — the vocabulary of project-status signage. The billboard
// density theme scales them for reading at distance.

/** One milestone in the wire schema — status is the wire name (done/current/planned). */
export class MilestoneSpec {
    date: string = ""
    label: string = ""
    status: string = "planned"
}

function parseMilestoneSpec(elem: jsonx.JsonElement): MilestoneSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new MilestoneSpec()
    const dateElem = elem.tryGetElement("date")
    if (dateElem !== undefined && dateElem.jsonType === jsonx.JsonType.JsonString) spec.date = dateElem.asString()
    const labelElem = elem.tryGetElement("label")
    if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) spec.label = labelElem.asString()
    const statusElem = elem.tryGetElement("status")
    if (statusElem !== undefined && statusElem.jsonType === jsonx.JsonType.JsonString) spec.status = statusElem.asString()
    return spec
}

export class BillboardTimelineOptions extends ComponentCommonOptions {
    milestones: MilestoneSpec[] = []
    size: int = 0
    chipHeight: int = 0
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTimelineOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTimelineOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const milestonesElem = jsonElement.tryGetElement("milestones")
        if (milestonesElem !== undefined && milestonesElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = milestonesElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseMilestoneSpec(arr[i])
                if (spec !== undefined) options.milestones.push(spec)
            }
        }
        const sizeElem = jsonElement.tryGetElement("size")
        if (sizeElem !== undefined && sizeElem.jsonType === jsonx.JsonType.JsonNumber) options.size = sizeElem.tryAsLong()?.toInt() ?? 0
        const chipElem = jsonElement.tryGetElement("chipHeight")
        if (chipElem !== undefined && chipElem.jsonType === jsonx.JsonType.JsonNumber) options.chipHeight = chipElem.tryAsLong()?.toInt() ?? 0
        return options
    }
}

@memo
export function BillboardTimeline(options: BillboardTimelineOptions): void {
    // Wire specs → preso milestones. Unknown status names degrade to planned
    // instead of throwing — LLM-generated data must not kill the surface.
    const data: MilestoneData[] = []
    for (let i = 0; i < options.milestones.length; i++) {
        const spec = options.milestones[i]
        const status = spec.status === "done" || spec.status === "current" ? spec.status : "planned"
        data.push({ date: spec.date, label: spec.label, status: status })
    }
    Timeline(milestonesFromData(data), options.size, options.chipHeight)
}

export class BillboardScreenshotWallOptions extends ComponentCommonOptions {
    urls: string[] = []
    itemWidth: int = 240
    itemHeight: int = 360
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardScreenshotWallOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardScreenshotWallOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const urlsElem = jsonElement.tryGetElement("urls")
        if (urlsElem !== undefined && urlsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = urlsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.urls.push(arr[i].asString())
            }
        }
        const widthElem = jsonElement.tryGetElement("itemWidth")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) options.itemWidth = widthElem.tryAsLong()?.toInt() ?? 240
        const heightElem = jsonElement.tryGetElement("itemHeight")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) options.itemHeight = heightElem.tryAsLong()?.toInt() ?? 360
        return options
    }
}

@memo
export function BillboardScreenshotWall(options: BillboardScreenshotWallOptions): void {
    ScreenshotWall(options.urls, options.itemWidth, options.itemHeight)
}

/** One caption column of a FigureColumns in the wire schema. */
export class FigureColumnSpec {
    chip: string = ""
    title: string = ""
    lines: string[] = []
}

function parseFigureColumnSpec(elem: jsonx.JsonElement): FigureColumnSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new FigureColumnSpec()
    const chipElem = elem.tryGetElement("chip")
    if (chipElem !== undefined && chipElem.jsonType === jsonx.JsonType.JsonString) spec.chip = chipElem.asString()
    const titleElem = elem.tryGetElement("title")
    if (titleElem !== undefined && titleElem.jsonType === jsonx.JsonType.JsonString) spec.title = titleElem.asString()
    const linesElem = elem.tryGetElement("lines")
    if (linesElem !== undefined && linesElem.jsonType === jsonx.JsonType.JsonArray) {
        const arr = linesElem.asArray()
        for (let i = 0; i < arr.length; i++) {
            if (arr[i].jsonType === jsonx.JsonType.JsonString) spec.lines.push(arr[i].asString())
        }
    }
    return spec
}

export class BillboardFigureColumnsOptions extends ComponentCommonOptions {
    figure: string = ""
    bandHeight: int = 0
    columns: FigureColumnSpec[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardFigureColumnsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardFigureColumnsOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const figureElem = jsonElement.tryGetElement("figure")
        if (figureElem !== undefined && figureElem.jsonType === jsonx.JsonType.JsonString) options.figure = figureElem.asString()
        const bandElem = jsonElement.tryGetElement("bandHeight")
        if (bandElem !== undefined && bandElem.jsonType === jsonx.JsonType.JsonNumber) options.bandHeight = bandElem.tryAsLong()?.toInt() ?? 0
        const columnsElem = jsonElement.tryGetElement("columns")
        if (columnsElem !== undefined && columnsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = columnsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseFigureColumnSpec(arr[i])
                if (spec !== undefined) options.columns.push(spec)
            }
        }
        return options
    }
}

@memo
export function BillboardFigureColumns(options: BillboardFigureColumnsOptions): void {
    const columns: FigureColumn[] = []
    for (let i = 0; i < options.columns.length; i++) {
        const spec = options.columns[i]
        columns.push({ chip: spec.chip, title: spec.title, lines: spec.lines })
    }
    FigureColumns(options.figure, options.bandHeight, columns)
}

export class BillboardTakeawayOptions extends ComponentCommonOptions {
    lead: string = ""
    lines: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTakeawayOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTakeawayOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const leadElem = jsonElement.tryGetElement("lead")
        if (leadElem !== undefined && leadElem.jsonType === jsonx.JsonType.JsonString) options.lead = leadElem.asString()
        const linesElem = jsonElement.tryGetElement("lines")
        if (linesElem !== undefined && linesElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = linesElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.lines.push(arr[i].asString())
            }
        }
        return options
    }
}

@memo
export function BillboardTakeaway(options: BillboardTakeawayOptions): void {
    Takeaway(options.lead, options.lines)
}

/** One numbered point in the wire schema. */
export class NumberedPointSpec {
    title: string = ""
    body: string = ""
}

function parseNumberedPointSpec(elem: jsonx.JsonElement): NumberedPointSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new NumberedPointSpec()
    const titleElem = elem.tryGetElement("title")
    if (titleElem !== undefined && titleElem.jsonType === jsonx.JsonType.JsonString) spec.title = titleElem.asString()
    const bodyElem = elem.tryGetElement("body")
    if (bodyElem !== undefined && bodyElem.jsonType === jsonx.JsonType.JsonString) spec.body = bodyElem.asString()
    return spec
}

export class BillboardNumberedPointsOptions extends ComponentCommonOptions {
    points: NumberedPointSpec[] = []
    columns: int = 1
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardNumberedPointsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardNumberedPointsOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const pointsElem = jsonElement.tryGetElement("points")
        if (pointsElem !== undefined && pointsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = pointsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseNumberedPointSpec(arr[i])
                if (spec !== undefined) options.points.push(spec)
            }
        }
        const columnsElem = jsonElement.tryGetElement("columns")
        if (columnsElem !== undefined && columnsElem.jsonType === jsonx.JsonType.JsonNumber) {
            const columns = columnsElem.tryAsLong()?.toInt() ?? 1
            if (columns >= 1 && columns <= 4) options.columns = columns
        }
        return options
    }
}

@memo
export function BillboardNumberedPoints(options: BillboardNumberedPointsOptions): void {
    const points: NumberedPoint[] = []
    for (let i = 0; i < options.points.length; i++) {
        const spec = options.points[i]
        points.push({ title: spec.title, body: spec.body })
    }
    NumberedPoints(points, 0, 0, options.columns)
}
