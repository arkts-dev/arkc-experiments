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
    value: int = 7;
    read(): int { return 7; }
    fail(): int { throw new Error("after store"); }
}
function explicitThrow(value: Item): int {
    const failure = new Error("after copy");
    let result: Item;
    try { result = value; throw failure; }
    catch (error) { return result.read(); }
}
function normalOrCatch(value: Item, fail: boolean): int {
    const failure = new Error("after copy");
    let result: Item;
    try {
        result = value;
        if (fail) { throw failure; }
    } catch (error) { return result.read(); }
    return result.read();
}
function crossedFinalizer(value: Item): int {
    const failure = new Error("before finally");
    let result: Item;
    try {
        try { throw failure; } finally { result = value; }
    } catch (error) { return result.read(); }
}
function genericReference<T extends int>(value: T, item: Item): int {
    const failure = new Error("generic reference copy");
    let result: Item;
    try {
        let view: Object = value;
        result = item;
        throw failure;
    } catch (error) { return result.read(); }
}

function nestedStore(item: Object, previous: Object): boolean {
    let saved: Object;
    let boxed: Object = previous;
    try {
        boxed = (saved = item) as long;
    } catch (error) {
        arktest.assertTrue(error instanceof ClassCastError);
        return saved === item && boxed === previous;
    }
    return false;
}

function receiverStore(item: Item): int {
    let saved: Item;
    let boxed: Object;
    try {
        boxed = (saved = item).fail();
    } catch (error) {
        return saved.read();
    }
    return 0;
}

function arithmeticBeforeThrow(item: Item, failure: Error, first: boolean): int {
    let saved: Item;
    try {
        const sum = first ? (saved = item).value + 1 : 1 + (saved = item).value;
        throw failure;
    } catch (error) {
        return saved.read();
    }
}

class Calls {
    static fail(first: Item, second: Item): never { throw new Error("static method"); }
}

function fail(value: Item): never { throw new Error("function"); }

function fail(this: Item, value: Item): never { throw new Error("extension"); }

function directCall(item: Item): Item {
    let saved: Item;
    try { fail(saved = item); } catch (error) { return saved; }
}

function staticCall(item: Item): Item {
    let saved: Item;
    try { Calls.fail(item, saved = item); } catch (error) { return saved; }
}

function extensionCall(item: Item): Item {
    let saved: Item;
    try { item.fail(saved = item); } catch (error) { return saved; }
}

function invoke(read: () => int): int { return read(); }

function trailingCaptureAfterStore(): int {
    let value: Object = new Object();
    value = new Item();
    return invoke() { return value.read(); };
}

function invokeWithReceiver(receiver: Item, offset: int = 2, read?: (this: Item) => int): int {
    return offset + read!(receiver);
}

function receiverCaptureAfterStore(item: Item): int {
    let value: Object = new Object();
    value = item;
    return invokeWithReceiver(item) { return value.read() + this.read(); };
}

function main() {
    arktest.assertEQ(explicitThrow(new Item()), 7);
    arktest.assertEQ(normalOrCatch(new Item(), true), 7);
    arktest.assertEQ(normalOrCatch(new Item(), false), 7);
    arktest.assertEQ(crossedFinalizer(new Item()), 7);
    arktest.assertEQ(genericReference<int>(1, new Item()), 7);
    arktest.assertTrue(nestedStore(new Item(), new Object()));
    arktest.assertEQ(receiverStore(new Item()), 7);
    arktest.assertEQ(arithmeticBeforeThrow(new Item(), new Error(), true), 7);
    arktest.assertEQ(arithmeticBeforeThrow(new Item(), new Error(), false), 7);
    const item = new Item();
    arktest.assertTrue(directCall(item) === item);
    arktest.assertTrue(staticCall(item) === item);
    arktest.assertTrue(extensionCall(item) === item);
    arktest.assertEQ(trailingCaptureAfterStore(), 7);
    arktest.assertEQ(receiverCaptureAfterStore(item), 16);
}
