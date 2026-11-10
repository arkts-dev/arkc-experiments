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

/*
The cardkit grid, on the wire.

[CardGrid] divides its box into cells and puts one child in each; [CardText] is
the leaf that sizes itself to whatever cell it lands in. Everything else in the
catalog can be a child too — images, sliders and buttons already fill their box —
but only card text adapts its type to the cell, so it is the one leaf the
catalog needs to carry.

The grid has no height argument: it divides the box it is offered into square
cells and cuts them into one piece per child. See `cardkit/cardsplit.ets` for the
board and the cut.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember } from 'arkui.incremental.runtime'
import {
    AmbientThemeState,
    Color,
    resolveSvgRoleColor,
    TextAlignment,
    UseComponentInfo,
} from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    UseA2UIStyle,
} from "../types"
import { currentDynamicValueResolver } from "../state"
import { CardFill, CardGrid as KitCardGrid, CardGridStyle, CardText as KitCardText, CardTextStyle } from "./cardkit"
import { randomPool } from "./cardsplit"

function parseFill(value: string): CardFill | undefined {
    switch (value.toLowerCase()) {
        case "order": return CardFill.Order
        case "largest-first": return CardFill.LargestFirst
        default: return undefined
    }
}

function parseAlignment(value: string): TextAlignment | undefined {
    switch (value.toLowerCase()) {
        case "start": return TextAlignment.Start
        case "center": return TextAlignment.Center
        case "end": return TextAlignment.End
        default: return undefined
    }
}

/** Spans in reading order, as `[[columnSpan, rowSpan], ...]`. */
function parsePieces(element: jsonx.JsonElement): number[][] | undefined {
    if (element.jsonType !== jsonx.JsonType.JsonArray) return undefined
    const result: number[][] = []
    const entries = element.asArray()
    for (let index = 0; index < entries.length; index++) {
        const entry = entries[index]
        if (entry.jsonType !== jsonx.JsonType.JsonArray) return undefined
        const spans = entry.asArray()
        if (spans.length < 2) return undefined
        if (spans[0].jsonType !== jsonx.JsonType.JsonNumber || spans[1].jsonType !== jsonx.JsonType.JsonNumber) {
            return undefined
        }
        result.push([spans[0].asDouble(), spans[1].asDouble()])
    }
    return result.length > 0 ? result : undefined
}

export class CardGridOptions extends CatalogComponentCommonOptions {
    /** An explicit dissection as [columnSpan, rowSpan] pairs, reading order. */
    pieces?: number[][]
    /** An explicit board; otherwise drawn from the seed and the box. */
    columns?: number
    rows?: number
    /** "order" (default) or "largest-first". */
    fill?: CardFill
    /** Space between cells, in px. Default 4. */
    gap?: number

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardGridOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardGridOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const pieces = jsonElement.tryGetElement("pieces")
        if (pieces !== undefined) options.pieces = parsePieces(pieces)
        const columns = jsonElement.tryGetElement("columns")
        if (columns !== undefined && columns.jsonType === jsonx.JsonType.JsonNumber) {
            const value = columns.asDouble()
            if (value >= 1) options.columns = value
        }
        const rows = jsonElement.tryGetElement("rows")
        if (rows !== undefined && rows.jsonType === jsonx.JsonType.JsonNumber) {
            const value = rows.asDouble()
            if (value >= 1) options.rows = value
        }
        const fill = jsonElement.tryGetElement("fill")
        if (fill !== undefined && fill.jsonType === jsonx.JsonType.JsonString) {
            options.fill = parseFill(fill.asString())
        }
        const gap = jsonElement.tryGetElement("gap")
        if (gap !== undefined && gap.jsonType === jsonx.JsonType.JsonNumber) {
            const value = gap.asDouble()
            if (value >= 0) options.gap = value
        }
        return options
    }
}

@memo
export function CardGrid(options: CardGridOptions, @memo content?: () => void): void {
    // Drawn once per card and kept: the board and the cut vary from card to card,
    // and are fixed for this one across every re-measure there will be.
    const random: number[] = remember<number[]>(() => randomPool(96))
    KitCardGrid({
        pieces: options.pieces,
        columns: options.columns,
        rows: options.rows,
        fill: options.fill,
        random: random,
        gap: options.gap,
    } as CardGridStyle) {
        UseA2UIStyle(options)
        UseComponentInfo({ name: "CardGrid", properties: a2uiIdProps(options.id) })
        content?.()
    }
}

export class CardTextOptions extends CatalogComponentCommonOptions {
    /** Required: the string to draw. */
    text: DynamicString = ""
    /** Cap the wrapped line count; also gives the sizing pass a constraint. */
    maxLines?: number
    /** "start" (default), "center" or "end". */
    align?: TextAlignment
    /** An M3 role name for the ink — "on-primary-container", "on-surface", … */
    colorRole?: string

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardTextOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const text = jsonElement.tryGetElement("text")
        if (text === undefined) return undefined
        const parsed = DynamicParser.parseDynamicString(text)
        if (parsed === undefined) return undefined
        options.text = parsed
        const maxLines = jsonElement.tryGetElement("maxLines")
        if (maxLines !== undefined && maxLines.jsonType === jsonx.JsonType.JsonNumber) {
            const value = maxLines.asDouble()
            if (value >= 1) options.maxLines = value
        }
        const align = jsonElement.tryGetElement("align")
        if (align !== undefined && align.jsonType === jsonx.JsonType.JsonString) {
            options.align = parseAlignment(align.asString())
        }
        const colorRole = jsonElement.tryGetElement("colorRole")
        if (colorRole !== undefined && colorRole.jsonType === jsonx.JsonType.JsonString) {
            options.colorRole = colorRole.asString()
        }
        return options
    }
}

@memo
export function CardText(options: CardTextOptions, @memo content?: () => void): void {
    const resolver = currentDynamicValueResolver()
    const role = options.colorRole
    const colors = AmbientThemeState()?.value?.colors
    const ink: Color | undefined = (role === undefined || colors === undefined)
        ? undefined
        : resolveSvgRoleColor(role, colors)
    KitCardText(resolver.resolveDynamicString(options.text) ?? "", {
        maxLines: options.maxLines,
        textAlign: options.align,
        color: ink,
    } as CardTextStyle)
}
