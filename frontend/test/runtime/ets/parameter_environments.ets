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

module parameter_environments;

let seed: int = 23;

class Item {
    value: int = 7;
}

type Mapper = (Item: Item) => Item;

function identity<T>(T: T): T {
    return T;
}

function apply(Item: Item, f: (x: Item) => Item): Item {
    return f(Item);
}

function make(): Item {
    return new Item();
}

function withDefault(Item: Item = make(), mapper: Mapper = value => value): Item {
    return mapper(Item);
}

function compute(initial: int = seed, take: () => int = (): int => initial + seed): int {
    let seed: int = 42;
    initial++;
    return take() + seed;
}

function outer(seed: int): int {
    let f = (read: () => int = (): int => seed): int => {
        let seed: int = 42;
        return read() + seed;
    };
    seed++;
    return f();
}

function shared(x: int = 1, next: () => int = (): int => ++x): int {
    return next() + x;
}

class Container {
    value: int;
    constructor(value: int = seed) {
        let seed: int = 42;
        this.value = value + seed;
    }
}

class Derived extends Container {
    constructor(value: int = 6) {
        super(value);
    }
}

function main(): void {
    let item = new Item();
    arktest.assertEQ(identity(item), item);
    arktest.assertEQ(apply(item, (value: Item): Item => value), item);
    arktest.assertEQ(withDefault(item), item);
    arktest.assertEQ(withDefault().value, 7);
    arktest.assertEQ(compute(), 89);
    arktest.assertEQ(compute(5), 71);
    arktest.assertEQ(outer(9), 52);
    arktest.assertEQ(shared(), 4);
    arktest.assertEQ(new Container().value, 65);
    arktest.assertEQ(new Derived().value, 48);
}
