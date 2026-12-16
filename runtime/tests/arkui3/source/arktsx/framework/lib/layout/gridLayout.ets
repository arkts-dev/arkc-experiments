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
import { ComponentNode } from "../components/component"
import { Lengths } from "../graphics/length"
import { Constraints } from "./constraints"
import { GridDirection, isReverseGridDirection, isVerticalGridDirection } from "./gridDirection"
import { GridItemNode } from "./gridItem"
import { BoxLayout, Layout } from "./layout"
import { SizePolicy } from "./policy"
import { getHeightForConstraints, getWidthForConstraints, setNodeSize } from "./utils"
import { ScrollAdapter } from "./scrollAdapter"
import { LazyScrollAdapter } from "./LazyScrollAdapter"
import { FlowLayoutImpl } from "./flow"
import { RuntimeProfiler } from "arkui.incremental.runtime"
import { LayoutViolation } from "./layoutViolation"

@memo
export function GridLayout(direction: GridDirection, columns: Lengths, rows: Lengths, adapter?: ScrollAdapter): Layout {
    return new GridLayoutImpl(direction, columns, rows, adapter)
}

export class GridLayoutImpl extends BoxLayout {
    protected readonly grid: GridSupport
    private contentWidth: number = 0
    private contentHeight: number = 0

    readonly columns: Lengths
    readonly rows: Lengths
    readonly adapter?: ScrollAdapter

    constructor(direction: GridDirection, columns: Lengths, rows: Lengths, adapter?: ScrollAdapter) {
        super()
        this.adapter = adapter
        this.rows = rows
        this.columns = columns
        this.grid = new GridSupport(direction, columns, rows, (node: ComponentNode): int => this.templatePhaseIndex(node))
    }

    layout(node: ComponentNode, x: number, y: number): void {
        super.layout(node, x, y)
        const onLayoutFn = this.adapter?.onLayout
        if (onLayoutFn) {
            onLayoutFn()
        }
    }

