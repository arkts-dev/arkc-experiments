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
import { ComponentType } from "../components/types"
import { ComponentNode } from "../components/component"
import {
    DataNode,
    contextNode,
    scheduleCallback,
    IncrementalNode,
} from "arkui.incremental.runtime"
import {
    ItemsRangesEvent,
    ItemsRangesEventMask,
    ItemsRangesEventFlags,
    ItemsRangesComposite,
    ItemsRangesModel,
} from "./ItemsRanges"
import { IntegerRange, IntegerRangeBound } from "./IntegerRange"
import { IntegerRangeWithSpan } from "./IntegerRangeWithSpan"
import { Span } from "./span"
import { Direction } from "./direction"
import { NavigationRequest, NavigationPosition } from "./lazyNavigation"
import { LazyScrollAdapter } from "./LazyScrollAdapter"
import { ScrollAdapter } from "./scrollAdapter"
import { LazyOptions, LazyScrollableOptions, CapacityUnits } from "./LazyOptions"
import { Orientation } from "./policy"
import { FlowLayoutImpl } from "./flow"
import { trace, traceLazily, warn, assertWarnLazily, err } from "./LazyTrace"
import { describeNode } from "./layoutViolation"
import { GridLineConverter, IDENTITY_GRID_LINE_CONVERTER } from "./gridLineConverter"

/**
 * A listener for {@link ItemsRanges} changes.
 */
@memo()
export function OnItemsRangesChange(listener: (event: ItemsRangesEvent) => void, flags: ItemsRangesEventMask = ItemsRangesEventFlags.All.valueOf().toByte()): void {
    const node = contextNode<ComponentNode>(ComponentType.ComponentNode, "OnItemsRangesChange")

    if (node.isKind(ComponentType.LazyNode)) {
        // TODO: implement ListenerWithData when custom listener infrastructure is available
    }
    else {
        throw new Error('unexpected scope for OnItemsRangesChange')
    }
}

/** @internal */
export class UIUpdateEvent extends ItemsRangesEvent {
    constructor(event: UIUpdateEvent) {
        super(event.flags, event.itemsRanges, event.timestamp)
    }
}

/**
 * @internal
 */
@memo()
export function OnUIUpdate(listener: (event: UIUpdateEvent) => void): void {
    // TODO: implement with ListenerWithData
}

/**
 * @internal
 */
@memo()
export function UseLazyScrollState(
    adapter: LazyScrollAdapter,
    orientation: Orientation
): void {
    const node = contextNode<LazyNode>(ComponentType.LazyNode, "UseLazyScrollState")
    node.useScrollAdapter(adapter)
    // When the adapter offset changes (user scrolls), mark the lazy node as
    // geometry dirty so its layout re-runs and triggers validate() for range shifts.
    if (adapter.isAnimationChanged) {
        node.markGeometryDirty()
    }
}

/** @internal */
export function scheduleCallbackWithTrace(traceMsg?: string, callback?: () => void): void {
    scheduleCallback(() => {
        // @SuppressWarnings("implicit-truthiness")
        trace(traceMsg ? `scheduled callback: ${traceMsg}` : undefined)
        callback?.()
    })
}

/** @internal */
export function sendEvent(node: ComponentNode, event: ItemsRangesEvent, name: string, listener?: (event: ItemsRangesEvent) => void): void {
    scheduleCallback(() => {
        traceLazily(() => `sendEvent: ${event.toString()}`)
        listener?.(event)
    })
}

/** @internal */
export class Applier {
    private _dirty: boolean = false

    apply<T>(oldValue: T, newValue: T | undefined, defValue: T): T {
        this._dirty = this._dirty || oldValue != newValue
        return newValue ?? defValue
    }

    get dirty(): boolean {
        return this._dirty
    }
}

/**
 * @internal
 */
export abstract class LazyNode extends ComponentNode {
    private static readonly INITIAL_ITEMS_COUNT: long = 1

    protected constructor() {
        super(ComponentType.LazyNode)
        this.options = {
            capacity: 2,
            loadThreshold: 0,
            autoFitCapacity: true,
            capacityUnits: CapacityUnits.Pages
        }
        this.defaultOptions = this.options
    }

    private itemsRangesModel: ItemsRangesModel = ItemsRangesModel.empty()

