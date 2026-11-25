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

class Item {
    value: int;
    constructor(value: int) { this.value = value; }
}
type MaybeItem = Item | undefined;
function selfCopy(limit: int): int {
    let item: Item | undefined = new Item(1);
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        item = item;
    }
    return result + item.value;
}
function copyCycle(limit: int): int {
    let first: MaybeItem = new Item(1);
    let second: Item | undefined = new Item(2);
    let result = 0;
    while (limit-- > 0) {
        first = second;
        second = first;
        result += first.value + second.value;
    }
    return result + first.value + second.value;
}
function doCopy(limit: int): int {
    let item: Item | undefined = new Item(1);
    do { item = item; } while (--limit > 0);
    return item.value;
}
function forCopy(limit: int): int {
    let item: Item | undefined = new Item(1);
    for (let index = 0; index < limit; ++index) { item = item; }
    return item.value;
}
function forOfCopy(input: int[]): int {
    let item: Item | undefined = new Item(1);
    for (const index of input) {
        arktest.assertEQ(index, 1);
        item = item;
    }
    return item.value;
}
function finallyCopy(limit: int): int {
    let first: Item | undefined = new Item(1);
    let second: Item | undefined = new Item(2);
    again: while (limit-- > 0) {
        try {
            if (limit % 2 == 0) { first = second; continue again; }
            first = first;
        } finally { second = first; }
    }
    return first.value + second.value;
}
class Root {}
class Leaf extends Root {}
function boundedCopy<T extends Root>(first: T, second: T, limit: int): T {
    let value: T | undefined = first;
    let other: T | undefined = second;
    while (limit-- > 0) { value = other; other = value; }
    return value;
}
function unboundedCopy<T>(first: T, second: T, limit: int): T {
    let value: T | undefined = first;
    let other: T | undefined = second;
    while (limit-- > 0) { value = other; other = value; }
    return value;
}
function numericCopy<T extends short>(first: T, second: T, limit: int): T {
    let value: T | undefined = first;
    let other: T | undefined = second;
    while (limit-- > 0) { value = other; other = value; }
    return value;
}
function isLong(value: Any): boolean { return value instanceof Long; }
function convertedCopy(limit: int): void {
    let value: Long | undefined = new Long(1);
    const source: int = 2;
    while (limit-- > 0) { value = source; }
    arktest.assertTrue(isLong(value));
}
function main(): void {
    arktest.assertEQ(selfCopy(0), 1);
    arktest.assertEQ(selfCopy(2), 3);
    arktest.assertEQ(copyCycle(0), 3);
    arktest.assertEQ(copyCycle(2), 12);
    arktest.assertEQ(doCopy(2), 1);
    arktest.assertEQ(forCopy(0), 1);
    arktest.assertEQ(forCopy(2), 1);
    arktest.assertEQ(forOfCopy([]), 1);
    arktest.assertEQ(forOfCopy([1, 1]), 1);
    arktest.assertEQ(finallyCopy(0), 3);
    arktest.assertEQ(finallyCopy(2), 2);
    const first = new Leaf();
    const second = new Leaf();
    arktest.assertTrue(boundedCopy<Leaf>(first, second, 0) === first);
    arktest.assertTrue(boundedCopy<Leaf>(first, second, 2) === second);
    arktest.assertTrue(unboundedCopy<Leaf>(first, second, 2) === second);
    arktest.assertTrue(unboundedCopy<undefined>(undefined, undefined, 2) === undefined);
    arktest.assertTrue(unboundedCopy<null>(null, null, 2) === null);
    arktest.assertEQ(numericCopy<short>(new Short(1), new Short(2), 2), new Short(2));
    convertedCopy(0);
    convertedCopy(2);
}
