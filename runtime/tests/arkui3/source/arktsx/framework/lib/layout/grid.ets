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
import { Component, UseLayout } from "../components/component"
import { Length, Lengths } from "../graphics/length"
import { ThemeStyle } from "../theme/theme"
import { AdaptiveMode, AdaptiveGridLayout } from "./gridAdaptiveMode"
import { GridLayout } from "./gridLayout"
import { GridDirection, orientationFromGridDirection } from "./gridDirection"
import { ScrollAdapter, UseScrollAdapter } from "./scrollAdapter"
import { Layout } from "./layout"

/*
A scrollable grid container that lays children out in rows and columns.

**Sizing caveat:** [GridStyle] extends [GridOptions], **not** [Style].
Standard geometry fields ([Style.width], [Style.height],
[Style.padding], [Style.widthSpec], [Style.heightSpec], ...) are silently
ignored on the [Grid] itself. To size a [Grid], either wrap it in a sized
[Container] / [Column] / [Row], or rely on its parent imposing bounds —
otherwise it collapses to its content's minimum size.

Configure column/row structure via [GridOptions.columns],
[GridOptions.columnsTemplate], [GridOptions.rowsTemplate],
[GridOptions.columnsGap], and [GridOptions.rowsGap].

See also: [GridStyle], [GridOptions], [ScrollAdapter]
*/
@memo
export function Grid(
    style: GridStyle,
    @memo
    content?: () => void
): void {
    Component(ThemeStyle("Container"), () => {
        UseGridLayout(style)
        content?.()
    })
}

export interface GridOptions<T extends ScrollAdapter> {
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
    adapter?: T
    // @SuppressWarnings("optional-interface-property")
    columnsAdaptive?: AdaptiveMode
    // @SuppressWarnings("optional-interface-property")
    rowsAdaptive?: AdaptiveMode
}

export interface GridStyle extends GridOptions<ScrollAdapter> {
}

@memo
export function UseGridLayout(style?: GridStyle): void {
    const adapter = style?.adapter
    const direction = style?.direction ?? GridDirection.Row
    const columns = getColumnLengths(style)
    const rows = getRowLengths(style)
    UseLayout(isAdaptive(style?.columnsAdaptive) || isAdaptive(style?.rowsAdaptive)
        ? AdaptiveGridLayout(direction, columns, rows, style?.columnsAdaptive ?? AdaptiveMode.Off, style?.rowsAdaptive ?? AdaptiveMode.Off, adapter)
        : GridLayout(direction, columns, rows, adapter))
    // @SuppressWarnings("implicit-truthiness")
    if (adapter) UseScrollAdapter(adapter, orientationFromGridDirection(direction))
}

@memo
export function getColumnLengths(options?: GridOptions<ScrollAdapter>): Lengths {
    const template = options?.columnsTemplate
    const count = options?.columns
    const gap = options?.columnsGap
    if (template !== undefined && template.length > 0) {
        const lengths = Lengths.parse(template)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = Length.dp(gap)
        return lengths
    }
    // @SuppressWarnings("implicit-truthiness")
    if (count) {
        const lengths = Lengths.createEqual(count)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = Length.dp(gap)
        return lengths
    }
    return Lengths.create()
}

@memo
export function getRowLengths(options?: GridOptions<ScrollAdapter>): Lengths {
    const template = options?.rowsTemplate
    const count = options?.rows
    const gap = options?.rowsGap
    if (template !== undefined && template.length > 0) {
        const lengths = Lengths.parse(template)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = Length.dp(gap)
        return lengths
    }
    // @SuppressWarnings("implicit-truthiness")
    if (count) {
        const lengths = Lengths.createEqual(count)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = Length.dp(gap)
        return lengths
    }
    return Lengths.create()
}

function isAdaptive(mode: AdaptiveMode = AdaptiveMode.Off): boolean {
    return mode !== AdaptiveMode.Off
}