    get model(): ItemsRangesModel {
        return this.itemsRangesModel
    }

    groups: LazyItemsGroup[] = new Array<LazyItemsGroup>()

    groupsDirty: boolean = true

    private _pendingActiveRangeUpdate: boolean = false

    get pendingActiveRangeUpdate(): boolean {
        return this._pendingActiveRangeUpdate
    }

    private navigationRequest?: NavigationRequest

    pendingComputeOffsetAsync: boolean = false

    // @SuppressWarnings("late-initialization")
    adapter!: LazyScrollAdapter

    gridSupport: GridLineConverter = IDENTITY_GRID_LINE_CONVERTER

    get scrollAdapter(): ScrollAdapter | undefined {
        const parent = this.parent as ComponentNode | undefined
        if (parent !== undefined && parent.layout instanceof FlowLayoutImpl) {
            return (parent.layout as FlowLayoutImpl).adapter
        }
        return undefined
    }

    options: LazyOptions
    protected defaultOptions: LazyOptions

    abstract gap(): number
    abstract orientation(): Orientation

    initialItemsCount(): long {
        return this.options.capacityUnits == CapacityUnits.Items ?
            this.options.capacity : LazyNode.INITIAL_ITEMS_COUNT
    }

    protected hasFixedItemSize(): boolean {
        return this.options.itemSize !== undefined
    }

    private fixedItemMainSize(withGap: boolean = false): number {
        if (!this.hasFixedItemSize()) {
            err(`fixed item size is not defined: ${describeNode(this)}`)
            return 0
        }
        const s = this.orientation() == Orientation.Horizontal ?
            this.options.itemSize!.width : this.options.itemSize!.height
        return withGap ? s + this.gap() : s
    }

    hasTrailingGap(index: long = this.model.activeRange.last): boolean {
        return !this.model.indexAtBound(index.toDouble(), IntegerRangeBound.Last)
    }

    private loadThresholdToFixedItemCount(): long | undefined {
        if (!this.hasFixedItemSize()) return undefined

        if (this.options.capacityUnits == CapacityUnits.Items) {
            return this.options.loadThreshold.toLong()
        }
        const viewPort = this.viewPort()
        return Math.floor(viewPort.length.toFloat() * this.options.loadThreshold / this.fixedItemMainSize()).toLong()
    }

    protected ensureCapacity(direction: Direction = Direction.Forward): boolean {
        const viewPort = this.viewPort()
        let result = false
        const snapshot = this.model.snapshot

        if (this.options.capacityUnits == CapacityUnits.Pages) {
            const activeSize = snapshot.activeSpan.length
            const capacitySize = viewPort.length * this.options.capacity
            if (activeSize < capacitySize && activeSize > 0) {
                const capacityInItems = Math.ceil((capacitySize.toFloat() / activeSize.toFloat()) * snapshot.activeRange.size.toFloat()).toLong()
                result = this.expandActiveRange(capacityInItems, direction)
            }
        }
        else if (this.options.capacityUnits == CapacityUnits.Items &&
                 snapshot.activeRange.size < this.options.capacity)
        {
            result = this.expandActiveRange(this.options.capacity, direction)
        }
        return result
    }

    protected expandActiveRange(size: long, direction: Direction = Direction.Forward): boolean {
        const oldSize = this.model.activeRange.size
        const newSize = this.model.rangesComposite.expandActiveRange(size, direction)
        if (newSize != oldSize) {
            traceLazily(() => `expandActiveRange: direction: ${Direction[direction]}, oldSize=${oldSize}, newSize=${newSize}`)
            this.computeChildrenItemsRanges()
            return true
        }
        return false
    }

    canShiftActiveRangeBehindViewport(direction: Direction): boolean {
        if (this.model.visibleRangeWithSpan.pendingComputeBound == boundByDirection(direction))
            return false

        const contentAtBound = this.model.visibleRangeWithSpan.span.boundByDirection(direction) ==
            this.viewPort().boundByDirection(direction)

        if (!contentAtBound) return false

        return !this.model.activeRangeAtBound(boundByDirection(direction))
    }

