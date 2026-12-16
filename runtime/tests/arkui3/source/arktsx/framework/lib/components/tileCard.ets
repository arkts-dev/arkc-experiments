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
import { contextLocalScope, contextLocalValue } from 'arkui.incremental.runtime'
import { AdaptiveGrid, Alignment, Container, GridItem, SizePolicy, indents } from '../layout'
import { Color } from '../graphics/color'
import { roundedCorners } from '../graphics/corners'
import { stroke } from '../graphics/stroke'
import { Style } from './style'
import { UseComponentInfo } from './component'

/*
A card container that lays its child [TileCardArea] tiles out on a regular
grid of cells. The grid adapts its column count to the available width, so
the card reflows across form factors; every cell is the same size, and each
area occupies one cell or a rectangular run of adjacent cells, placed
first-fit so tiles never overlap.

[TileCardStyle.minCellWidth] is the base cell width and drives the column
count; [TileCardStyle.cellHeight] (defaults to [TileCardStyle.minCellWidth],
giving square cells) makes rows regular on the vertical axis too. Areas
sized to their cell span produce a seamless mosaic; a taller area grows the
rows it spans instead of overlapping.
*/

const TILE_CARD_CELL_LAYOUT = 'arkui.tileCard.cellLayout'

const DEFAULT_GAP: number = 8
const DEFAULT_CELL: number = 100

interface TileCardCellLayout {
    cellHeight: number
    rowsGap: number
}

export interface TileCardStyle extends Style {
    /** Base cell width in pixels; required. Drives how many columns fit. */
    // @SuppressWarnings("optional-interface-property")
    minCellWidth?: number
    /** Base cell (row) height in pixels. Defaults to [minCellWidth] (square cells). */
    // @SuppressWarnings("optional-interface-property")
    cellHeight?: number
    /** Horizontal gap between columns. Default: 8. */
    // @SuppressWarnings("optional-interface-property")
    columnsGap?: number
    /** Vertical gap between rows. Default: 8. */
    // @SuppressWarnings("optional-interface-property")
    rowsGap?: number
}

@memo
export function TileCard(
    style: TileCardStyle,
    @memo
    content?: () => void
): void {
    const cellWidth = style.minCellWidth ?? DEFAULT_CELL
    const cellHeight = style.cellHeight ?? cellWidth
    const rowsGap = style.rowsGap ?? DEFAULT_GAP
    Container({
        backgroundColor: style.backgroundColor ?? Color.White,
        corners: style.corners ?? roundedCorners(12),
        padding: style.padding ?? indents(16),
        stroke: style.stroke ?? stroke(1, Color.rgb(220, 220, 230)),
        shadow: style.shadow,
        width: style.width,
        height: style.height,
        widthPolicy: style.widthPolicy ?? SizePolicy.Stretched,
        heightPolicy: style.heightPolicy ?? SizePolicy.Wrapped,
        alignment: style.alignment ?? Alignment.Center,
        foreground: style.foreground,
    }) {
        UseComponentInfo({ name: 'TileCard' })
        AdaptiveGrid({
            minCellWidth: cellWidth,
            columnsGap: style.columnsGap ?? DEFAULT_GAP,
            rowsGap: rowsGap,
        }) {
            if (content) {
                contextLocalScope<TileCardCellLayout>(TILE_CARD_CELL_LAYOUT, {
                    cellHeight: cellHeight,
                    rowsGap: rowsGap,
                }, content)
            }
        }
    }
}

export interface TileCardAreaOptions {
    /** Number of columns the area occupies. Default: 1. */
    // @SuppressWarnings("optional-interface-property")
    columnSpan?: number
    /** Number of rows the area occupies. Default: 1. */
    // @SuppressWarnings("optional-interface-property")
    rowSpan?: number
}

@memo
export function TileCardArea(
    options?: TileCardAreaOptions,
    style?: Style,
    @memo
    content?: () => void
): void {
    const cellLayout: TileCardCellLayout | undefined = contextLocalValue<TileCardCellLayout>(TILE_CARD_CELL_LAYOUT)
    const rowSpan = options?.rowSpan ?? 1
    const minHeight = tileAreaMinHeight(rowSpan, style?.minHeight, cellLayout)
    TileCardAreaImpl(options?.columnSpan ?? 1, rowSpan, minHeight, style, content)
}

@memo
function TileCardAreaImpl(
    columnSpan: number,
    rowSpan: number,
    minHeight: number | undefined,
    style: Style | undefined,
    @memo
    content: (() => void) | undefined
): void {
    GridItem({ columnSpan: columnSpan, rowSpan: rowSpan }) {
        UseComponentInfo({ name: 'TileCardArea' })
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            minHeight: minHeight,
            backgroundColor: style?.backgroundColor ?? Color.Transparent,
            corners: style?.corners ?? roundedCorners(8),
            padding: style?.padding ?? indents(8),
            alignment: style?.alignment ?? Alignment.Center,
            foreground: style?.foreground,
            stroke: style?.stroke,
            onClick: style?.onClick,
        }) {
            content?.()
        }
    }
}

function tileAreaMinHeight(
    rowSpan: number,
    styleMinHeight: number | undefined,
    cellLayout: TileCardCellLayout | undefined
): number | undefined {
    if (styleMinHeight !== undefined) return styleMinHeight
    if (cellLayout === undefined) return undefined
    return rowSpan * cellLayout.cellHeight + (rowSpan - 1) * cellLayout.rowsGap
}