    override debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        if (this.adapter != undefined) return // scrolled content lives out of the viewport by design
        super.debugDescribeChildViolations(node, out)
    }

    override measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()

        const style = node.style
        const padding = style.padding
        const widthWrapped = style.widthPolicy === SizePolicy.Wrapped
        const heightWrapped = style.heightPolicy === SizePolicy.Wrapped

        let width = getWidthForConstraints(node, constraints)
        let height = getHeightForConstraints(node, constraints)

        if (widthWrapped) width += this.columns.pixels
        if (heightWrapped) height += this.rows.pixels

        this.contentWidth = 0
        this.contentHeight = 0

        const innerWidth = width - padding.amountByX
        const innerHeight = height - padding.amountByY

        this.grid.measure(node, innerWidth, innerHeight, (child: ComponentNode, cw: number, ch: number): void => {
            const childConstraints = Constraints.bounds(cw, cw, 0, ch, constraints)
            this.measureChild(child, childConstraints)
        }, (contentWidth: number, contentHeight: number): void => {
            this.contentWidth = contentWidth
            this.contentHeight = contentHeight
        })
        this.contentWidth = this.adjustContentWidth(node, this.contentWidth)
        this.contentHeight = this.adjustContentHeight(node, this.contentHeight)

        if (!this.grid.vertical && widthWrapped) width = Math.max(this.adjustWrappedWidth(node, width), this.contentWidth + padding.amountByX)
        if (this.grid.vertical && heightWrapped) height = Math.max(this.adjustWrappedHeight(node, height), this.contentHeight + padding.amountByY)
        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)

        // @SuppressWarnings("implicit-truthiness")
        if (this.adapter) {
            const adapter = this.adapter!
            adapter.viewSize = (!this.grid.vertical ? (node.boxWidth - padding.amountByX) : (node.boxHeight - padding.amountByY)).toFloat()
            adapter.contentSize = (!this.grid.vertical ? this.contentWidth : this.contentHeight).toFloat()
        }
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        const adapter = this.adapter
        // @SuppressWarnings("implicit-truthiness")
        if (adapter) {
            let yOffset: float = 0.0f
            let xOffset: float = 0.0f
            if (!(adapter instanceof LazyScrollAdapter) && adapter.navigationRequest !== undefined) {
                let idx: long = adapter.navigationRequest!.index
                if (idx < 0) idx = 0
                if (idx >= node.components.length) idx = node.components.length - 1
                adapter.navigationRequest!.index = idx
                const component = node.components[idx.toInt()]
                if (component.style.visible) {
                    if (this.grid.vertical) {
                        yOffset = node.components[0].localX.toFloat()
                        adapter.forceOffset((0.0 - yOffset).toFloat(), undefined, true)
                    } else {
                        xOffset = node.components[0].localY.toFloat()
                        adapter.forceOffset((0.0 - xOffset).toFloat(), undefined, true)
                    }
                }
            } else {
                if (this.grid.vertical) {
                    yOffset = (0.0 - adapter.getAdjustedOffset((this.contentHeight - height).toFloat(), true)).toFloat()
                } else {
                    xOffset = (0.0 - adapter.getAdjustedOffset((this.contentWidth - width).toFloat(), true)).toFloat()
                }
            }

            y = y + yOffset
            x = x + xOffset
        }

        this.grid.layout(node, x, y, this.adjustWidthOnLayout(node, width), this.adjustHeightOnLayout(node, height), (child: ComponentNode, index: int, cx: number, cy: number, cw: number, ch: number): void => {
            this.layoutChildWithIndex(child, index, cx, cy, cw, ch)
        })

        let topChildIndex: int = -1
        let bottomChildIndex: int = -1
        for (let i: int = 0; i < children.length; i++) {
            const child = children[i]
            if (child.style.visible) {
                if (this.grid.vertical) {
                    const startPoint = child.localX - node.localX
                    if (topChildIndex < 0) {
                        if (startPoint + child.boxWidth > 0) {
                            topChildIndex = i
                        }
                    } else {
                        if (startPoint > node.boxWidth) {
                            bottomChildIndex = i
                        }
                    }
                } else {
                    const startPoint = child.localY - node.localY
                    if (topChildIndex < 0) {
                        if (startPoint + child.boxHeight > 0) {
                            topChildIndex = i
                        }
                    } else {
                        if (startPoint > node.boxHeight) {
                            bottomChildIndex = i
                        }
                    }
                }
            }
        }
        if (adapter !== undefined) {
            adapter.contentIndex = Math.max(topChildIndex, 0).toLong()
        }
    }

    protected layoutChildWithIndex(child: ComponentNode, index: int, x: number, y: number, width?: number, height?: number): void {
        this.layoutChild(child, x, y, width, height)
    }

    protected measureWidth(node: ComponentNode, constraints: Constraints): number {
        return getWidthForConstraints(node, constraints)
    }

    protected measureHeight(node: ComponentNode, constraints: Constraints): number {
        return getHeightForConstraints(node, constraints)
    }

    protected adjustWidthOnLayout(node: ComponentNode, width: number): number {
        return width
    }

    protected adjustHeightOnLayout(node: ComponentNode, height: number): number {
        return height
    }

    protected adjustWrappedWidth(node: ComponentNode, width: number): number {
        return width
    }

    protected adjustWrappedHeight(node: ComponentNode, height: number): number {
        return height
    }

    protected adjustContentWidth(node: ComponentNode, contentWidth: number): number {
        return contentWidth
    }

    protected adjustContentHeight(node: ComponentNode, contentHeight: number): number {
        return contentHeight
    }

    protected templatePhaseIndex(node: ComponentNode): int {
        return 0
    }
}


/*
Placement of a child inside the auto-placed grid: `slot` is the cross-axis
track index (a column in a vertical grid), `track` the flow-axis index (a
row), with the joined-cell spans. Built by [AutoOccupancy] with a first-fit
scan, matching the joined-cells pattern: children fill single cells or
rectangular combinations of them.
*/
interface AutoRegion {
    slot: int
    track: int
    slotSpan: int
    trackSpan: int
}

/*
First-fit occupancy map for auto placement. Children are considered in
order; each takes the earliest free rectangular region of its
[slotSpan] x [trackSpan] cells, growing tracks as needed. For span-1
children this is exactly the sequential wrap of the previous algorithm,
so existing layouts are unaffected.
*/
class AutoOccupancy {
    private readonly cells: boolean[][] = []
    private tracks: int = 0
    private readonly slots: int
    // Per-span-width scan cursors (packed track * stride + slot, stride =
    // slots + 1). A span-w window before cursor[w] was already rejected by an
    // earlier span-w scan, and occupancy only grows, so rescanning from the
    // origin would revisit only permanently-busy cells — placement results are
    // identical, but uniform span-1 sequential fill stays O(N) instead of O(N²).
    private readonly cursors: int[] = []