    protected shiftActiveRange(direction: Direction, inNavigation: boolean = false): boolean {
        return direction == Direction.Forward ?
            this.shiftActiveRangeForward(inNavigation) : this.shiftActiveRangeBackward(inNavigation)
    }

    protected shiftActiveRangeForward(inNavigation: boolean = false): boolean {
        if (!inNavigation &&
            (this.model.visibleRange.size == 0 ||
             this.model.visibleRangeAtBound(IntegerRangeBound.First) ||
             this.model.activeRangeAtBound(IntegerRangeBound.Last)))
        {
            return false
        }
        let loadThreshold: long = inNavigation ? 0 : (this.loadThresholdToFixedItemCount() ?? 0)

        let newIndex = this.model.visibleRange.first - loadThreshold

        if (newIndex <= this.model.activeRange.first && loadThreshold > 0) {
            newIndex = this.model.visibleRange.first
            if (assertWarnLazily(newIndex > this.model.activeRange.first,
                () => `shiftActiveRangeForward: unexpected state: ${this.model}: ${describeNode(this)}`))
            {
                return false
            }
        }
        this.model.rangesComposite.moveActiveRange(newIndex)

        traceLazily(() => `shiftActiveRangeForward: newIndex=${newIndex} activeRange=${this.model.activeRange}`)

        this.computeChildrenItemsRanges()
        return true
    }

    protected shiftActiveRangeBackward(inNavigation: boolean = false): boolean {
        if (!inNavigation &&
            (this.model.visibleRange.size == 0 ||
             this.model.activeRangeAtBound(IntegerRangeBound.First)))
        {
            return false
        }
        if (this.model.visibleRangeAtBound(IntegerRangeBound.Last)) {
            return this.ensureCapacity(Direction.Backward)
        }
        let loadThreshold: long = inNavigation ? 0 : (this.loadThresholdToFixedItemCount() ?? 0)
        let translate: long = this.model.activeRange.last - this.model.visibleRange.last

        if (loadThreshold >= translate) {
            loadThreshold = 0
        }

        translate = translate - loadThreshold
        this.model.rangesComposite.translateActiveRange(0 - translate)

        traceLazily(() => `shiftActiveRangeBackward: activeRange=${this.model.activeRange}`)

        this.computeChildrenItemsRanges()
        return true
    }

    override incrementalUpdateDone(parent?: IncrementalNode): void {
        super.incrementalUpdateDone(parent)
        if (!this.groupsDirty) return

        trace('incrementalUpdateDone: groups dirty')
        this.groups.splice(0, this.groups.length)
        let child: IncrementalNode | undefined = this.firstChild
        while (child) {
            const c = child
            if (c.isKind(ComponentType.ComponentNode) &&
                !c.isKind(ComponentType.ItemWrapperNode))
            {
                throw new Error('Unexpected node type in the lazy container')
            }
            const group = DataNode.extract<LazyItemsGroup>(ComponentType.LazyItemsGroupNode, c)
            if (group) this.groups.push(group)
            child = c.nextSibling
        }
        this.computeItemsRanges()
        this.groupsDirty = false
        // Allow the next layout pass to run validate() — the render tree
        // is up to date after incrementalUpdateDone, so blocking it would
        // prevent ensureCapacity() from expanding the initial active range.
        this._pendingActiveRangeUpdate = false
    }

    protected onChildChanged(node: IncrementalNode): void {
        super.onChildChanged(node)
        trace('onChildChanged')
        const group = DataNode.extract<LazyItemsGroup>(ComponentType.LazyItemsGroupNode, node)
        if (group) {
            trace(`onChildChanged: groups dirty - ${group}`)
            this.groupsDirty = true
        }
    }

    onResize(): void {
        this.validateCapacity()
    }

    onOrientation(orientation: Orientation): void {
        this.validateCapacity()
        this.markGeometryDirty()
    }

    protected validateCapacity(): void {
        if (!this.options.autoFitCapacity) return

        const pageSize = this.viewPort().length
        if (this.options.capacityUnits == CapacityUnits.Pages) {
            // nothing to validate for pages mode
        }
        else if (this.options.capacityUnits == CapacityUnits.Items) {
            if (this.hasFixedItemSize()) {
                const itemSize = this.fixedItemMainSize(true)
                const capacitySize = Math.floor(itemSize * this.options.capacity.toDouble()).toInt()
                if (capacitySize < pageSize * 2) {
                    const min = Math.ceil(pageSize * 2 / itemSize)
                    warn(`'capacity' is too small, forced to minimum: ${min}`)
                    this.options.capacity = min.toLong()
                }
            }
        }
    }

