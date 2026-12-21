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

module memo_cached_declaration

import { memo, memo_entry, memo_intrinsic } from 'arkui.incremental.runtime.annotations';
import { remember, rememberMutableState } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';
import { CachedValue, observeSingle, observePair } from 'memo_cached_provider';

let creations = 0;

// An intrinsic receives the captured context and ID without opening
// a child scope inside remember.
@memo_intrinsic
function initialValue(): CachedValue { return create(); }

function create(): CachedValue {
    ++creations;
    return new CachedValue(creations);
}

function checkKept(kept: CachedValue): void {
    arktest.assertEQ(kept.value, 1);
    arktest.assertEQ(creations, 1);
}

@memo
function cachePass(pass: int): int {
    const kept = remember(() => initialValue());
    const state = rememberMutableState<CachedValue>((): CachedValue => kept);
    checkKept(state.value);
    // A cached closure reads the current parameter through its state handle.
    // The local is a snapshot from the render that created the closure.
    // A writable binding with no subsequent writes can be copied into
    // the cached closure. The tracked pass is read on each invocation.
    let snapshot = pass + 7;
    // The checked call supplies the callback's parameter type.
    const single = observeSingle<CachedValue>(pass, (index): CachedValue => new CachedValue(snapshot + pass + index));
    if (pass == 0) {
        return single;
    }
    return single + observePair(
        (index: int) => new CachedValue(index + 3),
        (index: int): CachedValue => new CachedValue(index),
        pass
    );
}

@memo_entry
export function renderCached(__memo_context: StateContext, __memo_id: int, pass: int): int {
    return cachePass(pass);
}
