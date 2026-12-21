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

module memo_callbacks_producer

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';

let evaluations = 0;

function defaultValue(): int {
    evaluations++;
    return 17;
}

@memo
export function produced(
    value: int = defaultValue(),
    @memo callback: (value: int) => int = (value: int): int => value + 3
): int {
    return callback(value);
}

export function defaultEvaluations(): int {
    return evaluations;
}

export class Plain {
    value: int = 17;
}

export function ordinary(@memo callback?: () => int): int {
    return callback === undefined ? 31 : 32;
}

let reads = 0;
function explicitUndefined(): undefined { ++reads; return undefined; }
export function undefinedReads(): int { return reads; }

@memo_entry
export function renderOptional(__memo_context: StateContext, __memo_id: int,
                              @memo callback: (value: int, extra?: string) => int): int {
    return callback(1) + callback(2, explicitUndefined()) + callback(3, "present");
}