    computeItemsRanges(): void {
        trace(`computeItemsRanges`)

        if (this.model.rangesComposite.isEmpty()) {
            this.model.rangesComposite.set(ItemsRangesComposite.create(
                IntegerRange.createWithSize(0, this.initialItemsCount())))
            this.resetVisibleRange()
        }
        const origActiveRange = this.model.activeRange.copy()
        assertWarnLazily(!origActiveRange.isEmpty(),
            () => `activeRange is empty, model: ${this.model}: ${describeNode(this)}`)

        let size: long = 0
        const len = this.groups.length
        for (let i = 0; i < len; i++) {
            const group = this.groups[i]
            size += group.model.entireRange.size
        }
        this.model.rangesComposite.size = size

        if (this.model.activeRange.isEmpty() && !this.model.entireRange.hasIntersection(origActiveRange)) {
            const initialItemsCount = Math.min(size.toFloat(), this.initialItemsCount().toFloat()).toLong()
            this.model.activeRange.set(IntegerRange.createWithRange(size - initialItemsCount, size - 1))
            this.model.rangesComposite.clipActiveRange()
            this.navigateImpl(new NavigationRequest(this.model.activeRange.last, NavigationPosition.Last, 0, true))
        }
        this.computeChildrenItemsRanges()
    }

    private computeChildrenItemsRanges() {
        let first: long = 0
        const len = this.groups.length

        for (let i = 0; i < len; i++) {
            const group = this.groups[i]
            group.computeItemsRanges(first)

            const groupSize = group.model.entireRange.size
            first += groupSize
        }

        this.model.rangesComposite.clipActiveRange()
        this.maybeUpdateUI()
    }

    private resetVisibleRange(index: long = this.model.activeRange.first) {
        const size = Math.min(this.model.rangesComposite.size.toFloat(), this.initialItemsCount().toFloat()).toLong()
        this.model.visibleRangeWithSpan.range.set(IntegerRange.createWithSize(index, size))
        this.model.visibleRangeWithSpan.range.intersect(this.model.entireRange)
        this.model.visibleRangeWithSpan.span.set(this.viewPort())
    }

    navigate(request?: NavigationRequest): void {
        if (!request) return
        this.navigateImpl(request)
    }

    private navigateImpl(request: NavigationRequest) {
        trace(`navigation requested: ${request}`)

        request.index = this.model.entireRange.closest(request.index, 0)

        if (!this.model.entireRange.contains(request.index)) {
            trace(`navigation rejected: index out of range`)
            return
        }

        // Resolve an absolute (entire-content) offset into the item index to
        // navigate to plus the local offset to land at. Without this the
        // request offset is ignored and the navigation always snaps to the
        // active range start, which teleports scrollbar navigation to the
        // content beginning regardless of the requested position.
        // Free-sized content resolves through the estimated item size: the
        // landing may drift by the estimation error of the window, which is
        // zero for uniform items.
        let landingOffset: float = 0
        if (request.position == NavigationPosition.First && request.offset > 0) {
            const item = this.hasFixedItemSize() ? this.fixedItemMainSize(true) : this.estimatedItemMainSize()
            if (item > 0) {
                const offsetIndex = this.model.entireRange.closest((request.offset / item).toLong(), 0)
                request.index = offsetIndex
                landingOffset = (request.offset - offsetIndex.toFloat() * item).toFloat()
            }
        }

        const index = request.index
        this.resetVisibleRange(index)

        const direction = request.position == NavigationPosition.First ? Direction.Forward : Direction.Backward
        this.shiftActiveRange(direction, true)

        scheduleCallbackWithTrace('after `shiftActiveRange`', () => {
            this.navigationRequest = request
            // the teleport replaced the active range: refresh the adapter's
            // entire-content model and reset the offset (a stale offset from
            // the previous window would send validate() scrolling away from
            // the navigation target)
            this.updateScrollAdapter()
            this.setOffset(landingOffset, direction, false, true)
            trace(`navigation is pending: ${request}`)
        })
    }