    constructor(slots: int) {
        this.slots = slots
        for (let i: int = 0; i <= slots; i++) this.cursors.push(0)
    }

    place(slotSpan: int, trackSpan: int): AutoRegion {
        const stride: int = this.slots + 1
        const cursor: int = this.cursors[slotSpan]
        let track: int = cursor / stride
        let slot: int = cursor % stride
        // An empty track beyond [tracks] always fits (caller clamps
        // slotSpan to <= slots), so the scan terminates by construction.
        while (true) {
            while (slot + slotSpan <= this.slots) {
                if (this.isFree(track, slot, slotSpan, trackSpan)) {
                    this.mark(track, slot, slotSpan, trackSpan)
                    this.cursors[slotSpan] = track * stride + slot
                    const region: AutoRegion = { slot: slot, track: track, slotSpan: slotSpan, trackSpan: trackSpan }
                    return region
                }
                slot++
            }
            track++
            slot = 0
        }
    }

    private isFree(track: int, slot: int, slotSpan: int, trackSpan: int): boolean {
        for (let t: int = track; t < track + trackSpan; t++) {
            // out-of-range reads throw in ArkTS — check the row exists first
            if (t >= this.cells.length) continue
            const row = this.cells[t]
            const end: int = slot + slotSpan
            for (let s: int = slot; s < end; s++) {
                if (s < row.length && row[s]) return false
            }
        }
        return true
    }

    private mark(track: int, slot: int, slotSpan: int, trackSpan: int): void {
        for (let t: int = track; t < track + trackSpan; t++) {
            while (this.cells.length <= t) this.cells.push([])
            const row = this.cells[t]
            const end: int = slot + slotSpan
            while (row.length < end) row.push(false)
            for (let s: int = slot; s < end; s++) row[s] = true
        }
        const extent: int = track + trackSpan
        if (this.tracks < extent) this.tracks = extent
    }
}

export class GridSupport {
    readonly reverse: boolean
    readonly vertical: boolean

    readonly direction: GridDirection
    readonly columns: Lengths
    readonly rows: Lengths
    private readonly phaseIndex: (node: ComponentNode) => int

    // Auto-placement cache: layout() recomputes what measure() just placed
    // (same children, same spans) — reusing the regions skips the second
    // placement pass every frame, including every scroll frame.
    private cachedAutoChildren: readonly ComponentNode[] | undefined = undefined
    private cachedAutoSlots: int = -1
    private cachedAutoVertical: boolean = false
    private cachedAutoSlotSpans: int[] = []
    private cachedAutoTrackSpans: int[] = []
    private cachedAutoPlacements: AutoRegion[] = []

    constructor(
        direction: GridDirection,
        columns: Lengths,
        rows: Lengths,
        phaseIndex: (node: ComponentNode) => int = (_: ComponentNode): int => 0
    ) {
        this.direction = direction
        this.columns = columns
        this.rows = rows
        this.phaseIndex = phaseIndex
        this.reverse = isReverseGridDirection(direction)
        this.vertical = isVerticalGridDirection(direction)
        if (this.vertical) {
            if (columns.count === 0) throw new Error("grid columns must be set")
        } else {
            if (rows.count === 0) throw new Error("grid rows must be set")
        }
    }

