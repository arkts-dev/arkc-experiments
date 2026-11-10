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
    Component,
    UseStyle,
    UseLayout,
    UseComponentInfo,
    SizePolicy,
    Text as ArkText,
    appendDefinedStyle,
    Style,
    ThemeStyle,
    Row as ArkRow,
    Alignment,
    OrientedFlowStyle,
    VerticalAlignment,
    HorizontalAlignment,
    Color,
    stroke
} from "arktsx.ui"
import { a2uiIdProps, CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { A2UIJustify, A2UIAlign, parseJustify, parseAlign, WeightedFlowLayout, A2UIDirection } from "./layout"

/**
 * Create OrientedFlowStyle for row with default style based on current scope theme,
 * plus additional styling.
 *
 * @param style - additional styling (e.g., content gap, alignments)
 * @returns row style
 */
@memo
function withRowStyle(
    style: Style
): OrientedFlowStyle {
    // apply scope theme
    let result: OrientedFlowStyle = ThemeStyle("Flow", "Row") as OrientedFlowStyle // standard themed style for Row
    // apply additional styling
    appendDefinedStyle(result, style)

    // Currently justify and align values are using in WeightedFlowLayout to layout Row component
    /**
    switch (justify) {
        case A2UIJustify.Start:
            result.contentHorizontalAlignment = HorizontalAlignment.Start
            break;
        case A2UIJustify.Center:
            result.contentHorizontalAlignment = HorizontalAlignment.Center
            break;
        case A2UIJustify.End:
            result.contentHorizontalAlignment = HorizontalAlignment.End
            break;
        case A2UIJustify.Stretch:
            result.contentGapStretched = true
            break;
        default:
            break;
    }
    switch (align) {
        case A2UIAlign.Start:
            result.contentVerticalAlignment = VerticalAlignment.Top
            break;
        case A2UIAlign.Center:
            result.contentVerticalAlignment = VerticalAlignment.Center
            break;
        case A2UIAlign.End:
            result.contentVerticalAlignment = VerticalAlignment.Bottom
            break;
        case A2UIAlign.Stretch:
            result.contentStretched = true
            break;
        default:
            break;
    }
    */

    return result
}

export class RowOptions extends CatalogComponentCommonOptions {
    /** Optional: Horizontal alignment of children */
    justify?: A2UIJustify = A2UIJustify.Start
    /** Optional: Vertical alignment of children */
    align?: A2UIAlign = A2UIAlign.Start
    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    // Note: children handled via content lambda, not in options

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): RowOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new RowOptions(commonOptions.id)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional justify field
        const justifyElem = jsonElement.tryGetElement("justify")
        if (justifyElem !== undefined && justifyElem.jsonType === jsonx.JsonType.JsonString) {
            options.justify = parseJustify(justifyElem.asString())
        }

        // Parse optional align field
        const alignElem = jsonElement.tryGetElement("align")
        if (alignElem !== undefined && alignElem.jsonType === jsonx.JsonType.JsonString) {
            options.align = parseAlign(alignElem.asString())
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function Row(
    options: RowOptions,
    @memo
    content: () => void
): void {
    ArkRow(
        withRowStyle({})
    ) {
        UseA2UIStyle(options)
        UseComponentInfo({ name: "Row", properties: a2uiIdProps(options.id) })
        UseLayout(new WeightedFlowLayout(
            A2UIDirection.Horizontal,
            options.justify ?? A2UIJustify.Start,
            options.align ?? A2UIAlign.Start,
            withRowStyle({}).contentGap ?? 8
        ))
        UseStyle({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
        })
        content()
    }
}
