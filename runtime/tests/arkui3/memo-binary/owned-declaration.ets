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

module memo_owned_declaration

import { memo, memo_entry, memo_skip } from 'arkui.incremental.runtime.annotations';
import { StateContext, mutableState, remember } from 'arkui.incremental.runtime';
import { Policy, Theme, column, measured, view } from 'memo_omitted_provider';

const offset = mutableState<int>(0);
let executions = 0;
let doublings = 0;

export function setOwnedOffset(value: int): void { offset.value = value; }
export function ownedRuns(): int { return executions; }
export function twiceRuns(): int { return doublings; }

function evaluate(value: int): int {
    executions++;
    return value + offset.value;
}

function countDouble(value: int): int {
    doublings++;
    return value * 2;
}

@memo
export function selectedValue<T>(value: T): T { return value; }

@memo
export function trackOwned(value: int): int {
    return twice(selectedValue<int>(evaluate(value)));
}

@memo
export function twice(value: int): int { return countDouble(value); }

@memo
export function optionalValue(value?: string): int {
    return value === undefined ? 5 : 6;
}

@memo_entry
export function invokeOwned(__memo_context: StateContext, __memo_id: int, value: int): int {
    return trackOwned(value);
}

let visits = 0;

function absent(): undefined {
    visits++;
    return undefined;
}

function checkVisits(expected: int): void {
    arktest.assertEQ(visits, expected);
    visits = 0;
}

@memo
function omitted(value: int): int {
    const first = view(value);
    checkVisits(0);
    const second = view(value, undefined, absent());
    checkVisits(1);
    return first + second;
}

@memo_entry
export function invokeOmitted(__memo_context: StateContext, __memo_id: int, value: int): int {
    return omitted(value);
}

let measurements = 0;
export function measurementRuns(): int { return measurements; }

function measure(theme: Theme): Theme {
    ++measurements;
    return new Theme(theme.value + 1);
}

@memo
function compose(value: int): int {
    const theme = remember(() => new Theme(7));
    return column(value, Policy.Stretched, () => {
        const current = remember(() => theme);
        return measured(measure(current));
    });
}

@memo_entry
export function invokeColumn(__memo_context: StateContext, __memo_id: int, value: int): int {
    return compose(value);
}

@memo
function skipMiddle(first: int, @memo_skip extra: int, last: int): int {
    return first * 100 + extra * 10 + last;
}

@memo_entry
export function renderSkipped(__memo_context: StateContext, __memo_id: int,
                              first: int, extra: int, last: int): int {
    return skipMiddle(first, extra, last);
}

let initializations = 0;
let observations = 0;
let combinations = 0;

function next(): int {
    ++initializations;
    return initializations < 3 ? 2 : 3;
}

@memo
function increment(value: int) {
    return value + 1;
}

function observe(value: int): int {
    ++observations;
    return value;
}

function combine(left: int, right: int): int {
    ++combinations;
    return left * 10 + right;
}

@memo
function pair(left: int = next(), right: int = observe(increment(left))): int {
    return combine(left, right);
}

@memo_entry
export function renderDefaults(__memo_context: StateContext, __memo_id: int, explicit: boolean): int {
    return explicit ? pair(4) : pair();
}

export function checkDefaults(): void {
    arktest.assertEQ(initializations, 3);
    arktest.assertEQ(observations, 4);
    arktest.assertEQ(combinations, 3);
}
