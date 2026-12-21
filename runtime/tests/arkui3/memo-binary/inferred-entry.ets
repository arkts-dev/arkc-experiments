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

module memo_inferred_entry

import { memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';
import { memoEntry } from 'arkui.incremental.runtime.memo.entry';

let runs = 0;
function complete(): int { runs++; return 41; }
export function callbackRuns(): int { return runs; }

@memo_entry
export function invokeInferred(__memo_context: StateContext, __memo_id: int): int {
    return memoEntry<int>(__memo_context, __memo_id, (): int => complete()) + 1;
}

let reads = 0;
function firstRender(): boolean { return ++reads == 1; }

// Both calls use one erased entry. Their cached values need different checks.
@memo_entry
export function invokeText(__memo_context: StateContext, __memo_id: int): string {
    return memoEntry<string>(__memo_context, __memo_id, (): string => {
        if (firstRender()) return "text";
        return "unexpected";
    });
}
