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
import { clamp } from '../utils'
import { ComponentNode } from "../components/component"
import { Length, Lengths } from "../graphics/length"
import { Constraints } from "./constraints"
import { GridDirection, isVerticalGridDirection, orientationFromGridDirection } from "./gridDirection"
import { GridItemNode } from "./gridItem"
import { GridLayoutImpl } from "./gridLayout"
import { Layout } from "./layout"
import { ScrollAdapter } from "./scrollAdapter"
import { Orientation, SizePolicy } from "./policy"
import { getHeightForConstraints, getWidthForConstraints } from "./utils"
import { LayoutViolation } from "./layoutViolation"

export enum AdaptiveMode {
    Off,
    Repeat,
    MinSize,
    MaxSize,
    AutoGap,
    RepeatSplit,
    MinSizeSplit,
    MaxSizeSplit,
}

@memo
export function AdaptiveGridLayout(
    direction: GridDirection,
    columns: Lengths, rows: Lengths,
    columnsMode: AdaptiveMode = AdaptiveMode.Off, rowsMode: AdaptiveMode = AdaptiveMode.Off,
    adapter?: ScrollAdapter
): Layout {
    return new AdaptiveGridLayoutImpl(columnsMode, rowsMode, direction, columns, rows, adapter)
}

class AdaptiveGridLayoutImpl implements Layout {
    private gridLayout?: GridLayoutImpl
    private cacheWidth: number = -Infinity
    private cacheHeight: number = -Infinity
    private cacheColumns: number = 0
    private cacheRows: number = 0

    private readonly columnsMode: AdaptiveMode
    private readonly rowsMode: AdaptiveMode
    private readonly direction: GridDirection
    private readonly columns: Lengths
    private readonly rows: Lengths
    private readonly adapter?: ScrollAdapter

    constructor(
        columnsMode: AdaptiveMode,
        rowsMode: AdaptiveMode,
        direction: GridDirection,
        columns: Lengths,
        rows: Lengths,
        adapter?: ScrollAdapter
    ) {
        this.adapter = adapter
        this.rows = rows
        this.columns = columns
        this.direction = direction
        this.rowsMode = rowsMode
        this.columnsMode = columnsMode
    }

    measure(node: ComponentNode, constraints: Constraints): void {
        let columnsAdaptive: Lengths
        let rowsAdaptive: Lengths
        if (isVerticalGridDirection(this.direction)) {
            columnsAdaptive = this.columnsAdaptive(node, constraints, spannedTracks(node, true))
            rowsAdaptive = this.rowsAdaptive(node, constraints, Math.ceil(spannedTracks(node, false) / columnsAdaptive.count))
        } else {
            rowsAdaptive = this.rowsAdaptive(node, constraints, spannedTracks(node, false))
            columnsAdaptive = this.columnsAdaptive(node, constraints, Math.ceil(spannedTracks(node, true) / rowsAdaptive.count))
        }
        if (this.gridLayout === undefined) {
            this.gridLayout = new GridLayoutImpl(this.direction, columnsAdaptive, rowsAdaptive, this.adapter)
        }
        this.gridLayout!.measure(node, constraints)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        this.gridLayout?.layout(node, x, y)
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        this.gridLayout?.debugDescribeChildViolations(node, out)
    }

    private columnsAdaptive(node: ComponentNode, constraints: Constraints, maxColumns: number): Lengths {
        let result = this.columns
        if (isAdaptiveAllowable(
            this.columnsMode, this.columns,
            node.style.widthPolicy,
            this.getScrollableOrientation(),
            Orientation.Horizontal
        )) {
            const width = getWidthForConstraints(node, constraints)
            result = getAdaptiveLengths(
                this.columnsMode, this.columns, width - node.style.padding.amountByX, maxColumns
            )
            if (this.cacheWidth !== width || this.cacheColumns !== result.count) {
                this.cacheWidth = width
                this.cacheColumns = result.count
                this.gridLayout = undefined
            }
        } else if (this.cacheWidth !== -Infinity) {
            this.cacheWidth = -Infinity
            this.gridLayout = undefined
        }
        return result
    }

