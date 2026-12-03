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

type Ints = FixedArray<Int>;
function drop(xs: Ints): void { xs[0]; }
function read(xs: Ints): Int { return xs[0]; }
function throughBound<T extends Ints>(xs: T): void { xs[0]; }
function dropElement<T extends Object>(xs: FixedArray<T>): void { xs[0]; }
function first<T>(xs: FixedArray<T>): T { return xs[0]; }
function iterate(xs: FixedArray<Int> | Iterable<Int | undefined>): void {
    for (const element of xs) {}
}
function optional(xs: FixedArray<Int | undefined>): void { xs[0]; }
function valueArray(xs: ValueArray<int>): void { xs[0]; }

function singleton<T extends Object>(x: T): FixedArray<Array<T>> { return [[x]]; }

function main(): void {
    arktest.assertEQ(singleton<string>("yes")[0][0], "yes");
    arktest.assertEQ(singleton<Int>(4)[0][0], 4);
    const numbers = [1, Long.MAX_VALUE];
    arktest.assertTrue(numbers[0] instanceof Int);
    arktest.assertTrue(numbers[1] instanceof Long);
    const filled = new FixedArray<Int>(3, 1);
    arktest.assertEQ(filled[2], 1);
    const slots = new FixedArray<Int | undefined>(1);
    // @SuppressWarnings("W369037")
    const ints = slots as FixedArray<Int>;
    optional(slots);
    arktest.assertEQ(first(slots), undefined);
    arktest.expectThrow(() => { drop(ints); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { read(ints); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { throughBound(ints); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { dropElement(ints); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { iterate(ints); }, (e: Error) => e instanceof NullPointerError);
    slots[0] = 4;
    drop(ints);
    arktest.assertEQ(read(ints), 4);
    valueArray([0]);
}
