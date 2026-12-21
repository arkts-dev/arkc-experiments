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

module memo_callable_provider

import { memo, memo_entry, memo_skip } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';

let runs = 0;
export function callbackRuns(): int { return runs; }

function append(value: string, suffix: string): string {
    ++runs;
    return value + suffix;
}

@memo
export function apply(value: string, @memo content: (value: string) => string): string {
    return content(value);
}

@memo
function applyTracked(@memo action: (value: string) => string, value: string): string {
    return action(value);
}

function makeSuffix(): string { return "!"; }

@memo
function draw(value: string): string {
    const suffix = makeSuffix();
    const first = apply(value, (text: string): string => { return append(text, suffix); });
    return applyTracked((text: string): string => { return append(text, suffix); }, first);
}

@memo_entry
export function render(__memo_context: StateContext, __memo_id: int, value: string): string {
    return draw(value);
}

class Counter {
    total: int;
    constructor(value: int) { this.total = value; }
}

let allocations = 0;
export function allocationCount(): int { return allocations; }

function create(value: int): Counter {
    ++allocations;
    return new Counter(value);
}

@memo
function calculate(value: int): int {
    if (value < 0) { return -1; }
    const seed = (): int => { return value; };
    const shared = create(seed());
    const add = (delta: int): void => { shared.total = shared.total + delta; };
    const read = (): int => { return shared.total; };
    const apply = ((delta) => { add(delta); return read(); }) as ((delta: int) => int);
    const first = apply(2);
    return first * 100 + apply(4);
}

@memo_entry
export function renderLocals(__memo_context: StateContext, __memo_id: int, value: int): int {
    return calculate(value);
}

let missingCalls = 0;

export function missing(): undefined {
    ++missingCalls;
    return undefined;
}

export function missingCount(): int { return missingCalls; }

@memo
export function choose(value: int, @memo callback?: (arg: int) => int): int {
    if (callback === undefined) {
        return value + 1;
    }
    return callback(value);
}

@memo
function chooseAlias(value: int, @memo callback?: (arg: int) => int): int {
    const saved = callback;
    if (saved === undefined) {
        return value + 1;
    }
    return saved(value) + saved(value + 1);
}

let optionalArguments = 0;
export function optionalArgumentCount(): int { return optionalArguments; }

function observedArgument(value: int): int {
    ++optionalArguments;
    return value;
}

@memo
function forward(value: int, @memo content: (value: int) => int): int {
    return content(value);
}

@memo
function chooseChained(value: int, @memo callback?: (arg: int) => int): int {
    return forward(value, (outer: int): int => {
        return forward(outer, (inner: int): int => {
            return callback?.(observedArgument(inner)) ?? inner + 1;
        });
    });
}

@memo
function chooseUntracked(value: int, @memo_skip @memo callback: (arg: int) => int): int {
    return forward(value, (outer: int): int => {
        return forward(outer, (inner: int): int => {
            return callback(observedArgument(inner));
        });
    });
}

@memo
function guarded(value: int, callback?: (arg: int) => int): int {
    if (callback) {
        return callback(value);
    }
    return -1;
}

@memo
function readNested(input: int): int {
    return input + 7;
}

@memo
function nested(value: int): int {
    const outer = (x: int): int => {
        const inner = (y: int): int => { return readNested(x + y + value); };
        return inner(2);
    };
    return outer(1);
}

@memo_entry
export function renderNested(__memo_context: StateContext, __memo_id: int, value: int): int {
    return nested(value);
}

@memo
function applyOptionalOwned(value: int): int {
    const present = chooseAlias(value, (arg: int): int => { return arg * 10; });
    const chained = chooseChained(value, (arg: int): int => { return arg * 10; });
    const omitted = chooseChained(value);
    const explicit = choose(value, missing());
    const untracked = chooseUntracked(value, (arg: int): int => { return arg * 1000; });
    const updated = guarded(value, (arg: int): int => { return arg * 2; });
    return present + chained + omitted + explicit + untracked + updated + guarded(value);
}

@memo_entry
export function renderOptional(__memo_context: StateContext, __memo_id: int, value: int): int {
    return applyOptionalOwned(value);
}

let chosen = 0;
let skipped = 0;
let callbacks = 0;
let offset = 1;

export function changeDefault(): void { offset = 2; }

function chooseDefault(value: int): int {
    ++chosen;
    return value + offset;
}

function skipDefault(tracked: int): int {
    ++skipped;
    return tracked * 10 + skipped;
}

function observe(value: int): int {
    ++callbacks;
    return value;
}

@memo
export function capture(value: int, tracked: int = chooseDefault(value), @memo_skip extra: int = skipDefault(tracked)): int {
    const read = (input: int): int => { return observe(tracked * 100 + extra + input); };
    return read(value);
}

export function checkCaptureEffects(defaultCalls: int, callbackCalls: int): void {
    arktest.assertEQ(chosen, defaultCalls);
    arktest.assertEQ(skipped, defaultCalls);
    arktest.assertEQ(callbacks, callbackCalls);
}
