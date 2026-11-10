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

/**
 * An open ascending interval of the form:
 * {from} .. {to}
 * {from} .. {from + length}
 */
export class Span {
    private _from: int
    private _to: int

    protected constructor(_from: int, _to: int) {
        this._to = _to
        this._from = _from
    }

    static empty(): Span {
        return Span.createWithLength(0, 0)
    }

    static createWithSpan(from: int, to: int): Span {
        return Span.createWithLength(from, to - from)
    }

    static createWithLength(from: int, length: int): Span {
        if (length < 0) {
            throw new Error(`negative length: ${length}`)
        }
        return new Span(from, from + length)
    }

    copy(): Span {
        return Span.createWithSpan(this.from, this.to)
    }

    get from(): int {
        return this._from
    }

    set from(from: int) {
        if (this._to - from < 0) {
            throw new Error(`negative length: [${from} - ${this._to}]`)
        }
        this._from = from
    }

    get to(): int {
        return this._to
    }

    set to(to: int) {
        if (to - this._from < 0) {
            throw new Error(`negative length: [${this._from} - ${to}]`)
        }
        this._to = to
    }

    get length(): int {
        return Math.abs(this._to - this._from)
    }

    set length(length: int) {
        if (length < 0) {
            throw new Error(`negative length: ${length}`)
        }
        this._to = this._from + length
    }

    set(span: Span | undefined): void {
        if (!span) {
            this._from = -1
            this._to = -1
        }
        else {
            this._from = span.from
            this._to = span.to
        }
    }

    /**
     * Joins including possible gap.
     */
    join(span: Span): void {
        if (span.isEmpty()) {
            return
        }
        else if (this.isEmpty()) {
            this.set(span)
        }
        else {
            this._from = (Math.min(this._from, span.from).toInt())
            this._to = (Math.max(this._to, span.to).toInt())
        }
    }

    contains(position: int, withBounds: boolean = false): boolean {
        if (this.isEmpty()) return false
        if (withBounds) {
            return position >= Math.min(this._from, this._to) &&
                position <= Math.max(this._from, this._to)
        }
        return position > Math.min(this._from, this._to) &&
            position < Math.max(this._from, this._to)
    }

    includes(span: Span): boolean {
        return !this.isEmpty() && !span.isEmpty() &&
            this._from <= span.from && this._to >= span.to
    }

    hasIntersection(span: Span): boolean {
        if (this.isEmpty() || span.isEmpty()) {
            return false
        }
        return Math.max(this._from, this._to) > Math.min(span.from, span.to) &&
            Math.min(this._from, this._to) < Math.max(span.from, span.to)
    }

    intersect(span: Span): void {
        if (this.isEmpty() || span.isEmpty()) {
            // Set this to empty span
            this._from = 0
            this._to = 0
            return
        }
        if (this._from <= span.from) {
            if (this._to <= span.from) {
                // No overlap, set to empty
                this._from = 0
                this._to = 0
                return
            }
            this._from = span.from
            this._to = (Math.min(this._to, span.to).toInt())
        }
        else {
            if (span.to <= this._from) {
                // No overlap, set to empty
                this._from = 0
                this._to = 0
                return
            }
            this._to = (Math.min(this._to, span.to).toInt())
        }
        return undefined
    }

    intersection(span: Span): Span {
        if (this.isEmpty() || span.isEmpty()) {
            return Span.empty()
        }
        const result = this.copy()
        result.intersect(span)
        return result
    }

    isEmpty(): boolean {
        return this.length == 0
    }

    boundByDirection(direction: Direction): int {
        return direction == Direction.Forward ? this.to : this.from
    }

    equals(span: Span): boolean {
        return this.isEmpty() && span.isEmpty() || (this._from == span.from && this._to == span.to)
    }

    toString(): string {
        return this.isEmpty() ? '[empty]' : `[${this.from} - ${this.to}]`
    }
}
