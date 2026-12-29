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

module memo_cached_provider

import { memo, memo_intrinsic } from 'arkui.incremental.runtime.annotations';

export class CachedValue {
    readonly value: int;
    constructor(value: int) { this.value = value; }
}

export type Factory = (index: int) => CachedValue;
const previous: FixedArray<Factory | undefined> = [undefined, undefined, undefined];
let singleRuns = 0;
let pairRuns = 0;
export function cachedSingleRuns(): int { return singleRuns; }
export function cachedPairRuns(): int { return pairRuns; }

function checkFactory(slot: int, make: Factory): int {
    const prior = previous[slot];
    if (prior === undefined) {
        previous[slot] = make;
    } else {
        arktest.assertTrue(prior === make);
    }
    return make(slot).value;
}

@memo_intrinsic
export function observeSingle<Value extends CachedValue>(
    pass: int, make?: ((index: int) => Value) | ((label: string) => Value) | Value,
): int {
    ++singleRuns;
    if (make === undefined) {
        return pass;
    }
    if (make instanceof Function) {
        // @SuppressWarnings("unchecked-cast")
        const factory = make as Factory;
        return checkFactory(0, factory) + pass;
    }
    return make.value + pass;
}

@memo
export function observePair(left: Factory, right: Factory, pass: int): int {
    ++pairRuns;
    return 10 * checkFactory(1, left) + checkFactory(2, right) + pass;
}
