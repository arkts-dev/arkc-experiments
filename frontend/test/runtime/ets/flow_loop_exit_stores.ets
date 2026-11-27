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

class Item { value: int = 7; }

function whileStore(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) { value = new Item(); }
    return value.value;
}

function doStore(limit: int): int {
    let value: Item | undefined;
    do { value = new Item(); } while (limit-- > 0);
    return value.value;
}

function updateStore(limit: int): int {
    let value: Item | undefined = new Item();
    for (; limit-- > 0; value = new Item()) {}
    return value.value;
}

function iterationStore(items: int[]): int {
    let value: Item | undefined = new Item();
    for (let unused of items) { value = new Item(); }
    return value.value;
}

function guardedStore(limit: int, input: Item | undefined): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        if (input != undefined) { value = input; }
    }
    return value.value;
}

function dependentStores(limit: int): int {
    let value: Item | undefined = new Item();
    let copy: Item | undefined = new Item();
    while (limit-- > 0) {
        copy = value;
        value = new Item();
    }
    return copy.value + value.value;
}

function finalizerStore(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        try { value = undefined; continue; }
        finally { value = new Item(); }
    }
    return value.value;
}

function finalizerBreak(): int {
    let value: Item | undefined;
    while (true) {
        try { value = undefined; break; }
        finally { value = new Item(); }
    }
    return value.value;
}

function convertedStore(limit: int): Object {
    let value: Long | undefined = 0 as long;
    while (limit-- > 0) { value = 7; }
    return value;
}

function catchStore(limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        try { value = new Item(); }
        catch (error) { value = new Item(); }
    }
    return value.value;
}

let shared: Item | undefined = new Item();
function clearShared(): void { shared = undefined; }
function snapshotAfterCall(): int {
    shared = new Item();
    const saved = shared;
    if (saved == undefined) { return 0; }
    clearShared();
    return saved.value;
}

function main(): void {
    for (let limit of [0, 1, 3]) {
        arktest.assertEQ(whileStore(limit), 7);
        arktest.assertEQ(doStore(limit), 7);
        arktest.assertEQ(updateStore(limit), 7);
        arktest.assertEQ(guardedStore(limit, undefined), 7);
        arktest.assertEQ(guardedStore(limit, new Item()), 7);
        arktest.assertEQ(dependentStores(limit), 14);
        arktest.assertEQ(finalizerStore(limit), 7);
        arktest.assertEQ(catchStore(limit), 7);
        arktest.assertTrue(convertedStore(limit) instanceof Long);
    }
    arktest.assertEQ(iterationStore([]), 7);
    arktest.assertEQ(iterationStore([0, 1]), 7);
    arktest.assertEQ(finalizerBreak(), 7);
    arktest.assertEQ(snapshotAfterCall(), 7);
    arktest.assertEQ(shared, undefined);
}
