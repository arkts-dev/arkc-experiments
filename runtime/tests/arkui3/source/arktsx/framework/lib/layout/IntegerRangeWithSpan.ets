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

import { IntegerRange, IntegerRangeBound } from "./IntegerRange"
import { Span } from "./span"

/**
 * @internal
 */
export class IntegerRangeWithSpan {
    public range: IntegerRange
    public span: Span
    public pendingComputeBound: IntegerRangeBound | undefined

    constructor(
        /**
         * A range of items.
         */
        range: IntegerRange = IntegerRange.empty(),

        /**
         * A span from the first item to the last item in the {@link range}, including their bounds.
         */
        span: Span = Span.empty(),

        /**
         * Whether the one of the span's bound is pending computation
         */
        pendingComputeBound?: IntegerRangeBound
    ) {
        this.span = span
        this.range = range
        this.pendingComputeBound = pendingComputeBound
    }

    static empty(): IntegerRangeWithSpan {
        return IntegerRangeWithSpan.create()
    }

    static create(range: IntegerRange = IntegerRange.empty(), span: Span = Span.empty()): IntegerRangeWithSpan {
        return new IntegerRangeWithSpan(range, span)
    }

    copy(): IntegerRangeWithSpan {
        return new IntegerRangeWithSpan(this.range.copy(), this.span.copy(), this.pendingComputeBound)
    }

    set(instance: IntegerRangeWithSpan): void {
        this.range.set(instance.range)
        this.span.set(instance.span)
        this.pendingComputeBound = undefined
    }

    align(converter: Object): void {
        // TODO: Implement grid line conversion when grid support is added
    }

    join(instance: IntegerRangeWithSpan): void {
        this.range.attach(instance.range)
        this.span.join(instance.span)
    }

    toString(): string {
        return `[range=${this.range}, span=${this.span}]`
    }
}
