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

module checked_accessor_update

let trace: int = 0;
function digit(d: int): void { trace = trace * 10 + d; }
class Cell {
    current: int = 10;
    fail: boolean = false;
    get value(): int {
        digit(2);
        if (this.fail) { throw new Error("get"); }
        return this.current;
    }
    set value(x: int) { digit(4); this.current = x * 2; }
}
class Level {
    get child(): Cell { digit(1); return current; }
}
const level = new Level();
const first = new Cell();
const second = new Cell();
let current: Cell = first;
function rhs(fail: boolean): int {
    digit(3);
    current = second;
    if (fail) { throw new Error("rhs"); }
    return 3;
}
function compound(fail: boolean): int { return level.child.value -= rhs(fail); }
function prefix(): int { return ++level.child.value; }
function postfix(): int { return level.child.value--; }
function discard(): void { level.child.value++; }

class Lossy {
    current: float = 0;
    get value(): int { return 16777216; }
    set value(x: float) { this.current = x; }
}
function compoundLossy(cell: Lossy): int { return cell.value += 1; }
function prefixLossy(cell: Lossy): int { return ++cell.value; }
function postfixLossy(cell: Lossy): int { return cell.value++; }

function main(): void {
    arktest.assertEQ(compound(false), 7);
    arktest.assertEQ(first.current, 14);
    arktest.assertEQ(second.current, 10);
    arktest.assertEQ(trace, 1234);
    current = first;
    trace = 0;
    arktest.assertEQ(prefix(), 15);
    arktest.assertEQ(postfix(), 30);
    discard();
    arktest.assertEQ(first.current, 118);
    arktest.assertEQ(trace, 124124124);
    trace = 0;
    arktest.expectThrow(() => { compound(true); });
    arktest.assertEQ(trace, 123);
    current = first;
    first.fail = true;
    trace = 0;
    arktest.expectThrow(() => { compound(false); });
    arktest.assertEQ(trace, 12);
    arktest.assertEQ(first.current, 118);

    const lossy = new Lossy();
    // The setter rounds its float argument. Prefix keeps the computed int,
    // while compound assignment yields the argument converted back to int.
    arktest.assertEQ(compoundLossy(lossy), 16777216);
    arktest.assertEQ(prefixLossy(lossy), 16777217);
    arktest.assertEQ(postfixLossy(lossy), 16777216);
    arktest.assertEQ(Float.toInt(lossy.current), 16777216);
}