    private _cachedViewPort: Span = Span.empty()
    private _cachedViewPortParentHeight: float = -1
    private _cachedViewPortParentWidth: float = -1

    viewPort(): Span {
        if (this.parent) {
            const p = this.parent as ComponentNode
            const isVertical = this.orientation() == Orientation.Vertical
            const dim = isVertical ? p.boxHeight : p.boxWidth
            const cachedDim = isVertical ? this._cachedViewPortParentHeight : this._cachedViewPortParentWidth
            if (cachedDim === dim) {
                return this._cachedViewPort
            }
            if (isVertical) {
                this._cachedViewPortParentHeight = dim
            } else {
                this._cachedViewPortParentWidth = dim
            }
            this._cachedViewPort = Span.createWithLength(0, dim.toInt())
            return this._cachedViewPort
        }
        return Span.empty()
    }

    updateScrollAdapter(): void {
        let isFreeSizedLazyContent = true
        let entireContentSize: float = this.adapter.contentSize
        let shiftOffset: float = 0
        if (this.hasFixedItemSize()) {
            // report offsets in entire-content coordinates so the value stays
            // continuous across active range shifts; for fixed-size content
            // the entire size is exact
            shiftOffset = (this.model.activeRange.first.toFloat() * this.fixedItemMainSize(true)).toFloat()
            isFreeSizedLazyContent = false
            const entireRange = IntegerRange.createWithRange(0, this.model.entireRange.last)
            entireContentSize = (entireRange.size.toFloat() * this.fixedItemMainSize(true)).toFloat()
        } else {
            // free-sized content: estimate the whole-content geometry from the
            // materialized window so offsets stay approximately continuous
            // (exactly, for uniform items) instead of jumping by a window size
            // on every range shift, and entire-content targets (scroll to
            // beginning, navigation offsets) resolve against the whole content
            // instead of collapsing onto the active window
            const estimate = this.estimatedItemMainSize()
            if (estimate > 0) {
                shiftOffset = (this.model.activeRange.first.toFloat() * estimate).toFloat()
                const entireRange = IntegerRange.createWithRange(0, this.model.entireRange.last)
                entireContentSize = (entireRange.size.toFloat() * estimate).toFloat()
            }
        }
        this.adapter.updateLazyModel(isFreeSizedLazyContent, entireContentSize, shiftOffset)
    }

    /** average laid-out main size of a materialized item, gaps included */
    private estimatedItemMainSize(): number {
        const activeSize = this.model.activeRange.size.toFloat()
        return activeSize > 0 ? this.adapter.contentSize.toFloat() / activeSize : 0
    }

    setOffset(offset: float, forceDirection?: Direction, hasRangeShift: boolean = false, setNow: boolean = false, currentOffset?: float): void {
        trace(`setOffset: offset=${offset}`)
        if (offset > this.adapter.scrollAmount) {
            this.adapter.setScrollAmount(offset, setNow)
        }
        if (hasRangeShift) {
            // refresh shiftOffset (entire-content base) before writing the
            // rebased offset so consumers observe a single continuous change
            this.updateScrollAdapter()
        }
        this.adapter.setOffsetWithRangeShift(offset, hasRangeShift, currentOffset)
        this.adapter.forceOffset(offset, forceDirection, false, setNow)
        if (!hasRangeShift) {
            this.updateScrollAdapter()
        }
    }

    useScrollAdapter(adapter: LazyScrollAdapter): void {
        this.adapter = adapter
        this.navigate(this.adapter.__navigationRequest)
        // adapter contentSize and the model ranges are consistent only right
        // after layout: sampling there keeps entireContentSize non-zero from
        // boot (the initial navigation resolves before the first layout, when
        // contentSize is still 0) and keeps the free-size estimate from
        // pairing an unclipped contentSize with a clipped active range at the
        // content end. Skipped while a range shift's offset rebase is pending:
        // that rebase pairs the shiftOffset refresh with the contentOffset
        // write, and refreshing the base alone here makes the tween report a
        // transient jump for one callback cycle.
        this.adapter.onLayout = () => {
            if (!this.pendingShiftRebase) this.updateScrollAdapter()
        }
    }

    private pendingShiftRebase: boolean = false

