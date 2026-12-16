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


import { Direction } from "./direction"
import { NavigationPosition } from "./lazyNavigation"

/**
 * A range of an ascending integer sequence of the form:
 * {first} .. {last}
 * {first} .. {last + size - 1}
 */
export class IntegerRange {
    protected _first: long
    protected _last: long

    protected constructor(_first: long, _last: long) {
        this._last = _last
        this._first = _first
        this.assertInteger(_first, 'IntegerRange.ctor: _first')
        this.assertInteger(_last, 'IntegerRange.ctor: _last')
        this.assertNotNegative(this.size, 'IntegerRange.createWithSize: size')
    }

    static empty(): IntegerRange {
        return IntegerRange.createWithSize(0, 0)
    }

    static createWithSize(first: long, size: long): IntegerRange {
        return IntegerRange.createWithRange(first, first + size - 1)
    }

    static createWithRange(first: long, last: long): IntegerRange {
        return new IntegerRange(first, last)
    }

    copy(): IntegerRange {
        return IntegerRange.createWithSize(this.first, this.size)
    }

    get first(): long {
        return this._first
    }

    set first(first: long) {
        this.assertInteger(first, 'IntegerRange.{set first}: first')
        this.assertNotNegative(this._last - first + 1, 'IntegerRange.{set first}: size')
        this._first = first
    }

    get last(): long {
        return this._last
    }

    set last(last: long) {
        this.assertInteger(last, 'IntegerRange.{set last}: last')
        this.assertNotNegative(last - this._first + 1, 'IntegerRange.{set last}: size')
        this._last = last
    }

    get size(): long {
        return this._last - this._first + 1
    }

    set size(size: long) {
        this.assertNotNegative(size, 'IntegerRange.{set size}: size')
        this._last = this._first + size - 1
    }

    translate(value: long): void {
        if (this.isEmpty()) return
        this.assertInteger(value, 'IntegerRange.translate: value')
        this._first += value
        this._last += value
    }

    move(value: long): void {
        if (this.isEmpty()) return
        this.assertInteger(value, 'IntegerRange.move: value')
        const size = this.size
        this._first = value
        this._last = value + size - 1
    }

    set(range: IntegerRange | undefined): void {
        if (!range) {
            this._first = 0
            this._last = -1
        }
        else {
            this._first = range.first
            this._last = range.last
        }
    }

    /**
     * Attaches forward or backward excluding possible gap.
     */
    attach(range: IntegerRange): void {
        if (range.isEmpty()) {
            return
        }
        else if (this.isEmpty()) {
            this.set(range)
        }
        else {
            if (this._first <= range.first) {
                this.size += range.size
            }
            else {
                this._first -= range.size
            }
        }
    }

    intersection(range: IntegerRange): IntegerRange {
        if (this.isEmpty() || range.isEmpty()) {
            return IntegerRange.empty()
        }
        const result = this.copy()
        result.intersect(range)
        return result
    }

    intersect(range: IntegerRange): void {
        if (this.isEmpty()) {
            return
        }
        const intersection = IntegerRange.empty()
        if (!range.isEmpty()) {
            if (this._first <= range.last && this._last >= range.first) {
                intersection._first = this._first > range.first ? this._first : range.first
                intersection._last = this._last < range.last ? this._last : range.last
            }
        }
        this.set(intersection)
    }

    hasIntersection(range: IntegerRange): boolean {
        return !this.isEmpty() && !range.isEmpty() &&
            this._first <= range.last &&
            this._last >= range.first
    }

    contains(index: long): boolean {
        this.assertInteger(index, 'IntegerRange.contains: index')
        return !this.isEmpty() &&
            index >= this.first && index <= this.last
    }

    /**
     * Returns {index} if the range contains it.
     * Returns {defaultValue} if the range is empty.
     * Returns the closest bound otherwise.
     */
    closest(index: long, defaultValue: long): long {
        this.assertInteger(index, 'IntegerRange.closest: index')
        this.assertInteger(defaultValue, 'IntegerRange.closest: defaultValue')
        if (this.contains(index)) return index
        if (this.isEmpty()) return defaultValue
        if (index < this.first) return this.first
        if (index > this.last) return this.last
        return defaultValue
    }

    iterate(callback: (index: long) => void): void {
        for (let i = this.first; i <= this.last; i++) {
            callback(i)
        }
    }

    /**
     * Clips the range by the bounds of the provided {@link range}.
     */
    clip(range: IntegerRange): void {
        if (this.first < range.first)
            this.first = range.first
        if (this.last > range.last)
            this.last = range.last
    }

    bound(bound: IntegerRangeBound): long {
        return bound == IntegerRangeBound.First ? this.first : this.last
    }

    isEmpty(): boolean {
        return this.size == 0
    }

    equals(range: IntegerRange): boolean {
        return (this.isEmpty() && range.isEmpty()) ||
            this._first == range.first && this._last == range.last
    }

    toString(): string {
        return this.isEmpty() ? '[empty]' : `[${this.first} .. ${this.last}]`
    }

    private assertInteger(value: long, message: string): void {
        if (!Number.isInteger(value.toDouble())) {
            throw new Error(`${message}: value ${value} is not an integer`)
        }
    }

    private assertNotNegative(value: long, message: string): void {
        if (value < 0) {
            throw new Error(`${message}: value ${value} is negative`)
        }
    }
}

/**
 * The bound of the {@link IntegerRange}.
 */
export enum IntegerRangeBound {
    First,
    Last
}

export function boundByDirection(direction: Direction): IntegerRangeBound {
    return direction == Direction.Forward ? IntegerRangeBound.Last : IntegerRangeBound.First
}

export function boundByPosition(position: NavigationPosition): IntegerRangeBound {
    return position == NavigationPosition.First ? IntegerRangeBound.First : IntegerRangeBound.Last
}

export function oppositeBound(bound: IntegerRangeBound): IntegerRangeBound {
    return bound == IntegerRangeBound.First ? IntegerRangeBound.Last : IntegerRangeBound.First
}
