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

let creations: int = 0;
class Item {
    value: int;
    constructor(value: int) { this.value = value; creations++; }
}
class DerivedItem extends Item {
    marker: int = 13;
    constructor() { super(12); }
}
function nextItem(): Item { return new Item(9); }

function numeric(): number {
    let value: number | undefined = 0;
    const replace = (): void => {
        const current = value;
        if (current !== undefined && current <= 0) { value = 1.0; }
    };
    replace();
    replace();
    return value as number;
}

function constructed(): int {
    let value: Item | undefined = new Item(4);
    const replace = (): int => {
        const current = value;
        if (current !== undefined) {
            const previous = current.value;
            value = nextItem();
            return previous;
        }
        return 0;
    };
    arktest.assertEQ(replace(), 4);
    arktest.assertEQ(replace(), 9);
    arktest.assertEQ(creations, 3);
    return value!.value;
}

function generic<T extends Item>(initial: T): T {
    let value: T | undefined = initial;
    const replace = (): T => {
        const current = value;
        if (current !== undefined) {
            arktest.assertTrue(current.value > 0);
            value = initial;
            return initial;
        }
        return initial;
    };
    return replace();
}

enum Count { FIRST = 3, SECOND = 5 }
function converted(): int {
    let value: int | undefined = Count.FIRST;
    const replace = (): int => {
        const current = value;
        if (current !== undefined) {
            const previous = current + 1;
            value = Count.SECOND;
            return previous;
        }
        return 0;
    };
    arktest.assertEQ(replace(), 4);
    return replace();
}

function arrowContract(): int {
    let callback: ((x: int) => int) | undefined = () => 7;
    const replace = (): int => {
        const current = callback;
        if (current !== undefined) {
            const result = current(1);
            callback = (x: int): int => x;
            return result;
        }
        return 0;
    };
    arktest.assertEQ(replace(), 7);
    return replace();
}

async function suspended(): Promise<number> {
    let value: number | undefined = 0;
    const replace = async (): Promise<number> => {
        if (value !== undefined) {
            await Promise.resolve<int>(1);
            const current = value;
            if (current !== undefined) {
                const previous = current + 1;
                value = 2.0;
                return previous;
            }
        }
        return 0;
    };
    arktest.assertEQ(await replace(), 1.0);
    return await replace();
}

async function main(): Promise<void> {
    arktest.assertEQ(numeric(), 1.0);
    arktest.assertEQ(constructed(), 9);
    const item = new Item(11);
    arktest.assertEQ(generic<Item>(item), item);
    const derived = new DerivedItem();
    const result = generic<DerivedItem>(derived);
    arktest.assertEQ(result, derived);
    arktest.assertEQ(result.marker, 13);
    arktest.assertEQ(converted(), 6);
    arktest.assertEQ(arrowContract(), 1);
    arktest.assertEQ(await suspended(), 3.0);
}
