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

module memo_computed_declaration

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';
import { Style, draw } from 'memo_computed_provider';

let order = 0;
let runs = 0;

function mark(digit: int, value: int): int {
    order = order * 10 + digit;
    if (digit == 2) { ++runs; }
    return value;
}

function stableBias(): int { return 7; }

@memo
function drawFrame(tone: int, pass: int): int {
    if (pass < 0) { return -1; }
    const bias = stableBias();
    return draw(mark(1, pass), {
        value: mark(2, 10 * tone + bias),
        format: (offset: int): int => {
            const total = (increment: int): int => { return offset + increment + pass * 10; };
            return total(tone + bias);
        }
    }, mark(3, pass + 10), new Style(mark(4, 1)));
}

@memo_entry
export function renderComputed(__memo_context: StateContext, __memo_id: int, tone: int, pass: int): int {
    return drawFrame(tone, pass);
}

export function checkComputed(result: int, renderIndex: int): void {
    // The second positive render keeps the computed literal and must still
    // see the current tracked pass through its two nested closures.
    const results: FixedArray<int> = [-1, 4722, 14733, 25745];
    const effects: FixedArray<int> = [0, 1234, 13, 123];
    const counts: FixedArray<int> = [0, 1, 1, 2];
    arktest.assertEQ(result, results[renderIndex]);
    arktest.assertEQ(order, effects[renderIndex]);
    arktest.assertEQ(runs, counts[renderIndex]);
    order = 0;
}
