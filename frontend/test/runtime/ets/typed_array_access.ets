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

module typed_array_access

let order = 0;
function mark(digit: int, value: int): int {
    order = order * 10 + digit;
    return value;
}

function receiver(rows: FixedArray<FixedArray<int>>): FixedArray<FixedArray<int>> {
    mark(1, 0);
    return rows;
}

function nested(rows: FixedArray<FixedArray<int>>, row: int, column: int): int {
    return receiver(rows)[mark(2, row)][mark(3, column)];
}

function generic<T>(values: FixedArray<T>, index: byte): T { return values[index]; }
function count<T extends FixedArray<int>>(values: T): int { return values.length; }
function discard(values: FixedArray<int>, index: int): void { values[mark(4, index)]; }
function readChar(values: ValueArray<char>, index: short): char { return values[index]; }

function main(): void {
    const present: FixedArray<int> = [17, 23];
    const rows: FixedArray<FixedArray<int>> = [present];
    arktest.assertEQ(nested(rows, 0, 1), 23);
    arktest.assertEQ(order, 123);
    arktest.assertEQ(count(present), 2);
    arktest.assertEQ(generic(present, 0), 17);
    const optional: FixedArray<int | undefined> = [undefined];
    arktest.assertEQ(generic(optional, 0), undefined);
    const chars: ValueArray<char> = [c'\uffff'];
    arktest.assertEQ(readChar(chars, 0), c'\uffff');

    order = 0;
    arktest.expectThrow(() => { nested(rows, 1, 0); }, (e) => e instanceof ArrayIndexOutOfBoundsError);
    arktest.assertEQ(order, 12);
    order = 0;
    arktest.expectThrow(() => { nested(rows, 0, 2); }, (e) => e instanceof ArrayIndexOutOfBoundsError);
    arktest.assertEQ(order, 123);

    // @SuppressWarnings("unchecked-cast")
    const sparse = optional as FixedArray<int>;
    order = 0;
    arktest.expectThrow(() => { discard(sparse, 0); }, (e) => e instanceof NullPointerError);
    arktest.assertEQ(order, 4);
    const sparseRows: FixedArray<FixedArray<int> | undefined> = [undefined];
    // @SuppressWarnings("unchecked-cast")
    const missedRow = sparseRows as FixedArray<FixedArray<int>>;
    order = 0;
    arktest.expectThrow(() => { nested(missedRow, 0, 0); }, (e) => e instanceof NullPointerError);
    arktest.assertEQ(order, 12);
}
