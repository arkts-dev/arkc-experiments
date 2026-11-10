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
    Style,
    appendDefinedStyle,
    ThemeStyle,
    Column as ArkColumn,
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
 * Create OrientedFlowStyle for column with default style based on current scope theme,
 * plus additional styling.
 *
 * @param style - additional styling (e.g., content gap, alignments)
 * @returns OrientedFlowStyle for column
 */
@memo
function withColumnStyle(
    style: Style
): OrientedFlowStyle {
    // apply scope theme
    let result: OrientedFlowStyle = ThemeStyle("Flow", "Column") as OrientedFlowStyle // standard themed style for Column
    // apply additional styling
    appendDefinedStyle(result, style)
    
    // Currently justify and align values are using in WeightedFlowLayout to layout Column component
    /**
    switch (justify) {
        case A2UIJustify.Start:
            result.contentVerticalAlignment = VerticalAlignment.Top
            break;
        case A2UIJustify.Center:
            result.contentVerticalAlignment = VerticalAlignment.Center
            break;
        case A2UIJustify.End:
            result.contentVerticalAlignment = VerticalAlignment.Bottom
            break;
        case A2UIJustify.Stretch:
            result.contentGapStretched = true
            break;
        default:
            break;
    }
    switch (align) {
        case A2UIAlign.Start:
            result.contentHorizontalAlignment = HorizontalAlignment.Start
            break;
        case A2UIAlign.Center:
            result.contentHorizontalAlignment = HorizontalAlignment.Center
            break;
        case A2UIAlign.End:
            result.contentHorizontalAlignment = HorizontalAlignment.End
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

export class ColumnOptions extends CatalogComponentCommonOptions {
    /** Optional: Vertical alignment of children */
    justify?: A2UIJustify = A2UIJustify.Start
    /** Optional: Horizontal alignment of children */
    align?: A2UIAlign = A2UIAlign.Start

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    // Note: children handled via content lambda, not in options

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ColumnOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new ColumnOptions(commonOptions.id)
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
export function Column(
    options: ColumnOptions,
    @memo
    content: () => void
): void {
    ArkColumn(
        withColumnStyle({})
    ) {
        UseA2UIStyle(options)
        UseComponentInfo({ name: "Column", properties: a2uiIdProps(options.id) })
        UseLayout(new WeightedFlowLayout(
            A2UIDirection.Vertical,
            options.justify ?? A2UIJustify.Start,
            options.align ?? A2UIAlign.Start,
            withColumnStyle({}).contentGap ?? 2
        ))
        UseStyle({
            heightPolicy: SizePolicy.Wrapped,
            // The cross axis fills the parent. Wrapping it here means the column adopts
            // its widest child's width, so one oversized child — a hero image carrying a
            // pixel minimum, a Row that cannot wrap — widens the whole column past the
            // box it was given, and a parent that centers it pushes every sibling off the
            // left edge. It also lets two columns in the same card settle on different
            // widths from their own text, which is why sibling cards stop lining up.
            widthPolicy: SizePolicy.Stretched
        })
        content()
    }
}
