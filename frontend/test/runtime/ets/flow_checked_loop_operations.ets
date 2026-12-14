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
    constructor(value: int = 1) { this.value = value; }
}
function makeItem(value: int = 1): Item { return new Item(value); }
function consume(first: Item | undefined, second: Item | undefined): void {}
function failMissing(): never { throw new Error("missing"); }

function repeated(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        item = makeItem();
    }
    return result + item.value;
}

function doLoop(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    do {
        result += item.value;
        item = new Item();
    } while (--limit > 0);
    return result + item.value;
}

function forLoop(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let i = 0; i < limit; i++) {
        result += item.value;
        item = new Item();
    }
    return result + item.value;
}

function iterableLoop(values: int[]): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let value of values) {
        result += item.value;
        item = new Item();
    }
    return result + item.value;
}

function dependency(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        const next = makeItem();
        item = next;
    }
    return result + item.value;
}

function guarded(limit: int, input: Item | undefined): int {
    let item: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        if (input != undefined) { item = new Item(input.value); }
    }
    return result + item.value;
}

function aliasedGuard(limit: int, input: Item | undefined): int {
    const present = input != undefined;
    const copied = present;
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        if (copied) { item = new Item(input.value); }
    }
    return item.value;
}

function aliasedInstanceof(limit: int, input: Object): int {
    const selected = input instanceof Item;
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        if (selected) { item = new Item(input.value); }
    }
    return item.value;
}

function preservedPredicate(limit: int, input: Item | undefined) {
    const present = input != undefined;
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        item = present ? new Item() : failMissing();
        if (present) { return item.value; }
        return "unreachable";
    }
    return 1;
}

function literalBreakExit(input: string | undefined): string | undefined {
    let value: string | undefined = undefined;
    for (let index = 0; index < 1; ++index) {
        value = input;
        if (value == "a") { break; } else { value = undefined; }
    }
    return value;
}

function lexicalScope(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        const next: Item | undefined = makeItem(2);
        if (next != undefined) { item = new Item(next.value); }
    }
    return result + item.value;
}

function nestedEffects(limit: int): int {
    let item: Item | undefined = new Item();
    let copy: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        consume(item = (copy = makeItem(2)), undefined);
        result += copy.value;
    }
    return result + item.value;
}

function outerAndInner(limit: int): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let i = 0; i < limit; ++i) {
        for (let j = 0; j < 2; ++j) {
            result += item.value;
            item = makeItem();
        }
    }
    return result + item.value;
}

function conditionalWrite(limit: int, replace: boolean): int {
    let item: Item | undefined = new Item();
    let other: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        other = undefined;
        consume(item = makeItem(2), replace ? (other = makeItem(3)) : undefined);
        if (other != undefined) { result += other.value; } else { result += 4; }
    }
    return result + item.value;
}

function unrelatedFact(limit: int): int {
    let item: Item | undefined = new Item();
    let other: Item | undefined = new Item();
    let result = 0;
    while (limit-- > 0) {
        result += item.value;
        other = undefined;
        item = makeItem(2);
        if (other == undefined) { result += 4; } else { result += other.value; }
    }
    return result + item.value;
}

function iterationValues(values: Item[]): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let next of values) {
        result += item.value;
        item = next;
    }
    return result + item.value;
}

function genericIteration<T extends Item>(values: T[]): int {
    let item: Item | undefined = new Item();
    let result = 0;
    for (let next of values) {
        result += item.value;
        item = next;
    }
    return result + item.value;
}

function existingIterationBinding(values: Item[]): int {
    let next: Item | undefined = undefined;
    let item: Item | undefined = new Item();
    let result = 0;
    for (next of values) {
        result += item.value;
        item = next;
    }
    return result + item.value;
}

class CaptureRoot {}
class CaptureLeaf extends CaptureRoot {
    read(): CaptureLeaf { return this; }
}
function stableCapture(): CaptureRoot {
    let value: CaptureRoot = new CaptureLeaf();
    let result: CaptureRoot = new CaptureLeaf();
    for (let i: int = 0; i < 2; ++i) {
        result = ((): CaptureLeaf => value.read())();
        value = new CaptureLeaf();
    }
    return result;
}

function main(): void {
    arktest.assertTrue(stableCapture() instanceof CaptureLeaf);
    arktest.assertEQ(repeated(0), 1);
    arktest.assertEQ(repeated(2), 3);
    arktest.assertEQ(doLoop(2), 3);
    arktest.assertEQ(forLoop(0), 1);
    arktest.assertEQ(forLoop(2), 3);
    arktest.assertEQ(iterableLoop([]), 1);
    arktest.assertEQ(iterableLoop([1, 2]), 3);
    arktest.assertEQ(dependency(2), 3);
    arktest.assertEQ(guarded(2, undefined), 3);
    arktest.assertEQ(guarded(2, new Item(2)), 5);
    arktest.assertEQ(aliasedGuard(2, new Item(3)), 3);
    arktest.assertEQ(aliasedGuard(2, undefined), 1);
    arktest.assertEQ(aliasedInstanceof(2, new Item(3)), 3);
    arktest.assertEQ(aliasedInstanceof(2, new Object()), 1);
    const predicateResult: int = preservedPredicate(2, new Item());
    arktest.assertEQ(predicateResult, 1);
    arktest.assertEQ(preservedPredicate(0, undefined), 1);
    let threw = false;
    try { preservedPredicate(1, undefined); } catch (error) { threw = true; }
    arktest.assertTrue(threw);
    arktest.assertEQ(literalBreakExit("a"), "a");
    arktest.assertEQ(literalBreakExit("b"), undefined);
    arktest.assertEQ(literalBreakExit(undefined), undefined);
    arktest.assertEQ(lexicalScope(2), 5);
    arktest.assertEQ(nestedEffects(2), 9);
    arktest.assertEQ(outerAndInner(2), 5);
    arktest.assertEQ(conditionalWrite(2, false), 13);
    arktest.assertEQ(conditionalWrite(2, true), 11);
    arktest.assertEQ(unrelatedFact(2), 13);
    arktest.assertEQ(iterationValues([]), 1);
    arktest.assertEQ(iterationValues([new Item(2), new Item(3)]), 6);
    arktest.assertEQ(genericIteration<Item>([new Item(2), new Item(3)]), 6);
    arktest.assertEQ(existingIterationBinding([]), 1);
    arktest.assertEQ(existingIterationBinding([new Item(2), new Item(3)]), 6);
}
