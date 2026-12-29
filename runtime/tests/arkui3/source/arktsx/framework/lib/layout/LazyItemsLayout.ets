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

import { ComponentNode } from "../components/component"
import { Span } from "./span"
import { IntegerRangeWithSpan } from "./IntegerRangeWithSpan"
import { Orientation } from "./policy"
import { IntegerRange } from "./IntegerRange"
import { OrientationHelper, OrientationSupport } from "./OrientationSupport"
import { LazyNode } from "./LazyComponent"
import { scheduleCallback } from "arkui.incremental.runtime"
import { Direction } from "./direction"
import { Position } from "./position"
import { FlowLayoutImpl } from "./flow"
import { Alignment } from "./alignment"
import { Lengths } from "../graphics/length"
import { GridDirection } from "./gridDirection"
import { GridLayoutImpl } from "./gridLayout"

/** @internal */
export interface SpanProvider {
    mainSpan(node: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span
    childMainSpan(child: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span
}

/**
 * Computes items visible range and span during layout.
 * @internal
 */
class LazyItemsLayoutSupport {
    // @SuppressWarnings("late-initialization")
    private lazyNode!: LazyNode
    // @SuppressWarnings("late-initialization")
    private spanProvider!: SpanProvider
    private gap: number = 0

    private visibleRangeWithSpan: IntegerRangeWithSpan = IntegerRangeWithSpan.empty()
    private activeRangeSpan: Span = Span.empty()
    private itemIndex: long = 0

    constructor(lazyNode: LazyNode, spanProvider: SpanProvider, gap: number) {
        this.reset(lazyNode, spanProvider, gap)
    }

    /**
     * Resets this support object for reuse in a new layout pass,
     * avoiding allocation of a new LazyItemsLayoutSupport each frame.
     */
    reset(
        lazyNode: LazyNode,
        spanProvider: SpanProvider,
        gap: number
    ): void {
        this.lazyNode = lazyNode
        this.spanProvider = spanProvider
        this.gap = gap
        this.itemIndex = 0
        this.visibleRangeWithSpan = IntegerRangeWithSpan.empty()
        this.activeRangeSpan = Span.empty()
    }

    onAfterLayoutChild(child: ComponentNode): void {
        const itemSpan = this.spanProvider.childMainSpan(child)
        const itemSpanWithGap = Span.createWithLength(itemSpan.from, (itemSpan.length + this.gap).toInt())

        if (itemSpanWithGap.hasIntersection(this.lazyNode.viewPort())) {
            if (this.visibleRangeWithSpan.range.isEmpty()) {
                this.visibleRangeWithSpan.range.set(IntegerRange.createWithSize(this.itemIndex, 1))
                this.visibleRangeWithSpan.span.set(itemSpan)
            }
            else {
                this.visibleRangeWithSpan.range.last = this.itemIndex
                if (this.lazyNode.hasTrailingGap(this.itemIndex))
                    this.visibleRangeWithSpan.span.to = itemSpanWithGap.to
                else
                    this.visibleRangeWithSpan.span.to = itemSpan.to
            }
        }
        this.activeRangeSpan.join(itemSpan)
        this.itemIndex++
    }

    adjustPositionBeforeLayoutChildren(node: ComponentNode, x: number, y: number): Position {
        const lazyNode = node as LazyNode
        if (lazyNode.pendingActiveRangeUpdate) {
            return new Position(x.toFloat(), y.toFloat())
        }

        let newX: float = x.toFloat()
        let newY: float = y.toFloat()
        if (lazyNode.pendingComputeOffsetAsync) {
            const mainPos: float = (lazyNode.model.visibleSpan.to - this.spanProvider.mainSpan(lazyNode).length).toFloat()
            if (lazyNode.orientation() == Orientation.Vertical)
                newY = mainPos
            else
                newX = mainPos
        }
        return new Position(newX, newY)
    }

    onAfterLayoutChildren(node: ComponentNode, x: number, y: number): void {
        const lazyNode = node as LazyNode
        if (lazyNode.pendingActiveRangeUpdate) {
            return
        }

        this.visibleRangeWithSpan.range.clip(lazyNode.model.entireRange)

        // position this local view port in the global items range
        this.visibleRangeWithSpan.range.translate(lazyNode.model.activeRange.first)

        lazyNode.model.activeSpan.set(this.activeRangeSpan)
        lazyNode.model.visibleRangeWithSpan.set(this.visibleRangeWithSpan)

        if (lazyNode.pendingComputeOffsetAsync) {
            lazyNode.pendingComputeOffsetAsync = false
            const offset: float = (lazyNode.viewPort().from - (lazyNode.orientation() == Orientation.Vertical ? y : x)).toFloat()

            scheduleCallback(() => {
                lazyNode.setOffset(offset, Direction.Backward, true, true, offset)
            })
        }

        lazyNode.maybeSendEvent()
        lazyNode.validate()
    }
}

/** @internal */
export class LazyListItemsLayoutImpl extends FlowLayoutImpl implements SpanProvider {
    constructor(orientation: Orientation, alignment: Alignment, gap: number) {
        super(orientation, alignment, gap)
    }

    private layoutSupport: LazyItemsLayoutSupport | undefined = undefined

    protected override layoutChild(child: ComponentNode, x: number, y: number, width?: number, height?: number): void {
        super.layoutChild(child, x, y, width, height)
        this.layoutSupport?.onAfterLayoutChild(child)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        super.layout(node, x, y)
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        let support = this.layoutSupport
        if (!support) {
            support = new LazyItemsLayoutSupport(node as LazyNode, this, this.gap)
            this.layoutSupport = support
        } else {
            support.reset(node as LazyNode, this, this.gap)
        }

        const position = support.adjustPositionBeforeLayoutChildren(node, x, y)

        super.layoutChildren(node, children, position.x, position.y, width, height)
        support.onAfterLayoutChildren(node, position.x, position.y)
    }

    childMainSpan(child: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span {
        return OrientationSupport(this.orientation).getMainSpan(child)
    }

    mainSpan(node: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span {
        return OrientationSupport(this.orientation).getMainSpan(node)
    }

    protected override adjustGapCount(node: ComponentNode, gapCount: int): int {
        const lazyNode = node as LazyNode
        return lazyNode.hasTrailingGap() ? gapCount + 1 : gapCount
    }
}

/** @internal */
export class LazyGridItemsLayoutImpl extends GridLayoutImpl implements SpanProvider {
    constructor(direction: GridDirection, columns: Lengths, rows: Lengths) {
        super(direction, columns, rows)
    }

    private layoutSupport: LazyItemsLayoutSupport | undefined = undefined
    private parentSpan: Span = Span.empty()
    private parentOffset: number = 0

    layout(node: ComponentNode, x: number, y: number): void {
        super.layout(node, x, y)
    }

    protected override layoutChild(child: ComponentNode, x: number, y: number, width?: number, height?: number): void {
        super.layoutChild(child, x, y, width, height)
        this.layoutSupport?.onAfterLayoutChild(child)
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        const lazyNode = node as LazyNode

        this.parentSpan = this.mainSpan(lazyNode, x, y, width, height)
        this.parentOffset = lazyNode.scrollAdapter?.contentOffset ?? 0

        const gap = this.orientation() == Orientation.Vertical ? this.rows.getPixelsForGap(height) : this.columns.getPixelsForGap(width)
        let support = this.layoutSupport
        if (!support) {
            support = new LazyItemsLayoutSupport(lazyNode, this, gap)
            this.layoutSupport = support
        } else {
            support.reset(lazyNode, this, gap)
        }

        const position = support.adjustPositionBeforeLayoutChildren(node, x, y)
        super.layoutChildren(node, children, position.x, position.y, width, height)
        support.onAfterLayoutChildren(node, position.x, position.y)
    }

    childMainSpan(child: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span {
        const cy: number = y !== undefined ? y : child.localY
        const ch: number = height !== undefined ? height : child.boxHeight
        const cx: number = x !== undefined ? x : child.localX
        const cw: number = width !== undefined ? width : child.boxWidth
        const childSpan = this.grid.vertical ?
            Span.createWithLength((cy - this.parentOffset).toInt(), ch.toInt()) :
            Span.createWithLength((cx - this.parentOffset).toInt(), cw.toInt())
        childSpan.intersect(this.parentSpan)
        return childSpan
    }

    mainSpan(node: ComponentNode, x?: number, y?: number, width?: number, height?: number): Span {
        return this.grid.vertical ?
            Span.createWithLength(0, height!.toInt()) :
            Span.createWithLength(0, width!.toInt())
    }

    private orientation(): Orientation {
        return this.grid.vertical ? Orientation.Vertical : Orientation.Horizontal
    }
}