    measure(
        node: ComponentNode, width: number, height: number,
        measure: (child: ComponentNode, cw: number, ch: number) => void,
        callback: (w: number, h: number) => void
    ): void {
        const children = node.components
        let contentWidth: number = 0
        let contentHeight: number = 0

        const length = children.length
        if (length > 0) {
            const columns = this.columns.getAllPixels(width)
            const columnsGap = this.columns.getPixelsForGap(width)
            let cx: number = 0
            let column: int = this.computePhaseIndex(node, !this.vertical, this.columns)
            let columnWidth: number = 0

            const rows = this.rows.getAllPixels(height)
            const rowsGap = this.rows.getPixelsForGap(height)
            let cy: number = 0
            let row: int = this.computePhaseIndex(node, this.vertical, this.rows)
            let rowHeight: number = 0

            if (this.vertical && rows.length === 0) {
                this.measureAutoColumns(children, columns, columnsGap, rowsGap, measure, callback)
                return
            }
            if (!this.vertical && columns.length === 0) {
                this.measureAutoRows(children, rows, columnsGap, rowsGap, measure, callback)
                return
            }

            for (let index: int = 0; index < length; index++) {
                const child = children[index]
                let columnSpan: int = GridItemNode.getColumnSpan(child).toInt()
                let rowSpan: int = GridItemNode.getRowSpan(child).toInt()
                if (this.vertical) {
                    if (rowSpan != 1) console.log("unsupported rowSpan=" + rowSpan + " for GridDirection." + GridDirection[this.direction])
                    const availableColumns: int = columns.length - column
                    if (availableColumns < columnSpan) {
                        console.log("columnSpan=" + columnSpan + " reduced to " + availableColumns)
                        columnSpan = availableColumns
                    }
                    columnWidth = columns[column]
                    while (1 < columnSpan--) {
                        column = column + 1
                        columnWidth += columnsGap + columns[column]
                    }
                    if (row < rows.length) {
                        rowHeight = rows[row]
                        if (child.style.visible) {
                            measure(child, columnWidth, rowHeight)
                        }
                    } else if (child.style.visible) {
                        measure(child, columnWidth, Infinity)
                        rowHeight = Math.max(rowHeight, child.boxHeight)
                    }
                    contentWidth = Math.max(contentWidth, cx + columnWidth)
                    contentHeight = Math.max(contentHeight, cy + rowHeight)
                    column = column + 1
                    if (column < columns.length) {
                        cx += columnWidth + columnsGap
                    } else {
                        column = 0
                        cx = 0
                        cy += rowHeight + rowsGap
                        if (rows.length == 0) {
                            rowHeight = 0
                        }
                        else {
                            row = row + 1
                            if (row == rows.length) {
                                row = 0
                            }
                        }
                    }
                } else {
                    if (columnSpan != 1) console.log("unsupported columnSpan=" + columnSpan + " for GridDirection." + GridDirection[this.direction])
                    const availableRows: int = rows.length - row
                    if (availableRows < rowSpan) {
                        console.log("rowSpan=" + rowSpan + " reduced to " + availableRows)
                        rowSpan = availableRows
                    }
                    rowHeight = rows[row]
                    while (1 < rowSpan--) {
                        row = row + 1
                        rowHeight += rowsGap + rows[row]
                    }
                    if (column < columns.length) {
                        columnWidth = columns[column]
                        if (child.style.visible) {
                            measure(child, columnWidth, rowHeight)
                        }
                    } else if (child.style.visible) {
                        measure(child, Infinity, rowHeight)
                        columnWidth = Math.max(columnWidth, child.boxWidth)
                    }
                    contentWidth = Math.max(contentWidth, cx + columnWidth)
                    contentHeight = Math.max(contentHeight, cy + rowHeight)
                    row = row + 1
                    if (row < rows.length) {
                        cy += rowHeight + rowsGap
                    } else {
                        row = 0
                        cy = 0
                        cx += columnWidth + columnsGap
                        if (columns.length == 0) {
                            columnWidth = 0
                        }
                        else {
                            column = column + 1
                            if (column == columns.length) {
                                column = 0
                            }
                        }
                    }
                }
            }
        }
        callback(contentWidth, contentHeight)
    }

