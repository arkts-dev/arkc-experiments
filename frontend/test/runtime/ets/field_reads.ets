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

module field_reads

class Cell<T> {
    value: T;
    constructor(value: T) { this.value = value; }
    get current(): T { return this.value; }
    set current(next: T) { this.value = next; }
}

let reads = 0;
function receiver<T>(value: Cell<T>): Cell<T> {
    reads++;
    return value;
}

function read(cell: Cell<string>): string { return receiver(cell).value; }
function discard(cell: Cell<string>): void { receiver(cell).value; }
function discardGetter(cell: Cell<string>): void { receiver(cell).current; }

let evaluations = 0;
function next(): int {
    evaluations++;
    return reads;
}
function write(cell: Cell<int>): void { receiver(cell).value = next(); }
function update(cell: Cell<int>): void { receiver(cell).current = next(); }
function fail(): Cell<int> { throw new Error(); }
function unreachableStore(): void { fail().value = next(); }

class Base {
    n: int = 1;
    get count(): int { return this.n; }
}
class Derived extends Base {
    override get count(): int { return 2; }
    original(): int { return super.count; }
}

function virtualRead(x: Base): int { return x.count; }

function main(): void {
    arktest.assertEQ(read(new Cell<string>("a")), "a");
    const wrong: Any = new Cell<Any>(undefined);
    // @SuppressWarnings("unchecked-cast")
    const cell = wrong as Cell<string>;
    try {
        discard(cell);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
    try {
        discardGetter(cell);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
    arktest.assertEQ(reads, 3);
    const numbers = new Cell<int>(0);
    write(numbers);
    arktest.assertEQ(numbers.value, 4);
    update(numbers);
    arktest.assertEQ(numbers.value, 5);
    try {
        unreachableStore();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof Error);
    }
    arktest.assertEQ(evaluations, 2);
    const child = new Derived();
    arktest.assertEQ(virtualRead(child), 2);
    arktest.assertEQ(child.original(), 1);
}
