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

module setter_result

let order = 0;
function mark(step: int): int {
    order = order * 10 + step;
    return step;
}

class Cell {
    saved: double = 0.0;
    set ordinary(value: double) { mark(4); this.saved = value + 1; }
    $_set(index: string, value: double) {
        mark(4);
        arktest.assertEQ(index, "key");
        this.saved = value + 2;
    }
}

set extra(this: Cell, value: double) { mark(4); this.saved = value + 3; }

function receiver(cell: Cell): Cell { mark(1); return cell; }
function key(): string { mark(2); return "key"; }
function fail(): string { mark(2); throw new Error("key"); }

function ordinary(cell: Cell): Object { return receiver(cell).ordinary = mark(3); }
function extension(cell: Cell): void { receiver(cell).extra = mark(3); }
function indexed(cell: Cell): Object { return receiver(cell)[key()] = mark(3); }

class Generic<T> {
    current: T;
    constructor(init: T) { this.current = init; }
    set val(v: T) { this.current = v; }
    $_set(i: int, v: T) { this.current = v; }
}

function pair(g: Generic<int>, n: int): int { return g.val = g[n] = n; }

function main(): void {
    const generic = new Generic<int>(0);
    arktest.assertEQ(pair(generic, 12), 12);
    arktest.assertEQ(generic.current, 12);

    const cell = new Cell();
    arktest.assertTrue(ordinary(cell) instanceof double);
    arktest.assertEQ(order, 134);
    arktest.assertEQ(cell.saved, 4.0);
    order = 0;
    extension(cell);
    arktest.assertEQ(order, 134);
    arktest.assertEQ(cell.saved, 6.0);
    order = 0;
    arktest.assertTrue(indexed(cell) instanceof double);
    arktest.assertEQ(order, 1234);
    arktest.assertEQ(cell.saved, 5.0);
    order = 0;
    arktest.expectThrow(() => { receiver(cell)[fail()] = mark(3); }, (e) => e.message == "key");
    arktest.assertEQ(order, 12);
}