    layout(
        node: ComponentNode, x: number, y: number, width: number, height: number,
        layout: (child: ComponentNode, index: int, cx: number, cy: number, cw: number, ch: number) => void
    ): void {
        const children = node.components
        const length = children.length
        if (length <= 0) return

        const columns = this.columns.getAllPixels(width)
        const columnsGap = this.columns.getPixelsForGap(width)

        let cx: number = x
        let column: int = this.computePhaseIndex(node, !this.vertical, this.columns)
        let columnWidth: number = 0

        const rows = this.rows.getAllPixels(height)
        const rowsGap = this.rows.getPixelsForGap(height)
        let cy: number = y
        let row: int = this.computePhaseIndex(node, this.vertical, this.rows)
        let rowHeight: number = 0

        if (this.vertical && rows.length === 0) {
            this.layoutAutoColumns(children, x, y, width, columns, columnsGap, rowsGap, layout)
            return
        }
        if (!this.vertical && columns.length === 0) {
            this.layoutAutoRows(children, x, y, height, rows, columnsGap, rowsGap, layout)
            return
        }

        for (let index: int = 0; index < length; index++) {
            const child = children[index]
            let columnSpan: int = GridItemNode.getColumnSpan(child).toInt()
            let rowSpan: int = GridItemNode.getRowSpan(child).toInt()
            if (this.vertical) {
                if (rowSpan != 1) console.log("unsupported rowSpan=" + rowSpan + " for GridDirection." + GridDirection[this.direction])
                const availableColumns: int = columns.length - column
                if (availableColumns < columnSpan) {
                    console.log("columnSpan=" + columnSpan + " reduced to " + availableColumns)
                    columnSpan = availableColumns
                }
                if (row < rows.length) {
                    rowHeight = rows[row]
                } else if (column == 0) {
                    for (let min: int = index; min < length && column < columns.length; min++) {
                        column += GridItemNode.getColumnSpan(children[min]).toInt()
                        if (children[min].style.visible) {
                            rowHeight = Math.max(rowHeight, children[min].boxHeight)
                        }
                    }
                    column = 0
                }
                columnWidth = columns[column]
                while (1 < columnSpan--) {
                    column = column + 1
                    columnWidth += columnsGap + columns[column]
                }
                if (child.style.visible) {
                    layout(child, index, this.reverse ? x + width + x - cx - columnWidth : cx, cy, columnWidth, rowHeight)
                }
                column = column + 1
                if (column < columns.length) {
                    cx += columnWidth + columnsGap
                } else {
                    column = 0
                    cx = x
                    cy += rowHeight + rowsGap
                    if (rows.length == 0) {
                        rowHeight = 0
                    }
                    else {
                        row = row + 1
                        if (row == rows.length) {
                            row = 0
                        }
                    }
                }
            } else {
                if (columnSpan != 1) console.log("unsupported columnSpan=" + columnSpan + " for GridDirection." + GridDirection[this.direction])
                const availableRows: int = rows.length - row
                if (availableRows < rowSpan) {
                    console.log("rowSpan=" + rowSpan + " reduced to " + availableRows)
                    rowSpan = availableRows
                }
                if (column < columns.length) {
                    columnWidth = columns[column]
                } else if (row == 0) {
                    for (let min: int = index; min < length && row < rows.length; min++) {
                        row += GridItemNode.getRowSpan(children[min]).toInt()
                        if (children[min].style.visible) {
                            columnWidth = Math.max(columnWidth, children[min].boxWidth)
                        }
                    }
                    row = 0
                }
                rowHeight = rows[row]
                while (1 < rowSpan--) {
                    row = row + 1
                    rowHeight += rowsGap + rows[row]
                }
                if (child.style.visible) {
                    layout(child, index, cx, this.reverse ? y + height + y - cy - rowHeight : cy, columnWidth, rowHeight)
                }
                row = row + 1
                if (row < rows.length) {
                    cy += rowHeight + rowsGap
                } else {
                    row = 0
                    cy = y
                    cx += columnWidth + columnsGap
                    if (columns.length == 0) {
                        columnWidth = 0
                    }
                    else {
                        column = column + 1
                        if (column == columns.length) {
                            column = 0
                        }
                    }
                }
            }
        }
    }

    /*
    Auto-placed paths below cover the joined-cells pattern: a regular
    cross-axis track grid where each child occupies one cell or a
    rectangular combination of cells ([GridItem] spans). Vertical grids
    with auto rows and horizontal grids with auto columns route here;
    fixed-track grids keep the sequential placement above.
    */

    private measureAutoColumns(
        children: readonly ComponentNode[],
        columns: number[], columnsGap: number, rowsGap: number,
        measure: (child: ComponentNode, cw: number, ch: number) => void,
        callback: (w: number, h: number) => void
    ): void {
        const placements = this.placeAutoRegions(children, columns.length, true)
        for (let index: int = 0; index < children.length; index++) {
            if (!children[index].style.visible) continue
            const regionWidth = this.autoRegionExtent(columns, columnsGap, placements[index].slot, placements[index].slotSpan)
            measure(children[index], regionWidth, Infinity)
        }
        const rowSizes = this.autoTrackSizes(children, placements, false, rowsGap)
        const columnStarts = this.autoStarts(columns, columnsGap)
        const rowStarts = this.autoStarts(rowSizes, rowsGap)
        let contentWidth: number = 0
        let contentHeight: number = 0
        for (let index: int = 0; index < children.length; index++) {
            if (!children[index].style.visible) continue
            const region = placements[index]
            const regionWidth = this.autoRegionExtent(columns, columnsGap, region.slot, region.slotSpan)
            const regionHeight = this.autoRegionExtent(rowSizes, rowsGap, region.track, region.trackSpan)
            contentWidth = Math.max(contentWidth, GridSupport.startAt(columnStarts, region.slot) + regionWidth)
            contentHeight = Math.max(contentHeight, GridSupport.startAt(rowStarts, region.track) + regionHeight)
        }
        callback(contentWidth, contentHeight)
    }

