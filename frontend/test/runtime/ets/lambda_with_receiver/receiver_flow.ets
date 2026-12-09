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

class Receiver {}
class Item extends Receiver {
    read(): int { return 7; }
    next(): Item { return this; }
}

function readReceiver(this: Receiver): int {
    const alias = this;
    const isItem = this instanceof Item;
    return isItem ? alias.read() : 0;
}

function readAfterCast(this: Receiver): int {
    this as Item;
    return this.read();
}

function advance(this: Receiver, count: int): boolean {
    let item: Receiver = new Item();
    let seen = false;
    while (count-- > 0) {
        if (this instanceof Item) {
            seen = item instanceof Item;
            item = this.next();
        }
    }
    return seen;
}

function invoke(receiver: Receiver, callback: (this: Receiver) => int): int {
    return callback(receiver);
}

function withReceiver(callback: (this: Receiver) => int): int { return callback(new Receiver()); }
function withoutReceiver(callback: () => int): int { return callback(); }
overload choose { withReceiver, withoutReceiver }

function readWithFallback(this: Item): int {
    return choose() { return this.read(); };
}

class Parent {
    constructor(callback: (this: Item) => int) {
        arktest.assertEQ(callback(new Item()), 7);
    }
}

class Child extends Parent {
    constructor() {
        super((this: Item): int => this.read());
    }
}

function main(): void {
    new Child();
    arktest.assertEQ(readReceiver(new Item()), 7);
    arktest.assertEQ(readAfterCast(new Item()), 7);
    arktest.assertTrue(advance(new Item(), 2));
    arktest.assertEQ(readWithFallback(new Item()), 7);
    arktest.assertEQ(invoke(new Item()) {
        if (this instanceof Item) {
            const callback = () => this.read();
            return callback();
        }
        return 0;
    }, 7);
}