    private rowsAdaptive(node: ComponentNode, constraints: Constraints, maxRows: number): Lengths {
        let result = this.rows
        if (isAdaptiveAllowable(
            this.rowsMode, this.rows,
            node.style.heightPolicy,
            this.getScrollableOrientation(),
            Orientation.Vertical
        )) {
            const height = getHeightForConstraints(node, constraints)
            result = getAdaptiveLengths(
                this.rowsMode, this.rows, height - node.style.padding.amountByY, maxRows
            )
            if (this.cacheHeight !== height || this.cacheRows !== result.count) {
                this.cacheHeight = height
                this.cacheRows = result.count
                this.gridLayout = undefined
            }
        } else if (this.cacheHeight !== -Infinity) {
            this.cacheHeight = -Infinity
            this.gridLayout = undefined
        }
        return result
    }

    private getScrollableOrientation(): Orientation | undefined {
        if (this.adapter !== undefined) return orientationFromGridDirection(this.direction)
        return undefined
    }
}

function isAdaptiveAllowable(
    mode: AdaptiveMode,
    length: Lengths,
    sizePolicy: SizePolicy | undefined,
    scrollableDirection: Orientation | undefined,
    adaptationDirection: Orientation
): boolean {
    return mode !== AdaptiveMode.Off
            && sizePolicy !== SizePolicy.Wrapped
            && scrollableDirection !== adaptationDirection
            && length.pixels > 0 && length.percents === 0 && length.fractions === 0
}

/*
How many cross-axis tracks the children actually need: a child with a
[columnSpan] of 3 consumes three columns, so capping the adaptive track
count by the child count alone starves joined-cell layouts. Spans on the
flow axis are divided by the (already known) track count below.
*/
function spannedTracks(node: ComponentNode, crossAxis: boolean): number {
    let total: number = 0
    for (let index: int = 0; index < node.components.length; index++) {
        const span = crossAxis
            ? GridItemNode.getColumnSpan(node.components[index])
            : GridItemNode.getRowSpan(node.components[index])
        total += Math.max(span, 1)
    }
    return Math.max(total, node.components.length > 0 ? 1 : 0)
}