    @memo()
    useOptions(options: LazyScrollableOptions): void {
        const capacity = options.capacity
        if (capacity !== undefined) this.options.capacity = capacity
        const capacityUnits = options.capacityUnits
        if (capacityUnits !== undefined) this.options.capacityUnits = capacityUnits
        const loadThreshold = options.loadThreshold
        if (loadThreshold !== undefined) this.options.loadThreshold = loadThreshold
        const autoFitCapacity = options.autoFitCapacity
        if (autoFitCapacity !== undefined) this.options.autoFitCapacity = autoFitCapacity
        if (options.itemSize !== undefined) this.options.itemSize = options.itemSize
        this.options.onItemsRangesChange = options.onItemsRangesChange
    }

    maybeSendEvent(): void {
        // Compare before flush to avoid uint8 | corruption
        const activeChanged = !this.model.activeRange.equals(this.model.snapshot.activeRange)
        const entireChanged = !this.model.entireRange.equals(this.model.snapshot.entireRange)
        this.model.flush()
        if (activeChanged || entireChanged) {
            const event = this.model.maybeCreateEvent(3 as ItemsRangesEventMask)
            if (event) {
                sendEvent(this, event, "ItemsRangesEvent", this.options.onItemsRangesChange)
            }
        }
    }

    maybeUpdateUI(): void {
        // Compare current ranges with snapshot before flush — snapshot lags behind
        // current when ranges changed, so inequality means change occurred.
        // This avoids 2 IntegerRange.copy() allocations per call.
        const activeChanged = !this.model.activeRange.equals(this.model.snapshot.activeRange)
        const entireChanged = !this.model.entireRange.equals(this.model.snapshot.entireRange)
        this.model.flush()
        if (this.groupsDirty || activeChanged || entireChanged) {
            this._pendingActiveRangeUpdate = true
            const event = this.model.maybeCreateEvent(3 as ItemsRangesEventMask)
            if (event) {
                sendEvent(this, event, "UIUpdateEvent", this.options.onItemsRangesChange)
            }
        }
    }

    onActiveRangeUpdate(activeRange: IntegerRange): void {
        if (this.pendingActiveRangeUpdate && this.model.activeRange.equals(activeRange)) {
            this._pendingActiveRangeUpdate = false
            trace(`onActiveRangeUpdate: ${activeRange}`)
        }
    }

    /**
     * Performs validity check of the current UI/model state.
     */
    validate(): void {
        this.resolveNavigationRequest()
        if (this.ensureCapacity(this.adapter.direction)) {
            this.scheduleRangeShiftRebase(this.adapter.direction)
            this.maybeSendEvent()
            return
        }

        const direction = this.adapter.direction
        const needShiftActiveRange = this.checkNeedsShift(direction)
        traceLazily(() => `validate: dir=${direction} needShift=${needShiftActiveRange} offset=${this.adapter.contentOffset} visible=${this.model.visibleRange} active=${this.model.activeRange}`)

        if (needShiftActiveRange) {
            if (this.shiftActiveRange(direction)) {
                this.scheduleRangeShiftRebase(direction)
            }
        }
        this.maybeSendEvent()
    }

    /**
     * Pair a range change (window shift or capacity expansion) with an offset
     * rebase in entire-content coordinates: the window base moves by
     * (newBase - oldBase), so the local offset must move by the opposite delta
     * to keep the viewport and the reported offset continuous.
     *
     * The offset is re-read at rebase time - an in-flight animation keeps
     * progressing between the range change and this callback, and rebasing a
     * stale offset rolls the content back by exactly that progress.
     */
    private scheduleRangeShiftRebase(direction: Direction): void {
        const preShiftBase = this.adapter.shiftOffset
        this.pendingShiftRebase = true
        scheduleCallbackWithTrace('after shiftActiveRange', () => {
            const currentOffset = this.adapter.contentOffset
            this.updateScrollAdapter()
            const newOffset = (currentOffset + preShiftBase - this.adapter.shiftOffset).toFloat()
            this.setOffset(newOffset, direction, true, true, currentOffset)
            this.pendingShiftRebase = false
        })
    }

    // Offset read at the previous validate() call, used to estimate scroll
    // velocity between consecutive validations.
    private lastValidatedOffset: number | undefined = undefined

