/**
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

module checked_accessor_update_dispatch

let trace: int = 0;
class Cell<T> {
    current: T;
    constructor(initial: T) { this.current = initial; }
    get value(): T { trace = trace * 10 + 1; return this.current; }
    set value(x: T) { trace = trace * 10 + 3; this.current = x; }
}
function rhs(): int { trace = trace * 10 + 2; return 2; }
function add(cell: Cell<Int>): int { return cell.value += rhs(); }
function increment(cell: Cell<Int>): void { cell.value++; }

class Base {
    current: int = 3;
    get value(): int { return this.current; }
    set value(x: int) { this.current = x; }
}
class Child extends Base {
    get value(): int { return -15; }
    set value(x: int) { this.current = -500; }
    adjust(): int { return super.value++; }
}
class Globals {
    static current: int = 3;
    static get value(): int { return Globals.current; }
    static set value(x: int) { Globals.current = x; }
}
function staticUpdate(): int { return ++Globals.value; }

enum Mark { End = "!" }

function append(cell: Cell<string>, mark: Mark): string {
    return cell.value += mark;
}

function main(): void {
    const cell = new Cell<Int>(11);
    arktest.assertEQ(add(cell), 13);
    increment(cell);
    arktest.assertEQ(cell.current, 14);
    arktest.assertEQ(trace, 12313);
    trace = 0;
    // @SuppressWarnings("unchecked-cast")
    const erased = new Cell<string>("wrong") as Cell<Int>;
    arktest.expectThrow(() => { add(erased); }, (e) => e instanceof ClassCastError);
    arktest.assertEQ(trace, 1);
    trace = 0;
    arktest.expectThrow(() => { increment(erased); }, (e) => e instanceof ClassCastError);
    arktest.assertEQ(trace, 1);
    trace = 0;
    const text = new Cell<string>("added");
    arktest.assertEQ(append(text, Mark.End), "added!");
    arktest.assertEQ(trace, 13);
    arktest.assertEQ(text.current, "added!");
    const child = new Child();
    arktest.assertEQ(child.adjust(), 3);
    arktest.assertEQ(child.current, 4);
    arktest.assertEQ(staticUpdate(), 4);
    arktest.assertEQ(Globals.current, 4);
}