    private layoutAutoColumns(
        children: readonly ComponentNode[],
        x: number, y: number, width: number,
        columns: number[], columnsGap: number, rowsGap: number,
        layout: (child: ComponentNode, index: int, cx: number, cy: number, cw: number, ch: number) => void
    ): void {
        const placements = this.placeAutoRegions(children, columns.length, true)
        const rowSizes = this.autoTrackSizes(children, placements, false, rowsGap)
        const columnStarts = this.autoStarts(columns, columnsGap)
        const rowStarts = this.autoStarts(rowSizes, rowsGap)
        for (let index: int = 0; index < children.length; index++) {
            const child = children[index]
            if (!child.style.visible) continue
            const region = placements[index]
            const regionWidth = this.autoRegionExtent(columns, columnsGap, region.slot, region.slotSpan)
            const regionHeight = this.autoRegionExtent(rowSizes, rowsGap, region.track, region.trackSpan)
            const columnStart = GridSupport.startAt(columnStarts, region.slot)
            const startX = x + columnStart
            const startY = y + GridSupport.startAt(rowStarts, region.track)
            const cx = this.reverse ? x + width - columnStart - regionWidth : startX
            layout(child, index, cx, startY, regionWidth, regionHeight)
        }
    }

    private measureAutoRows(
        children: readonly ComponentNode[],
        rows: number[], columnsGap: number, rowsGap: number,
        measure: (child: ComponentNode, cw: number, ch: number) => void,
        callback: (w: number, h: number) => void
    ): void {
        const placements = this.placeAutoRegions(children, rows.length, false)
        for (let index: int = 0; index < children.length; index++) {
            if (!children[index].style.visible) continue
            const regionHeight = this.autoRegionExtent(rows, rowsGap, placements[index].slot, placements[index].slotSpan)
            measure(children[index], Infinity, regionHeight)
        }
        const columnSizes = this.autoTrackSizes(children, placements, true, columnsGap)
        const columnStarts = this.autoStarts(columnSizes, columnsGap)
        const rowStarts = this.autoStarts(rows, rowsGap)
        let contentWidth: number = 0
        let contentHeight: number = 0
        for (let index: int = 0; index < children.length; index++) {
            if (!children[index].style.visible) continue
            const region = placements[index]
            const regionWidth = this.autoRegionExtent(columnSizes, columnsGap, region.track, region.trackSpan)
            const regionHeight = this.autoRegionExtent(rows, rowsGap, region.slot, region.slotSpan)
            contentWidth = Math.max(contentWidth, GridSupport.startAt(columnStarts, region.track) + regionWidth)
            contentHeight = Math.max(contentHeight, GridSupport.startAt(rowStarts, region.slot) + regionHeight)
        }
        callback(contentWidth, contentHeight)
    }

    private layoutAutoRows(
        children: readonly ComponentNode[],
        x: number, y: number, height: number,
        rows: number[], columnsGap: number, rowsGap: number,
        layout: (child: ComponentNode, index: int, cx: number, cy: number, cw: number, ch: number) => void
    ): void {
        const placements = this.placeAutoRegions(children, rows.length, false)
        const columnSizes = this.autoTrackSizes(children, placements, true, columnsGap)
        const columnStarts = this.autoStarts(columnSizes, columnsGap)
        const rowStarts = this.autoStarts(rows, rowsGap)
        for (let index: int = 0; index < children.length; index++) {
            const child = children[index]
            if (!child.style.visible) continue
            const region = placements[index]
            const regionWidth = this.autoRegionExtent(columnSizes, columnsGap, region.track, region.trackSpan)
            const regionHeight = this.autoRegionExtent(rows, rowsGap, region.slot, region.slotSpan)
            const rowStart = GridSupport.startAt(rowStarts, region.slot)
            const startY = y + rowStart
            const cy = this.reverse ? y + height - rowStart - regionHeight : startY
            layout(child, index, x + GridSupport.startAt(columnStarts, region.track), cy, regionWidth, regionHeight)
        }
    }

