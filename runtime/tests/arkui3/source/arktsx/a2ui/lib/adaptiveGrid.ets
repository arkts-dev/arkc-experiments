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
    AdaptiveGrid as ArkAdaptiveGrid,
    GridDirection,
    GridItem as ArkGridItem,
    UseComponentInfo,
} from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    ComponentCommonOptions,
    UseA2UIStyle,
} from "./types"

export enum AdaptiveGridDirection {
    Vertical,
    Horizontal
}

/** Parse the wire "direction" string; undefined keeps the Vertical default. */
export function parseAdaptiveGridDirection(value: string): AdaptiveGridDirection | undefined {
    switch (value.toLowerCase()) {
        case "vertical": return AdaptiveGridDirection.Vertical
        case "horizontal": return AdaptiveGridDirection.Horizontal
        default: return undefined
    }
}

/** Minimum cell size (px) used when the message omits the direction-appropriate
    minimum, so a degenerate message still renders instead of throwing. */
const DEFAULT_MIN_CELL: number = 128
/** Smallest minimum accepted on the wire; the framework rejects sizes below 1e-6. */
const MIN_CELL: number = 1

export class AdaptiveGridOptions extends CatalogComponentCommonOptions {
    /** Optional: Grid flow direction. Default: Vertical. */
    direction?: AdaptiveGridDirection = AdaptiveGridDirection.Vertical
    /** Optional: Minimum cell width in px; drives the column count of vertical grids. */
    minCellWidth?: number
    /** Optional: Minimum cell height in px; drives the row count of horizontal grids. */
    minCellHeight?: number
    /** Optional: Horizontal gap between columns. Default: 0. */
    columnsGap?: number
    /** Optional: Vertical gap between rows. Default: 0. */
    rowsGap?: number

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    // Note: children handled via content lambda, not in options

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): AdaptiveGridOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new AdaptiveGridOptions(commonOptions.id)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional direction field
        const directionElem = jsonElement.tryGetElement("direction")
        if (directionElem !== undefined && directionElem.jsonType === jsonx.JsonType.JsonString) {
            const direction = parseAdaptiveGridDirection(directionElem.asString())
            if (direction !== undefined) {
                options.direction = direction
            }
        }

        // Minimum cell sizes: keep only values >= MIN_CELL. The render side
        // replaces the direction-appropriate minimum with DEFAULT_MIN_CELL when
        // absent, so a message without any minimum still renders.
        const minCellWidthElem = jsonElement.tryGetElement("minCellWidth")
        if (minCellWidthElem !== undefined && minCellWidthElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = minCellWidthElem.asDouble()
            if (value >= MIN_CELL) {
                options.minCellWidth = value
            }
        }

        const minCellHeightElem = jsonElement.tryGetElement("minCellHeight")
        if (minCellHeightElem !== undefined && minCellHeightElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = minCellHeightElem.asDouble()
            if (value >= MIN_CELL) {
                options.minCellHeight = value
            }
        }

        // Gaps: keep only non-negative values; absent means framework default 0
        const columnsGapElem = jsonElement.tryGetElement("columnsGap")
        if (columnsGapElem !== undefined && columnsGapElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = columnsGapElem.asDouble()
            if (value >= 0) {
                options.columnsGap = value
            }
        }

        const rowsGapElem = jsonElement.tryGetElement("rowsGap")
        if (rowsGapElem !== undefined && rowsGapElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = rowsGapElem.asDouble()
            if (value >= 0) {
                options.rowsGap = value
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function AdaptiveGrid(options: AdaptiveGridOptions, @memo content?: () => void): void {
    // The style literal is memoize-wrapped by the compiler; every field reads the
    // memo parameter directly — plain locals captured here would freeze on updates.
    // Only the direction-appropriate minimum is passed: the framework throws when
    // the opposite one is set, and a missing minimum falls back to DEFAULT_MIN_CELL.
    ArkAdaptiveGrid({
        direction: options.direction === AdaptiveGridDirection.Horizontal
            ? GridDirection.Column
            : GridDirection.Row,
        minCellWidth: options.direction === AdaptiveGridDirection.Horizontal
            ? undefined
            : (options.minCellWidth ?? DEFAULT_MIN_CELL),
        minCellHeight: options.direction === AdaptiveGridDirection.Horizontal
            ? (options.minCellHeight ?? DEFAULT_MIN_CELL)
            : undefined,
        columnsGap: options.columnsGap,
        rowsGap: options.rowsGap,
    }) {
        UseA2UIStyle(options)
        UseComponentInfo({ name: "AdaptiveGrid", properties: a2uiIdProps(options.id) })
        content?.()
    }
}

/** Column span carried by the child's common catalog properties; 1 when absent
    or set programmatically to an illegal value (the framework setters throw
    on non-integers and values < 1). */
function childColumnSpan(childProps: ComponentCommonOptions): number {
    if (!(childProps instanceof CatalogComponentCommonOptions)) return 1
    const value = (childProps as CatalogComponentCommonOptions).columnSpan
    return value !== undefined && Number.isInteger(value) && value >= 1 ? value : 1
}

/** Row span counterpart of childColumnSpan. */
function childRowSpan(childProps: ComponentCommonOptions): number {
    if (!(childProps instanceof CatalogComponentCommonOptions)) return 1
    const value = (childProps as CatalogComponentCommonOptions).rowSpan
    return value !== undefined && Number.isInteger(value) && value >= 1 ? value : 1
}

/**
 * One cell of an AdaptiveGrid: every grid child renders inside its own
 * framework GridItem, so the child's columnSpan/rowSpan common properties
 * join cells without a separate wire component.
 */
@memo
export function AdaptiveGridCell(childProps: ComponentCommonOptions, @memo childRender: () => void): void {
    // The helpers are called INSIDE the options literal so the reactive param
    // read happens in the memoize-wrapped scope — a captured local would freeze.
    ArkGridItem({
        columnSpan: childColumnSpan(childProps),
        rowSpan: childRowSpan(childProps),
    }) {
        childRender()
    }
}
