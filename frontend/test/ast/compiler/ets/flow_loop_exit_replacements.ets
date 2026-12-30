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

export class Item { value: int = 7; }

function nullableStore(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) { value = undefined; }
    return value.value;
}

function breakBeforeStore(leave: boolean): int {
    let value: Item | undefined;
    while (true) {
        if (leave) { break; }
        value = new Item();
        break;
    }
    return value.value;
}

function finalizerReplacement(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        try { value = new Item(); break; }
        finally { value = undefined; }
    }
    return value.value;
}

function catchReplacement(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        try { value = new Item(); }
        catch (error) { value = undefined; }
    }
    return value.value;
}

let shared: Item | undefined = new Item();
function clearShared(): void { shared = undefined; }
function mutableSource(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        shared = new Item();
        clearShared();
        value = shared;
    }
    return value.value;
}

function capturedSource(limit: int): int {
    let source: Item | undefined = new Item();
    let clear = (): void => { source = undefined; };
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        source = new Item();
        clear();
        value = source;
    }
    return value.value;
}

function readonlyStore(limit: int): void {
    let values: readonly Array<int> | undefined = [0];
    while (limit-- > 0) { values = [1]; }
    values[0] = 2;
}

/* @@? 21:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 31:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 40:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 49:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 61:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 73:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 79:5 Error Semantic error ESE0058: Cannot assign to an element of a readonly array or tuple. */

namespace Outer {
    export namespace Inner {
        export let source: Item | undefined = new Item();
        export function clear(): void { source = undefined; }
        export function copy(limit: int): int {
            let value: Item | undefined = new Item();
            while (limit-- > 0) {
                source = new Item();
                clear();
                value = source;
            }
            return value.value;
        }
        export function direct(): int {
            source = new Item();
            clear();
            return source.value;
        }
    }
}

/* @@? 107:20 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

/* @@? 112:20 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
