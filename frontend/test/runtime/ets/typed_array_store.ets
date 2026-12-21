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

module typed_array_store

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
    return receiver(rows)[mark(2, row)][mark(3, column)] = mark(4, 17);
}

function stop(): never {
    mark(4, 0);
    throw new IllegalStateError("RHS");
}

function abrupt(rows: FixedArray<FixedArray<int>>): void {
    receiver(rows)[mark(2, 0)][mark(3, 5)] = stop();
}

function widen(values: ValueArray<long>, input: int): long { return values[0] = input; }
function discard(values: FixedArray<long>, input: int): void { values[0] = input; }
function wide(values: FixedArray<Object>, item: string): string { return values[0] = item; }
function big(values: FixedArray<Object>, item: bigint): bigint { return values[0] = item; }

function main(): void {
    const inner: FixedArray<int> = [5];
    const rows: FixedArray<FixedArray<int>> = [inner];
    arktest.assertEQ(nested(rows, 0, 0), 17);
    arktest.assertEQ(inner[0], 17);
    arktest.assertEQ(order, 1234);

    order = 0;
    arktest.expectThrow(() => { nested(rows, 1, 0); }, (e) => e instanceof ArrayIndexOutOfBoundsError);
    arktest.assertEQ(order, 12);
    order = 0;
    arktest.expectThrow(() => { nested(rows, 0, 5); }, (e) => e instanceof ArrayIndexOutOfBoundsError);
    arktest.assertEQ(order, 1234);
    order = 0;
    arktest.expectThrow(() => { abrupt(rows); }, (e) => e instanceof IllegalStateError);
    arktest.assertEQ(order, 1234);
    arktest.assertEQ(inner[0], 17);

    const sparseRows: FixedArray<FixedArray<int> | undefined> = [undefined];
    // @SuppressWarnings("unchecked-cast")
    const missingRow = sparseRows as FixedArray<FixedArray<int>>;
    order = 0;
    arktest.expectThrow(() => { nested(missingRow, 0, 0); }, (e) => e instanceof NullPointerError);
    arktest.assertEQ(order, 12);

    const primitive: ValueArray<long> = [0 as long];
    arktest.assertEQ(widen(primitive, -123), (-123) as long);
    arktest.assertEQ(primitive[0], (-123) as long);
    const boxed: FixedArray<long> = [0 as long];
    discard(boxed, 41);
    arktest.assertEQ(boxed[0], 41 as long);

    const empty: FixedArray<Object | undefined> = [undefined];
    // @SuppressWarnings("unchecked-cast")
    const objects = empty as FixedArray<Object>;
    arktest.assertEQ(wide(objects, "stored"), "stored");
    arktest.assertEQ(objects[0] as String, "stored");
    const input = 1234567890123456789n;
    const result = big(objects, input);
    arktest.assertEQ(result, input);
    arktest.assertEQ(objects[0] as BigInt, result);
}
