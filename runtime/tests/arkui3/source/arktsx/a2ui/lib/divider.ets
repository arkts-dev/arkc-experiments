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
    ThemeStyle,
    SizePolicy,
    Text as ArkText,
    Divider as ArkDivider,
    DividerAxis,
    DividerStyle,
    Color,
    appendDefinedStyle
} from "arktsx.ui"
import { CatalogComponentCommonOptions, UseA2UIStyle } from "./types"


/** Standalone enum parsing function */
export function parseDividerAxis(value: string): DividerAxis | undefined {
    switch (value.toLowerCase()) {
        case "horizontal": return DividerAxis.Horizontal
        case "vertical": return DividerAxis.Vertical
        default: return undefined
    }
}

export class DividerOptions extends CatalogComponentCommonOptions {
    /** Optional: Orientation of the divider */
    axis?: DividerAxis = DividerAxis.Horizontal

    constructor() {
        super()
        this.axis = DividerAxis.Horizontal
    }

    constructor(id: string, axis?: DividerAxis) {
        super(id)
        if (axis) this.axis = axis
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): DividerOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new DividerOptions(commonOptions.id)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional axis field
        const axisElem = jsonElement.tryGetElement("axis")
        if (axisElem !== undefined && axisElem.jsonType === jsonx.JsonType.JsonString) {
            options.axis = parseDividerAxis(axisElem.asString())
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

/**
 * Create Divider style with respect to current axis value and
 * default divider style based on current scope theme.
 * 
 * @param axis 
 * @returns 
 */
@memo
function withDividerStyle(
    axis?: DividerAxis
): DividerStyle {
    // apply scope theme
    const result: DividerStyle = ThemeStyle("Divider") as DividerStyle // standard themed style for Divider
    appendDefinedStyle(result, {
        axis: axis,
    } as DividerStyle)
    return result
}

@memo
export function Divider(options: DividerOptions): void {
    UseA2UIStyle(options)
    ArkDivider(withDividerStyle(
        options.axis
    ))
}
