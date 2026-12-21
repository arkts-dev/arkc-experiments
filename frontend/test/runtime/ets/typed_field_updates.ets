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

module typed_field_updates

let trace: int = 0;
let counter: int = 1;
class Cell {
    current: int = 10;
    static count: int = 20;
}
const first = new Cell();
const second = new Cell();
let selected = first;

function receiver(): Cell { trace = trace * 10 + 1; return selected; }
function rhs(fail: boolean): int {
    trace = trace * 10 + 2;
    selected = second;
    if (fail) { throw new Error("rhs"); }
    first.current = 100;
    return 3;
}
function assign(fail: boolean): int { return receiver().current = rhs(fail); }
function compound(fail: boolean): int { return receiver().current -= rhs(fail); }
function prefix(): int { return ++receiver().current; }
function postfix(): int { return receiver().current--; }
function nullReceiver(cell: Cell | undefined): int { return cell!.current = rhs(false); }

function useStatic(): int {
    counter = 2;
    for (; counter < 3; counter++) {}
    const old = Cell.count++;
    return old * 100 + (counter += 3) * 10 + --Cell.count;
}

class Box<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function discard(box: Box<Int>): void { box.value += rhs(false); }

class Wide {
    current: float = 0;
}
// @SuppressWarnings("numeric-precision")
function widen(cell: Wide, value: int): float { return cell.current = value; }

function main(): void {
    arktest.assertEQ(compound(false), 7);
    arktest.assertEQ(first.current, 7);
    arktest.assertEQ(second.current, 10);
    arktest.assertEQ(trace, 12);
    trace = 0;
    selected = first;
    arktest.assertEQ(prefix(), 8);
    arktest.assertEQ(postfix(), 8);
    arktest.assertEQ(first.current, 7);
    arktest.assertEQ(trace, 11);
    trace = 0;
    arktest.expectThrow(() => { assign(true); });
    arktest.assertEQ(first.current, 7);
    arktest.assertEQ(trace, 12);
    trace = 0;
    selected = first;
    arktest.assertEQ(assign(false), 3);
    arktest.assertEQ(first.current, 3);
    arktest.assertEQ(second.current, 10);
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.expectThrow(() => { nullReceiver(undefined); }, (e) => e instanceof NullPointerError);
    arktest.assertEQ(trace, 0);
    // @SuppressWarnings("unchecked-cast")
    const erased = new Box<string>("wrong") as Box<Int>;
    arktest.expectThrow(() => { discard(erased); }, (e) => e instanceof ClassCastError);
    arktest.assertEQ(trace, 0);
    arktest.assertEQ(useStatic(), 2080);
    const wide = new Wide();
    arktest.assertEQ(Float.toInt(widen(wide, 16777217)), 16777216);
    arktest.assertEQ(Float.toInt(wide.current), 16777216);
}
