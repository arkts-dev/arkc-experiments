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
import { LazyOrientedFlowStyle, LazyScrollableOptions } from "./LazyOptions"
import { GridDirection, orientationFromGridDirection } from "./gridDirection"
import { Orientation, SizePolicy } from "./policy"
import { Color } from "../graphics/color"
import { GridStyle } from "./grid"
import { LazyScrollAdapter } from "./LazyScrollAdapter"

export interface LazyScrollableGridStyle extends LazyOrientedFlowStyle {
    // @SuppressWarnings("optional-interface-property")
    columns?: number
    // @SuppressWarnings("optional-interface-property")
    columnsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    columnsGap?: number
    // @SuppressWarnings("optional-interface-property")
    rows?: number
    // @SuppressWarnings("optional-interface-property")
    rowsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    rowsGap?: number
    // @SuppressWarnings("optional-interface-property")
    direction?: GridDirection
    // @SuppressWarnings("optional-interface-property")
    columnsAdaptive?: number
    // @SuppressWarnings("optional-interface-property")
    rowsAdaptive?: number
}

export interface LazyGridStyle extends LazyOrientedFlowStyle {
    // @SuppressWarnings("optional-interface-property")
    columns?: number
    // @SuppressWarnings("optional-interface-property")
    columnsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    columnsGap?: number
    // @SuppressWarnings("optional-interface-property")
    rows?: number
    // @SuppressWarnings("optional-interface-property")
    rowsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    rowsGap?: number
    // @SuppressWarnings("optional-interface-property")
    direction?: GridDirection
    // @SuppressWarnings("optional-interface-property")
    columnsAdaptive?: number
    // @SuppressWarnings("optional-interface-property")
    rowsAdaptive?: number
}

export interface LazyGridOptions extends LazyScrollableOptions {
    // @SuppressWarnings("optional-interface-property")
    direction?: GridDirection
    // @SuppressWarnings("optional-interface-property")
    columns?: number
    // @SuppressWarnings("optional-interface-property")
    columnsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    columnsGap?: number
    // @SuppressWarnings("optional-interface-property")
    rows?: number
    // @SuppressWarnings("optional-interface-property")
    rowsTemplate?: string
    // @SuppressWarnings("optional-interface-property")
    rowsGap?: number
    // @SuppressWarnings("optional-interface-property")
    columnsAdaptive?: number
    // @SuppressWarnings("optional-interface-property")
    rowsAdaptive?: number
}

@memo
export function ensureOriented(style: LazyScrollableGridStyle): LazyScrollableGridStyle {
    if (style.orientation == undefined) {
        const merged: LazyScrollableGridStyle = {
            lazy: style.lazy,
            orientation: orientationFromGridDirection(style.direction ?? GridDirection.Row),
            columns: style.columns,
            columnsTemplate: style.columnsTemplate,
            columnsGap: style.columnsGap,
            rows: style.rows,
            rowsTemplate: style.rowsTemplate,
            rowsGap: style.rowsGap,
            direction: style.direction,
            columnsAdaptive: style.columnsAdaptive,
            rowsAdaptive: style.rowsAdaptive,
        }
        return merged
    }
    return style
}

@memo
export function lazyGridStyle(style: LazyScrollableGridStyle): LazyGridStyle {
    const direction = style.direction ?? GridDirection.Row
    const newStyle: LazyGridStyle = {
        lazy: style.lazy,
        columns: style.columns,
        columnsTemplate: style.columnsTemplate,
        columnsGap: style.columnsGap,
        rows: style.rows,
        rowsTemplate: style.rowsTemplate,
        rowsGap: style.rowsGap,
        direction: direction,
        columnsAdaptive: style.columnsAdaptive,
        rowsAdaptive: style.rowsAdaptive,
    }
    const orientation = orientationFromGridDirection(direction)
    if (orientation == Orientation.Vertical) {
        newStyle.heightPolicy = SizePolicy.Wrapped
        const itemSize = style.lazy?.itemSize
        if (itemSize) {
            newStyle.rowsTemplate = "" + itemSize.height
        }
    } else {
        newStyle.widthPolicy = SizePolicy.Wrapped
        const itemSize = style.lazy?.itemSize
        if (itemSize) {
            newStyle.columnsTemplate = "" + itemSize.width
        }
    }
    return newStyle
}