function getAdaptiveLengths(
    mode: AdaptiveMode,
    lengths: Lengths,
    maxSize: number,
    componentsCount: number
): Lengths {
    let result = lengths
    switch (mode) {
        case AdaptiveMode.Repeat: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const repeated = countRepeats(
                    [lengths.pixels], maxSize,
                    Math.ceil(componentsCount / pixelsArray.length),
                    lengths.gap?.value
                )
                if (repeated.count > 0) {
                    result = createAdaptiveLengths(pixelsArray, repeated.count * pixelsArray.length)
                    result.gap = lengths.gap
                }
            }
            break
        }
        case AdaptiveMode.MinSize: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const repeated = countRepeats(
                    [lengths.pixels], maxSize,
                    Math.ceil(componentsCount / pixelsArray.length),
                    lengths.gap?.value
                )
                if (repeated.count > 0) {
                    const allGapsPixels = (repeated.count * pixelsArray.length - 1) * (lengths.gap?.value ?? 0)
                    const mul = getTransformMul(maxSize, repeated.allPixels, allGapsPixels)
                    result = createAdaptiveLengths(pixelsArray, repeated.count * pixelsArray.length, mul)
                    result.gap = lengths.gap
                }
            }
            break
        }
        case AdaptiveMode.MaxSize: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const sourcePixels = lengths.pixels
                const maxCount = Math.ceil(componentsCount / pixelsArray.length)
                const repeated = countRepeats(
                    [sourcePixels], maxSize, maxCount,
                    lengths.gap?.value
                )
                if (repeated.allPixels !== maxSize && repeated.count < maxCount) {
                    repeated.allPixels += (repeated.count === 0 || lengths.gap === undefined ? 0.0 : lengths.gap!.value)
                            + sourcePixels
                    repeated.count = repeated.count + 1
                }
                const allGapsPixels = Math.max(
                    (repeated.count * pixelsArray.length - 1) * (lengths.gap?.value ?? 0), 0
                )
                const mul = getTransformMul(maxSize, repeated.allPixels, allGapsPixels)
                result = createAdaptiveLengths(pixelsArray, repeated.count * pixelsArray.length, clamp(mul, 0, 1))
                result.gap = lengths.gap
            }
            break
        }
        case AdaptiveMode.AutoGap: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length >= 2) {
                const allPixelsWithoutGap = pixelsArray.reduce((amount: number, value: number): number => amount + value)
                result = createAdaptiveLengths(pixelsArray, pixelsArray.length)
                result.gap = Length.dp(Math.max(maxSize - allPixelsWithoutGap, 0) / (pixelsArray.length - 1))
            }
            break
        }
        case AdaptiveMode.RepeatSplit: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const repeated = countRepeats(pixelsArray, maxSize, componentsCount, lengths.gap?.value)
                if (repeated.count > 0) {
                    result = createAdaptiveLengths(pixelsArray, repeated.count)
                    result.gap = lengths.gap
                }
            }
            break
        }
        case AdaptiveMode.MinSizeSplit: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const repeated = countRepeats(pixelsArray, maxSize, componentsCount, lengths.gap?.value)
                if (repeated.count > 0) {
                    const allGapsPixels = (repeated.count - 1) * (lengths.gap?.value ?? 0)
                    const mul = getTransformMul(maxSize, repeated.allPixels, allGapsPixels)
                    result = createAdaptiveLengths(pixelsArray, repeated.count, mul)
                    result.gap = lengths.gap
                }
            }
            break
        }
        case AdaptiveMode.MaxSizeSplit: {
            const pixelsArray = lengths.getAllPixels(Infinity)
            if (pixelsArray.length > 0) {
                const repeated = countRepeats(pixelsArray, maxSize, componentsCount, lengths.gap?.value)
                if (repeated.allPixels !== maxSize && repeated.count < componentsCount) {
                    repeated.allPixels += (repeated.count === 0 || lengths.gap === undefined ? 0.0 : lengths.gap!.value)
                            + pixelsArray[(repeated.count % pixelsArray.length).toInt()]
                    repeated.count = repeated.count + 1
                }
                const allGapsPixels = Math.max((repeated.count - 1) * (lengths.gap?.value ?? 0), 0)
                const mul = getTransformMul(maxSize, repeated.allPixels, allGapsPixels)
                result = createAdaptiveLengths(pixelsArray, repeated.count, clamp(mul, 0, 1))
                result.gap = lengths.gap
            }
            break
        }
        default:
            break
    }
    if (result.count === 0) {
        result = Lengths.create(Length.dp(0))
    }
    return result
}

interface RepeatResult {
    allPixels: number
    count: int
}

function countRepeats(lengths: number[], maxSize: number, componentsCount: number, gap: number = 0): RepeatResult {
    const result: RepeatResult = { allPixels: 0 - gap, count: 0 }
    for (let i = 0; i < componentsCount; ++i) {
        const newContentSize = result.allPixels + gap + lengths[i % lengths.length]
        if (newContentSize <= maxSize) {
            result.allPixels = newContentSize
            ++result.count
        } else {
            break
        }
    }
    result.allPixels = Math.max(0, result.allPixels)
    return result
}

function createAdaptiveLengths(lengths: number[], count: number, mul: number = 1): Lengths {
    const newLength: Length[] = []
    for (let i = 0; i < count; ++i) {
        newLength.push(Length.dp(lengths[i % lengths.length] * mul))
    }
    return Lengths.create(...newLength)
}

function getTransformMul(dstSize: number, contentSize: number, gapsSize: number): number {
    if (contentSize === gapsSize) {
        return 1
    }
    return (dstSize - gapsSize) / (contentSize - gapsSize)
}
