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
import { memoEntry, memoEntry1, memoEntry2 } from 'arkui.incremental.runtime.memo.entry';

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

let updates = 0;
function record(n: int): int { updates++; return n; }
export function trackedRuns(): int { return updates; }

@memo_entry
export function tracked(__memo_context: StateContext, __memo_id: int, n: int): int {
    return memoEntry1<int, int>(__memo_context, __memo_id, (value: int): int => {
        let local = value;
        if (local > 0) {
            const delta = 1;
            local += delta;
        }
        return record(local);
    }, n);
}

let choices = 0;
function choose(n: int): int { choices++; return n; }
export function conditionalRuns(): int { return choices; }

@memo_entry
export function conditional(__memo_context: StateContext, __memo_id: int, read: boolean, n: int): int {
    return memoEntry2<boolean, int, int>(__memo_context, __memo_id,
        (enabled: boolean, value: int): int => choose(enabled ? value : 0), read, n);
}

let effects = 0;
function effect(): void { effects++; }
export function effectCount(): int { return effects; }

@memo_entry
export function perform(__memo_context: StateContext, __memo_id: int, stop: boolean): void {
    memoEntry1<boolean, void>(__memo_context, __memo_id, (early: boolean): void => {
        effect();
        if (early) { return; }
        effect();
    }, stop);
}
