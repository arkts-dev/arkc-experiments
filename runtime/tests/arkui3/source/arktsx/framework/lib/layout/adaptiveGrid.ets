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
import { Component, UseComponentInfo, UseLayout, UseStyle } from "../components/component"
import { Length, Lengths } from "../graphics/length"
import { ThemeStyle } from "../theme/theme"
import { AdaptiveGridLayout, AdaptiveMode } from "./gridAdaptiveMode"
import { GridDirection, isVerticalGridDirection, orientationFromGridDirection } from "./gridDirection"
import { SizePolicy } from "./policy"
import { ScrollAdapter, UseScrollAdapter } from "./scrollAdapter"
import type { Style } from "../components/style"

/*
A grid that fits as many cells per line as the available space allows:
[AdaptiveGridStyle.minCellWidth] is a per-cell lower bound, and each measure
picks the largest column count that fits (capped by the child count), then
distributes leftover space evenly — e.g. width 500, minCellWidth 160, gap 8
gives 3 columns of ~161.3. Rows auto-size to their tallest cell; the grid
wraps its height around content, or scrolls with [AdaptiveGridStyle.adapter].
Horizontal directions swap the roles ([minCellHeight] adapts the row count).
Standard geometry fields are honored on the component; a [SizePolicy.Wrapped]
cross-axis policy disables adaptation. [GridItem] children join cells
(first-fit into the earliest free region, auto tracks grow to fit spans).
See also: [Grid], [GridItem], [AdaptiveMode]
*/
@memo
export function AdaptiveGrid(
    style: AdaptiveGridStyle,
    @memo
    content?: () => void
): void {
    Component(ThemeStyle("Container"), () => {
        UseComponentInfo({ name: "AdaptiveGrid" })
        UseAdaptiveGridLayout(style)
        UseStyle(style)
        content?.()
    })
}

export interface AdaptiveGridStyle extends Style {
    /** Minimum cell width in pixels; required for vertical directions,
        drives how many columns fit. */
    // @SuppressWarnings("optional-interface-property")
    minCellWidth?: number
    /** Minimum cell height in pixels; required for horizontal directions,
        drives how many rows fit. */
    // @SuppressWarnings("optional-interface-property")
    minCellHeight?: number
    /** Horizontal gap between columns. Default: 0. */
    // @SuppressWarnings("optional-interface-property")
    columnsGap?: number
    /** Vertical gap between rows. Default: 0. */
    // @SuppressWarnings("optional-interface-property")
    rowsGap?: number
    /** Flow direction. Default: [GridDirection.Row] (a vertical grid). */
    // @SuppressWarnings("optional-interface-property")
    direction?: GridDirection
    /** Optional scroll adapter: the grid turns into a scrollable viewport
        along its flow axis. */
    // @SuppressWarnings("optional-interface-property")
    adapter?: ScrollAdapter
}

@memo
export function UseAdaptiveGridLayout(style: AdaptiveGridStyle): void {
    const direction = style.direction ?? GridDirection.Row
    validateAdaptiveGridStyle(direction, style)
    const vertical = isVerticalGridDirection(direction)
    // The Lengths helpers are keyed on scalar layout params, not on the whole
    // style object: a pure style change (e.g. color) must not recreate the
    // layout instance and force a re-measure of every child. The ?? 0 branch
    // is only reachable for the direction-mismatched minimum, which
    // validateAdaptiveGridStyle rejects and the helper then ignores.
    const minCellWidth = style.minCellWidth ?? 0
    const minCellHeight = style.minCellHeight ?? 0
    UseLayout(AdaptiveGridLayout(
        direction,
        getAdaptiveGridColumns(vertical, minCellWidth, style.columnsGap),
        getAdaptiveGridRows(vertical, minCellHeight, style.rowsGap),
        vertical ? AdaptiveMode.MinSize : AdaptiveMode.Off,
        vertical ? AdaptiveMode.Off : AdaptiveMode.MinSize,
        style.adapter
    ))
    UseAdaptiveGridSizePolicies(vertical, style.adapter !== undefined)
    const adapter = style.adapter
    // @SuppressWarnings("implicit-truthiness")
    if (adapter) UseScrollAdapter(adapter, orientationFromGridDirection(direction))
}

/*
The cross axis stretches so there is always a width (height) to distribute
over the adaptive cells; the flow axis wraps around the content, unless an
adapter makes it a clipping viewport.
*/
@memo
function UseAdaptiveGridSizePolicies(vertical: boolean, scrollable: boolean): void {
    UseStyle({
        widthPolicy: vertical || scrollable ? SizePolicy.Stretched : SizePolicy.Wrapped,
        heightPolicy: !vertical || scrollable ? SizePolicy.Stretched : SizePolicy.Wrapped,
        clippable: scrollable,
    } as Style)
}

@memo
function getAdaptiveGridColumns(vertical: boolean, minCellWidth: number | undefined, columnsGap: number | undefined): Lengths {
    const columns = vertical ? Lengths.create(Length.dp(minCellWidth ?? MIN_CELL_SIZE)) : Lengths.create()
    const gap = columnsGap
    if (gap !== undefined && gap != 0.0 && !Double.isNaN(gap)) columns.gap = Length.dp(gap)
    return columns
}

@memo
function getAdaptiveGridRows(vertical: boolean, minCellHeight: number | undefined, rowsGap: number | undefined): Lengths {
    const rows = !vertical ? Lengths.create(Length.dp(minCellHeight ?? MIN_CELL_SIZE)) : Lengths.create()
    const gap = rowsGap
    if (gap !== undefined && gap != 0.0 && !Double.isNaN(gap)) rows.gap = Length.dp(gap)
    return rows
}

// Smallest accepted cell minimum. Below this the even-distribution multiplier
// (available / (count * seed)) can overflow to Infinity inside the layout
// math, so the value is rejected at the API boundary instead.
const MIN_CELL_SIZE: number = 1e-6

function validateAdaptiveGridStyle(direction: GridDirection, style: AdaptiveGridStyle): void {
    const name = GridDirection[direction]
    if (isVerticalGridDirection(direction)) {
        const minCellWidth = style.minCellWidth
        if (minCellWidth === undefined || !isFinite(minCellWidth) || minCellWidth < MIN_CELL_SIZE) {
            throw new Error("AdaptiveGrid requires minCellWidth >= " + MIN_CELL_SIZE + " with GridDirection." + name)
        }
        if (style.minCellHeight !== undefined) {
            throw new Error("AdaptiveGrid does not adapt rows of a vertical grid: minCellHeight is not applicable to GridDirection." + name)
        }
    } else {
        const minCellHeight = style.minCellHeight
        if (minCellHeight === undefined || !isFinite(minCellHeight) || minCellHeight < MIN_CELL_SIZE) {
            throw new Error("AdaptiveGrid requires minCellHeight >= " + MIN_CELL_SIZE + " with GridDirection." + name)
        }
        if (style.minCellWidth !== undefined) {
            throw new Error("AdaptiveGrid does not adapt columns of a horizontal grid: minCellWidth is not applicable to GridDirection." + name)
        }
    }
}
