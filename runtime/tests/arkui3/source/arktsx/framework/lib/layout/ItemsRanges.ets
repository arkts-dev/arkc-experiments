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

import { Consumable, getTimestamp } from "arktsx.graphics"
import { IntegerRangeWithSpan } from "./IntegerRangeWithSpan"
import { IntegerRange, IntegerRangeBound } from "./IntegerRange"
import type { OnItemsRangesChange } from "./LazyComponent"
import { Span } from "./span"
import { Direction } from "./direction"

/**
 * The ranges of items indexes defined by {@link Items} in a lazy scrollable container.
 *
 * @see LazyScrollableColumn
 * @see LazyScrollableRow
 */
export interface ItemsRanges {
    /**
     * The range of the currently displayed items (including partially displayed items).
     */
    readonly visibleRange: IntegerRange

    /**
     * The range of the items currently loaded into the scrollable content.
     * The {@link activeRange} changes as new items are loaded lazily.
     * The {@link activeRange} includes the {@link visibleRange}.
     *
     * @see LazyScrollableFlowStyle.capacity
     */
    readonly activeRange: IntegerRange

    /**
     * The range of all the items indexes declared with {@link Items}.
     * The {@link entireRange} includes the {@link activeRange}.
     */
    readonly entireRange: IntegerRange
}

/**
 * @internal
 */
export class ItemsRangesImpl implements ItemsRanges {
    readonly visibleRange: IntegerRange
    readonly activeRange: IntegerRange
    readonly entireRange: IntegerRange

    constructor(
        visibleRange: IntegerRange = IntegerRange.empty(),
        activeRange: IntegerRange = IntegerRange.empty(),
        entireRange: IntegerRange = IntegerRange.empty()
    ) {
        this.entireRange = entireRange
        this.activeRange = activeRange
        this.visibleRange = visibleRange
    }

    static empty(): ItemsRangesImpl {
        return new ItemsRangesImpl()
    }

    copy(): ItemsRangesImpl {
        return new ItemsRangesImpl(
            this.visibleRange.copy(),
            this.activeRange.copy(),
            this.entireRange.copy()
        )
    }

    toString(): string {
        return `[entireRange=${this.entireRange}, ` +
            `activeRange=${this.activeRange}, ` +
            `visibleRange=${this.visibleRange}]`
    }
}

/**
 * The {@link ItemsRangesEvent} flags.
 */
export enum ItemsRangesEventFlags {
    EntireRange     = 1,
    ActiveRange     = 2,
    VisibleRange    = 4,
    All             = EntireRange | ActiveRange | VisibleRange
}

/**
 * The mask of the {@link ItemsRangesEventFlags}.
 */
export type ItemsRangesEventMask = byte

/**
 * The event sent to notify of an update in a {@link ItemsRanges}.
 *
 * The event is handled by the {@link OnItemsRangesChange} listener.
 *
 * @see OnItemsRangesChange
 */
export class ItemsRangesEvent extends Consumable {
    public readonly flags: ItemsRangesEventMask
    public readonly itemsRanges: ItemsRanges
    public readonly timestamp: long

    constructor(
        /**
         * Indicates what has actually changed in the {@link itemsRanges}.
         */
        flags: ItemsRangesEventMask,
        /**
         * The {@link ItemsRanges} that has changed.
         */
        itemsRanges: ItemsRanges = ItemsRangesImpl.empty(),
        /**
         * The timestamp of the event.
         */
        timestamp: long = 0
    ) {
        super()
        this.timestamp = timestamp
        this.itemsRanges = itemsRanges
        this.flags = flags
    }

    /**
     * Checks if the event has the flags.
     */
    has(flags: ItemsRangesEventMask): boolean {
        return (this.flags & flags) != 0
    }

    toString(): string {
        return `[itemsRanges=${this.itemsRanges}, flags=${this.flags}, timestamp=${this.timestamp}]`
    }
}

/**
 * @internal
 *
 * Manages constraint of the active (inner) range within the bounds of the entire (outer) range.
 */
export class ItemsRangesComposite {
    private _entire: IntegerRange
    private readonly _active: IntegerRangeWithSpan

    protected constructor(
        _entire: IntegerRange,
        _active: IntegerRangeWithSpan
    ) {
        this._active = _active
        this._entire = _entire
        this.clipActiveRange()
    }

    static empty(): ItemsRangesComposite {
        return ItemsRangesComposite.create()
    }

    static create(
        entire: IntegerRange = IntegerRange.empty(),
        active: IntegerRange = entire.copy()
    ): ItemsRangesComposite {
        return new ItemsRangesComposite(entire, IntegerRangeWithSpan.create(active))
    }

    clipActiveRange(): void {
        this._active.range.intersect(this._entire)
    }

    get entireRange(): IntegerRange {
        return this._entire
    }

    set entireRange(entire: IntegerRange) {
        this._entire = entire.copy()
        this.clipActiveRange()
    }

    get activeRange(): IntegerRange {
        return this._active.range
    }

    set activeRange(active: IntegerRange) {
        this._active.range = active.copy()
        this.clipActiveRange()
    }

    get activeRangeSpan(): Span {
        return this._active.span
    }

    get size(): long {
        return this._entire.size
    }

    set size(size: long) {
        this._entire.size = size
        this.clipActiveRange()
    }

    copy(): ItemsRangesComposite {
        return new ItemsRangesComposite(
            this._entire.copy(),
            this._active.copy(),
        )
    }

    set(range: ItemsRangesComposite): void {
        this._entire = range.entireRange.copy()
        this._active.range = range.activeRange.copy()
    }

