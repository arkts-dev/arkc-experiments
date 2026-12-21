/**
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

module memo_method_reference_provider

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';
import { memoEntry1 } from 'arkui.incremental.runtime';

export class MeasureBase {
    @memo
    static action(value: int): int { return value + 1; }

    width(): int { return 1; }
}

@memo
export function action(value: int): int { return value + 1; }

@memo
export function wider(value: Object): int {
    const current = value;
    if (current instanceof Int) { return current + 1; }
    throw new Error("Expected an int");
}

export function run(context: StateContext, @memo fn: (value: int) => int): int {
    return memoEntry1<int, int>(context, 37, fn, 41);
}

let measurements = 0;
let result = 0;
export function measurementCount(): int { return measurements; }
export function measurementValue(): int { return result; }

@memo
export function measure(value: int, width: int, height: int): void {
    ++measurements;
    result = value * 100 + width * 10 + height;
}

@memo_entry
function invokeMeasure(__memo_context: StateContext, __memo_id: int,
                       @memo fn: (value: int, extra?: string) => void, value: int): void {
    fn(value);
}

export function runMeasure(@memo fn: (value: int, extra?: string) => void, context: StateContext, value: int): void {
    invokeMeasure(context, 47, fn, value);
}

export function runMeasure(@memo fn: (value: int) => void, context: StateContext, value: int): void {
    throw new Error("Selected the one-parameter callback overload");
}