    /**
     * Distance the viewport traveled between the two most recent validations,
     * used as a velocity estimate for prefetching. Returns 0 unless the travel
     * direction matches [direction], so jitter opposite to the scroll direction
     * never widens the prefetch margin.
     */
    private scrollTravel(direction: Direction): number {
        const offset = this.adapter.contentOffset.toFloat()
        const last = this.lastValidatedOffset
        this.lastValidatedOffset = offset
        if (last == undefined) return 0
        const travel = offset - last
        if (direction == Direction.Forward) return travel > 0 ? travel : 0
        return travel < 0 ? -travel : 0
    }

    private checkNeedsShift(direction: Direction): boolean {
        const viewPort = this.viewPort()
        const snapshot = this.model.snapshot

        if (this.options.capacityUnits == CapacityUnits.Pages) {
            let space: number = Number.POSITIVE_INFINITY
            let loadThreshold: number = 0

            if (direction == Direction.Backward) {
                space = viewPort.from - snapshot.activeSpan.from
            } else if (direction == Direction.Forward) {
                space = snapshot.activeSpan.to - viewPort.to
            }
            loadThreshold = viewPort.length * this.options.loadThreshold

            // Velocity-aware prefetch: with the default loadThreshold of 0 the
            // shift fires exactly at the content edge, so the frame composing
            // the new range lands mid-scroll as a visible hitch. Shift early by
            // the per-validation travel (doubled, capped at 3/4 viewport) so
            // composition hides behind already materialized content. The margin
            // is 0 whenever the viewport is not moving in [direction].
            const travel = this.scrollTravel(direction)
            if (travel > 0) {
                const margin = 2 * travel
                const cap = 0.75 * viewPort.length
                loadThreshold += margin < cap ? margin : cap
            }

            return space <= loadThreshold
        }
        else if (this.options.capacityUnits == CapacityUnits.Items) {
            let space: long = Number.POSITIVE_INFINITY.toLong()

            if (direction == Direction.Backward) {
                space = this.model.visibleRange.first - this.model.activeRange.first
            } else if (direction == Direction.Forward) {
                space = this.model.activeRange.last - this.model.visibleRange.last
            }
            // @SuppressWarnings("mixed-numeric-comparison")
            return space <= this.options.loadThreshold
        }
        return false
    }

    private resolveNavigationRequest(request?: NavigationRequest) {
        if (!request) request = this.navigationRequest
        this.navigationRequest = undefined
        if (request) {
            trace(`navigation resolved: ${request}`)
        }
    }
}

/** @internal */
export class LazyItemsGroup {
    constructor(host: LazyNode) {
        this._host = host
    }

    private readonly _host: LazyNode

    get host(): LazyNode {
        return this._host
    }

    private itemsRangesModel: ItemsRangesModel = ItemsRangesModel.empty()

    get model(): ItemsRangesModel {
        return this.itemsRangesModel
    }

    updateCount(count: long): void {
        const currentSize = this.model.entireRange.size
        if (currentSize != count) {
            this.model.rangesComposite.size = count
            this._host.markGeometryDirty()
            scheduleCallbackWithTrace('after `updateCount`', () => {
                this._host.computeItemsRanges()
            })
            trace(`updateCount: items count changed from ${currentSize} to ${count}`)
        }
    }

    computeItemsRanges(first: long): void {
        const composite = this.model.rangesComposite
        const currentSize = composite.size
        // Update entire range in-place instead of creating new ItemsRangesComposite
        composite.entireRange.set(IntegerRange.createWithSize(first, currentSize))
        // Update active range: intersect host's active range with our entire range
        composite.activeRange.set(this._host.model.activeRange)
        composite.activeRange.intersect(composite.entireRange)
        composite.clipActiveRange()
        // Reset visible range in-place instead of creating new IntegerRangeWithSpan
        this.model.visibleRangeWithSpan.range.set(undefined)
        this.model.visibleRangeWithSpan.span.set(undefined)
        this.model.visibleRangeWithSpan.pendingComputeBound = undefined
    }
}

function boundByDirection(direction: Direction): IntegerRangeBound {
    return direction == Direction.Forward ? IntegerRangeBound.Last : IntegerRangeBound.First
}