    translate(value: long): void {
        this._entire.translate(value)
        this._active.range.translate(value)
    }

    /**
     * Translates the active range and clips.
     */
    translateActiveRange(value: long): void {
        this._active.range.translate(value)
        this.clipActiveRange()
    }

    move(value: long): void {
        this.translate(value - this._entire.first)
    }

    /**
     * Moves the active range and clips.
     */
    moveActiveRange(value: long): void {
        this.translateActiveRange(value - this._active.range.first)
    }

    /**
     * Expands the active range from the first index forward, or from the last index backward and clips.
     *
     * @return the actual new size
     */
    expandActiveRange(size: long, direction: Direction = Direction.Forward): long {
        if (direction == Direction.Forward) {
            this._active.range.size = size
        }
        else {
            this._active.range.move(this._active.range.last - size + 1)
            this._active.range.size = size
        }
        this.clipActiveRange()
        return this.activeRange.size
    }

    isEmpty(): boolean {
        return this._entire.isEmpty()
    }

    toString(): string {
        return `[entireRange=${this._entire}, activeRange=${this._active}]`
    }
}

/**
 * @internal
 */
export class ItemsRangesModel {
    public readonly rangesComposite: ItemsRangesComposite
    public readonly visibleRangeWithSpan: IntegerRangeWithSpan
    private readonly withSnapshot: boolean
    private readonly _snapshot: ItemsRangesModel | undefined

    protected constructor(
        rangesComposite: ItemsRangesComposite = ItemsRangesComposite.empty(),
        visibleRangeWithSpan: IntegerRangeWithSpan = IntegerRangeWithSpan.empty(),
        withSnapshot: boolean = true,
        _snapshot: ItemsRangesModel | undefined = withSnapshot ?
            new ItemsRangesModel(rangesComposite.copy(), visibleRangeWithSpan.copy(), false/*stop recursion*/, undefined) :
            undefined
    ) {
        this._snapshot = _snapshot
        this.withSnapshot = withSnapshot
        this.visibleRangeWithSpan = visibleRangeWithSpan
        this.rangesComposite = rangesComposite
    }

    static empty(): ItemsRangesModel {
        return new ItemsRangesModel()
    }

    copy(): ItemsRangesModel {
        return new ItemsRangesModel(this.rangesComposite.copy(), this.visibleRangeWithSpan.copy())
    }

    get entireRange(): IntegerRange {
        return this.rangesComposite.entireRange
    }

    get activeRange(): IntegerRange {
        return this.rangesComposite.activeRange
    }

    get activeSpan(): Span {
        return this.rangesComposite.activeRangeSpan
    }

    get visibleRange(): IntegerRange {
        return this.visibleRangeWithSpan.range
    }

    get visibleSpan(): Span {
        return this.visibleRangeWithSpan.span
    }

    /**
     * Whether the visible range is at the active range bound.
     */
    visibleRangeAtBound(bound: IntegerRangeBound): boolean {
        return this.indexAtBound(this.visibleRange.bound(bound).toDouble(), bound, this.activeRange)
    }

    /**
     * Whether the active range is at the entire range bound.
     */
    activeRangeAtBound(bound: IntegerRangeBound): boolean {
        return this.indexAtBound(this.activeRange.bound(bound).toDouble(), bound)
    }

    /**
     * Whether the index is at the {@link range}'s bound.
     */
    indexAtBound(index: number, bound: IntegerRangeBound, range: IntegerRange = this.entireRange): boolean {
        return bound == IntegerRangeBound.First ? index == range.first.toDouble() : index == range.last.toDouble()
    }

    private flushRange(src: IntegerRange, dst: IntegerRange): boolean {
        if (!src.equals(dst)) {
            dst.set(src)
            return true
        }
        return false
    }

    private flushSpan(src: Span, dst: Span): boolean {
        if (!src.equals(dst)) {
            dst.set(src)
            return true
        }
        return false
    }

    /**
     * Flushes current state and returns flags with changes if any.
     */
    flush(): ItemsRangesEventMask {
        let flags: ItemsRangesEventMask = 0
        if (this.flushRange(this.visibleRange, this.snapshot.visibleRange)) {
            flags = (flags | ItemsRangesEventFlags.VisibleRange).toByte()
        }
        if (this.flushRange(this.activeRange, this.snapshot.activeRange)) {
            flags = (flags | ItemsRangesEventFlags.ActiveRange).toByte()
        }
        if (this.flushRange(this.entireRange, this.snapshot.entireRange)) {
            flags = (flags | ItemsRangesEventFlags.EntireRange).toByte()
        }
        // todo: consider making it into the event as well
        this.flushSpan(this.activeSpan, this.snapshot.activeSpan)
        return flags
    }

    asItemsRanges(): ItemsRanges {
        return new ItemsRangesImpl(this.visibleRange.copy(), this.activeRange.copy(), this.entireRange.copy())
    }

    /**
     * Creates the event if the flags have any change.
     */
    maybeCreateEvent(flags: ItemsRangesEventMask): ItemsRangesEvent | undefined {
        return flags != 0 ?
            new ItemsRangesEvent(flags, this.snapshot.asItemsRanges(), getTimestamp()) :
            undefined
    }

    /**
     * Returns the last flushed snapshot.
     */
    get snapshot(): ItemsRangesModel {
        return this._snapshot!
    }

    toString(): string {
        return `[${this.rangesComposite}, visibleRange=${this.visibleRangeWithSpan}]`
    }
}
