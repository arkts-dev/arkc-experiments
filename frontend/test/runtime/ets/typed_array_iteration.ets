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

module typed_array_iteration

let opened: int = 0;
function select(values: ValueArray<int>): ValueArray<int> {
    opened++;
    return values;
}

function route(values: ValueArray<int>): int {
    let count: int = 0;
    outer: for (const value of select(values)) {
        for (const factor of values) {
            if (value == 2) { continue outer; }
            count = count + value * factor;
            if (count > 7) { break outer; }
        }
    }
    return count;
}

function assign(values: FixedArray<int>): int {
    let last: int = 0;
    for (last of values) {
        if (last > 3) { return last; }
    }
    return last;
}

class Item {}
let visits: int = 0;
function visit(values: FixedArray<Item>): void {
    for (const item of values) {
        visits++;
    }
}

function main(): void {
    const values: ValueArray<int> = [2, 1, 3];
    arktest.assertEQ(route(values), 12);
    arktest.assertEQ(opened, 1);
    const ints: FixedArray<int> = [2, 4, 9];
    arktest.assertEQ(assign(ints), 4);
    const holes = new FixedArray<Item | undefined>(1);
    // @SuppressWarnings("unchecked-cast")
    arktest.expectThrow(() => { visit(holes as FixedArray<Item>); });
    arktest.assertEQ(visits, 0);
}
