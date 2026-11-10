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
    Orientation,
    Text as ArkText,
    appendDefinedStyle,
    Style,
    ScrollableColumn,
    ScrollableRow,
    ScrollableFlowStyle,
    HorizontalAlignment,
    VerticalAlignment,
    Color
} from "arktsx.ui"
import { CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { indents as indents } from "arktsx.ui";

export enum ListDirection {
    Vertical,
    Horizontal
}

export enum ListAlign {
    Start,
    Center,
    End,
    Stretch
}

/** Standalone enum parsing functions */
export function parseListDirection(value: string): ListDirection | undefined {
    switch (value.toLowerCase()) {
        case "vertical": return ListDirection.Vertical
        case "horizontal": return ListDirection.Horizontal
        default: return undefined
    }
}

export function parseListAlign(value: string): ListAlign | undefined {
    switch (value.toLowerCase()) {
        case "start": return ListAlign.Start
        case "center": return ListAlign.Center
        case "end": return ListAlign.End
        case "stretch": return ListAlign.Stretch
        default: return undefined
    }
}

export class ListOptions extends CatalogComponentCommonOptions {
    /** Optional: Direction of the list layout */
    direction?: ListDirection = ListDirection.Vertical
    /** Optional: Alignment of children */
    align?: ListAlign = ListAlign.Start

    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    // Note: children handled via content lambda, not in options

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ListOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new ListOptions(commonOptions.id)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional direction field
        const directionElem = jsonElement.tryGetElement("direction")
        if (directionElem !== undefined && directionElem.jsonType === jsonx.JsonType.JsonString) {
            options.direction = parseListDirection(directionElem.asString())
        }

        // Parse optional align field
        const alignElem = jsonElement.tryGetElement("align")
        if (alignElem !== undefined && alignElem.jsonType === jsonx.JsonType.JsonString) {
            options.align = parseListAlign(alignElem.asString())
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

/**
 * Create ScrollableFlowStyle with respect to direction, alignment, and
 * default scrollable style based on current scope theme.
 *
 * @param direction - vertical or horizontal scrolling direction
 * @param align - alignment of children within the scrollable container
 * @param style - additional styling
 * @returns scrollable style
 */
@memo
function withScrollableStyle(
    direction: ListDirection,
    align: ListAlign = ListAlign.Start,
    style: Style = {}
): ScrollableFlowStyle {
    // Apply themed scrollable style based on direction (vertical Column or horizontal Row)
    let result: ScrollableFlowStyle = ThemeStyle(
        "Scrollable",
        direction === ListDirection.Vertical
            ? "Column"
            : "Row"
    ) as ScrollableFlowStyle
    appendDefinedStyle(result, style)

    if (direction === ListDirection.Vertical) {
        switch (align) {
            case ListAlign.Start:
                result.contentHorizontalAlignment = HorizontalAlignment.Start
                break
            case ListAlign.Center:
                result.contentHorizontalAlignment = HorizontalAlignment.Center
                break
            case ListAlign.End:
                result.contentHorizontalAlignment = HorizontalAlignment.End
                break
            case ListAlign.Stretch:
                result.contentStretched = true
                break
        }
    } else {
        switch (align) {
            case ListAlign.Start:
                result.contentVerticalAlignment = VerticalAlignment.Top
                break
            case ListAlign.Center:
                result.contentVerticalAlignment = VerticalAlignment.Center
                break
            case ListAlign.End:
                result.contentVerticalAlignment = VerticalAlignment.Bottom
                break
            case ListAlign.Stretch:
                result.contentStretched = true
                break
        }
    }

    return result
}

@memo
export function List(
    options: ListOptions,
    @memo
    content?: () => void
): void {
    const direction = options.direction ?? ListDirection.Vertical
    if (direction === ListDirection.Vertical) {
        ScrollableColumn(
            withScrollableStyle(
                direction,
                options.align, {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }
            ), () => {
                UseA2UIStyle(options)
                content?.()
            })
    } else {
        ScrollableRow(
            withScrollableStyle(
                direction,
                options.align, {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }
            ), () => {
                UseA2UIStyle(options)
                content?.()
            })
    }
}