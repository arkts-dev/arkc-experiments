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

module shared_capture_slots

class Item {
    readonly value: int;
    constructor(value: int) { this.value = value; }
}

function reassignCatch(): void {
    try {
        throw new Error("old");
    } catch (e) {
        const read = () => e.message;
        arktest.assertEQ(read(), "old");
        e = new Error("new");
        arktest.assertEQ(read(), "new");
    }
}

function update<T>(first: T, next: T): T {
    const read = () => first;
    first = next;
    return read();
}

function replace(value: Item | undefined): Item {
    const read = () => value;
    const get = () => new Item(9);
    const set = () => new Item(42);
    arktest.assertEQ((value = get()).value, 9);
    arktest.assertEQ(read()!.value, 9);
    arktest.assertEQ((value = set()).value, 42);
    return read()!;
}

function main(): void {
    reassignCatch();
    arktest.assertEQ(update<string>("first", "next"), "next");
    arktest.assertEQ(replace(undefined).value, 42);
    let count: int;
    count = 3;
    const increment = () => ++count;
    arktest.assertEQ(increment(), 4);
    arktest.assertEQ(count, 4);
    let item: Item;
    item = new Item(count);
    const read = () => item;
    item = new Item(8);
    arktest.assertEQ(read().value, 8);
}
