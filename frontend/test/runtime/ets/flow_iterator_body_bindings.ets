/*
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

import { Type } from "arkruntime";

class Item { value: int = 1; }

function retainedFlow(values: int[]): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let value of values) {
        result += item.value;
        item = item;
    }
    return result + item.value;
}

function captures(): int {
    const callbacks: Array<() => int> = [];
    for (let value of [1, 2]) {
        callbacks.push((): int => { value += 10; return value; });
    }
    arktest.assertEQ(callbacks[0](), 11);
    arktest.assertEQ(callbacks[1](), 12);
    arktest.assertEQ(callbacks[0](), 21);
    return callbacks[1]();
}

function singleStatement(): void {
    const callbacks: Array<() => int> = [];
    for (let value of [1, 2]) callbacks.push((): int => value);
    arktest.assertEQ(callbacks[0](), 1);
    arktest.assertEQ(callbacks[1](), 2);
}

function fixedArray(): void {
    const values: FixedArray<int> = [1, 2];
    const callbacks: Array<() => int> = [];
    for (let value of values) callbacks.push((): int => value);
    arktest.assertEQ(callbacks[0](), 1);
    arktest.assertEQ(callbacks[1](), 2);
}

function existingBinding(): void {
    const callbacks: Array<() => int> = [];
    let value = 0;
    for (value of [1, 2]) callbacks.push((): int => value);
    arktest.assertEQ(value, 2);
    arktest.assertEQ(callbacks[0](), 2);
    arktest.assertEQ(callbacks[1](), 2);
}

function shadowing(): void {
    const callbacks: Array<() => int> = [];
    for (let value of [1, 2]) {
        callbacks.push((): int => value);
        {
            const value = 100;
            callbacks.push((): int => value);
        }
    }
    arktest.assertEQ(callbacks[0](), 1);
    arktest.assertEQ(callbacks[1](), 100);
    arktest.assertEQ(callbacks[2](), 2);
    arktest.assertEQ(callbacks[3](), 100);
}

function nestedScopes(): void {
    const callbacks: Array<() => int> = [];
    for (let outer of [1, 2]) {
        for (let inner = 1; inner <= 2; ++inner) {
            callbacks.push((): int => outer * 10 + inner);
        }
    }
    arktest.assertEQ(callbacks[0](), 11);
    arktest.assertEQ(callbacks[1](), 12);
    arktest.assertEQ(callbacks[2](), 21);
    arktest.assertEQ(callbacks[3](), 22);
}

function declaredStorage(): void {
    const values: Object[] = [];
    for (const value: Object of [1, 2]) values.push(value);
    arktest.assertEQ(Type.of(values[0]), Type.from<Int>());
    arktest.assertEQ(Type.of(values[1]), Type.from<Int>());
}

function returnInBody(values: int[]): int {
    let item: Item | undefined = new Item();
    for (let value of values) {
        if (value == 2) { return item.value; }
        item = item;
    }
    return item.value;
}

function labelled(values: int[]): int {
    let result = 0;
    let finalizers = 0;
    outer: for (let value of values) {
        try {
            if (value == 2) { continue outer; }
            result += value;
        } finally { finalizers++; }
    }
    return result + finalizers;
}

function main(): void {
    arktest.assertEQ(retainedFlow([]), 1);
    arktest.assertEQ(retainedFlow([1, 2]), 3);
    arktest.assertEQ(captures(), 22);
    singleStatement();
    fixedArray();
    existingBinding();
    shadowing();
    nestedScopes();
    declaredStorage();
    arktest.assertEQ(returnInBody([1, 2, 3]), 1);
    arktest.assertEQ(labelled([1, 2, 3]), 7);
}