    private placeAutoRegions(children: readonly ComponentNode[], slots: int, vertical: boolean): AutoRegion[] {
        const slotSpans: int[] = []
        const trackSpans: int[] = []
        for (let index: int = 0; index < children.length; index++) {
            const child = children[index]
            let slotSpan: int = vertical ? GridItemNode.getColumnSpan(child).toInt() : GridItemNode.getRowSpan(child).toInt()
            let trackSpan: int = vertical ? GridItemNode.getRowSpan(child).toInt() : GridItemNode.getColumnSpan(child).toInt()
            if (slotSpan < 1) slotSpan = 1
            if (slotSpan > slots) slotSpan = slots
            if (trackSpan < 1) trackSpan = 1
            slotSpans.push(slotSpan)
            trackSpans.push(trackSpan)
        }
        // Same children array, same slot count, same per-child spans → the
        // regions are the same as the last pass; spans are re-derived (O(N))
        // because a child's span can change without the array identity changing.
        if (this.cachedAutoChildren === children && this.cachedAutoSlots === slots && this.cachedAutoVertical === vertical
            && this.spansEqual(slotSpans, trackSpans)) {
            return this.cachedAutoPlacements
        }
        const occupancy = new AutoOccupancy(slots)
        const placements: AutoRegion[] = []
        for (let index: int = 0; index < children.length; index++) {
            placements.push(occupancy.place(slotSpans[index], trackSpans[index]))
        }
        this.cachedAutoChildren = children
        this.cachedAutoSlots = slots
        this.cachedAutoVertical = vertical
        this.cachedAutoSlotSpans = slotSpans
        this.cachedAutoTrackSpans = trackSpans
        this.cachedAutoPlacements = placements
        return placements
    }

    private spansEqual(slotSpans: int[], trackSpans: int[]): boolean {
        if (slotSpans.length !== this.cachedAutoSlotSpans.length) return false
        for (let index: int = 0; index < slotSpans.length; index++) {
            if (slotSpans[index] !== this.cachedAutoSlotSpans[index]) return false
            if (trackSpans[index] !== this.cachedAutoTrackSpans[index]) return false
        }
        return true
    }

    /*
    Sizes of the auto axis tracks. A track spanned by a single cell sizes to
    that child; a joined region grows its spanned tracks equally when the
    child needs more than their current sum (so a full-height rail makes the
    rows it spans tall enough).
    */
    private autoTrackSizes(children: readonly ComponentNode[], placements: AutoRegion[], horizontal: boolean, gap: number): number[] {
        const sizes: number[] = []
        for (let index: int = 0; index < children.length; index++) {
            const region = placements[index]
            const size: number = children[index].style.visible
                ? (horizontal ? children[index].boxWidth : children[index].boxHeight)
                : 0
            while (sizes.length < region.track + region.trackSpan) sizes.push(0)
            if (region.trackSpan === 1) {
                if (sizes[region.track] < size) sizes[region.track] = size
            } else {
                let sum: number = (region.trackSpan - 1) * gap
                for (let t: int = region.track; t < region.track + region.trackSpan; t++) {
                    sum += sizes[t]
                }
                if (sum < size) {
                    const share = (size - sum) / region.trackSpan
                    for (let t: int = region.track; t < region.track + region.trackSpan; t++) {
                        sizes[t] += share
                    }
                }
            }
        }
        return sizes
    }

    private autoRegionExtent(sizes: number[], gap: number, start: int, span: int): number {
        let extent: number = (span - 1) * gap
        const end: int = start + span
        for (let t: int = start; t < end; t++) {
            extent += t < sizes.length ? sizes[t] : 0.0
        }
        return extent
    }

    /*
    Prefix offsets for every track index at once — computing each child's
    start by summing its predecessors is O(children * tracks) per pass;
    indexing a prefix array makes the pass linear. Index reads beyond
    [sizes.length] return the final offset.
    */
    private autoStarts(sizes: number[], gap: number): number[] {
        const starts: number[] = []
        let offset: number = 0
        for (let t: int = 0; t < sizes.length; t++) {
            starts.push(offset)
            offset += sizes[t] + gap
        }
        starts.push(offset)
        return starts
    }

    private static startAt(starts: number[], index: int): number {
        return index < starts.length ? starts[index] : starts[starts.length - 1]
    }

    private computePhaseIndex(node: ComponentNode, mainFlow: boolean, lengths: Lengths): int {
        const phaseIndex = this.phaseIndex(node)
        return mainFlow && phaseIndex < lengths.count ? phaseIndex : 0
    }
}
