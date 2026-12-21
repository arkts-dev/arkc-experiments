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

module typed_union_stores

final class Cell {
    value: int = 0;
}

final class Counter {
    private stored: int = 0;
    calls: int = 0;

    set value(x: int) {
        this.calls++;
        this.stored = x + 1;
    }

    get value(): int { return this.stored; }
}

let order: string = "";

function address(x: Cell | Counter): Cell | Counter {
    order += "a";
    return x;
}

function item(): int {
    order += "i";
    return 17;
}

function store(x: Cell | Counter): int {
    // @SuppressWarnings("union-property")
    return address(x).value = item();
}

function storeTuple(x: [int, string] | [int, boolean]): int {
    // @SuppressWarnings("union-property")
    return x[0] = 23;
}

function main(): void {
    const cell = new Cell();
    const counter = new Counter();
    arktest.assertEQ(store(cell), 17);
    arktest.assertEQ(store(counter), 17);
    arktest.assertEQ(order, "aiai");
    arktest.assertEQ(cell.value, 17);
    arktest.assertEQ(counter.value, 18);
    arktest.assertEQ(counter.calls, 1);
    const tuple: [int, boolean] = [1, true];
    arktest.assertEQ(storeTuple(tuple), 23);
    arktest.assertEQ(tuple[0], 23);
}
