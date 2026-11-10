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
    Column as ArkColumn,
    HorizontalAlignment,
    indents,
    Row as ArkRow,
    SizePolicy,
    UseStyle,
    VerticalAlignment,
} from "arktsx.ui"
import { ComponentCommonOptions } from "arktsx.a2ui"

// Billboard layout containers on framework primitives. They replace the
// extended-protocol Column/Row inside billboard surfaces, whose
// ThemeStyle("Flow", …) lookup demands style makers the signage themes don't
// carry — framework Column/Row are theme-agnostic (preso uses them bare).

export class BillboardColumnOptions extends ComponentCommonOptions {
    gap: double = 24.0
    padding: double = 0.0
    widthSpec: string = "100%"
    // Wrap by default: "100%" would make a NESTED Column resolve to SizePolicy.Stretched,
    // and a Stretched component measured inside a wrapped parent collapses to height 0
    // (layout/utils.ets getHeightForConstraints). Only the single top-level Column should
    // pass height:"100%" explicitly; everything nested must measure its own content.
    heightSpec: string = ""
    align: string = "start"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardColumnOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardColumnOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const gapElem = jsonElement.tryGetElement("gap")
        if (gapElem !== undefined && gapElem.jsonType === jsonx.JsonType.JsonNumber) options.gap = gapElem.asDouble()
        const paddingElem = jsonElement.tryGetElement("padding")
        if (paddingElem !== undefined && paddingElem.jsonType === jsonx.JsonType.JsonNumber) options.padding = paddingElem.asDouble()
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined) {
            // Both wire forms are accepted: the spec string ("100%") and the
            // bare number (270 — the grid's cell math), which the LLM emits
            // interchangeably. A number is a fixed px size (style.ets treats a
            // plain numeric spec as Fixed), so it maps onto the same field.
            if (widthElem.jsonType === jsonx.JsonType.JsonString) options.widthSpec = widthElem.asString()
            else if (widthElem.jsonType === jsonx.JsonType.JsonNumber) options.widthSpec = `${widthElem.asDouble()}`
        }
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined) {
            if (heightElem.jsonType === jsonx.JsonType.JsonString) options.heightSpec = heightElem.asString()
            else if (heightElem.jsonType === jsonx.JsonType.JsonNumber) options.heightSpec = `${heightElem.asDouble()}`
        }
        const alignElem = jsonElement.tryGetElement("align")
        if (alignElem !== undefined && alignElem.jsonType === jsonx.JsonType.JsonString) options.align = alignElem.asString()
        return options
    }
}

@memo
export function BillboardColumn(options: BillboardColumnOptions, @memo content?: () => void): void {
    const centered = options.align == "center"
    // Ternaries must not appear inside the flow-style literal — they break the
    // overload resolution (ESE0127); hoist to typed locals.
    const alignmentValue: Alignment = centered ? Alignment.Center : Alignment.LeftTop
    const horizontalValue: HorizontalAlignment = centered ? HorizontalAlignment.Center : HorizontalAlignment.Start
    const gapValue: int = options.gap.toInt()
    // Columns wrap their height unless an explicit spec is given — the same
    // rule as BillboardRow. A nested height:"100%" resolves to Stretched and
    // measures 0 inside a wrapped parent, collapsing the column.
    if (options.heightSpec.length > 0) {
        ArkColumn({
            contentGap: gapValue,
            widthSpec: options.widthSpec,
            heightSpec: options.heightSpec,
            alignment: alignmentValue,
            contentHorizontalAlignment: horizontalValue,
        }) {
            // A fixed-height band clips: over-budget content then cuts at the
            // band's edge instead of painting over the band below (the marquee,
            // the next slide section). indents(0) is a no-op, so one addend
            // carries both the padding and the clip flag.
            UseStyle({ padding: indents(options.padding.toInt()), clippable: true })
            content?.()
        }
    } else {
        ArkColumn({
            contentGap: gapValue,
            widthSpec: options.widthSpec,
            heightPolicy: SizePolicy.Wrapped,
            alignment: alignmentValue,
            contentHorizontalAlignment: horizontalValue,
        }) {
            if (options.padding > 0) {
                UseStyle({ padding: indents(options.padding.toInt()) })
            }
            content?.()
        }
    }
}

export class BillboardRowOptions extends ComponentCommonOptions {
    gap: double = 24.0
    padding: double = 0.0
    widthSpec: string = "100%"
    heightSpec: string = ""
    align: string = "center"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardRowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardRowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const gapElem = jsonElement.tryGetElement("gap")
        if (gapElem !== undefined && gapElem.jsonType === jsonx.JsonType.JsonNumber) options.gap = gapElem.asDouble()
        const paddingElem = jsonElement.tryGetElement("padding")
        if (paddingElem !== undefined && paddingElem.jsonType === jsonx.JsonType.JsonNumber) options.padding = paddingElem.asDouble()
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined) {
            // Same two wire forms as BillboardColumnOptions: spec string or
            // bare fixed-px number.
            if (widthElem.jsonType === jsonx.JsonType.JsonString) options.widthSpec = widthElem.asString()
            else if (widthElem.jsonType === jsonx.JsonType.JsonNumber) options.widthSpec = `${widthElem.asDouble()}`
        }
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined) {
            if (heightElem.jsonType === jsonx.JsonType.JsonString) options.heightSpec = heightElem.asString()
            else if (heightElem.jsonType === jsonx.JsonType.JsonNumber) options.heightSpec = `${heightElem.asDouble()}`
        }
        const alignElem = jsonElement.tryGetElement("align")
        if (alignElem !== undefined && alignElem.jsonType === jsonx.JsonType.JsonString) options.align = alignElem.asString()
        return options
    }
}

@memo
export function BillboardRow(options: BillboardRowOptions, @memo content?: () => void): void {
    const centered = options.align != "start"
    const verticalValue: VerticalAlignment = centered ? VerticalAlignment.Center : VerticalAlignment.Top
    const gapValue: int = options.gap.toInt()
    // Rows wrap their height unless an explicit spec is given (the fixed
    // default would measure 0 and swallow the children).
    if (options.heightSpec.length > 0) {
        ArkRow({
            contentGap: gapValue,
            widthSpec: options.widthSpec,
            heightSpec: options.heightSpec,
            verticalAlignment: verticalValue,
        }) {
            // Same clip-at-the-band-edge contract as the fixed BillboardColumn.
            UseStyle({ padding: indents(options.padding.toInt()), clippable: true })
            content?.()
        }
    } else {
        ArkRow({
            contentGap: gapValue,
            widthSpec: options.widthSpec,
            heightPolicy: SizePolicy.Wrapped,
            verticalAlignment: verticalValue,
        }) {
            if (options.padding > 0) {
                UseStyle({ padding: indents(options.padding.toInt()) })
            }
            content?.()
        }
    }
}
