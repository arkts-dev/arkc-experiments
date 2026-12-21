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

class FillValue {}
enum Length { Two = 2 }

let trace = "";
function size(n: int): int {
    trace += "s";
    return n;
}
function item(): FillValue {
    trace += "v";
    return new FillValue();
}

function make<T>(x: T): () => FixedArray<Array<T>> {
    return () => new FixedArray<Array<T>>(2, [x]);
}

function repeated(n: short, value: long): ValueArray<long> {
    return new ValueArray<long>(n, value);
}

function fail(): int {
    trace += "x";
    throw new Error();
}

function main(): void {
    const items = new FixedArray<FillValue>(size(2), item());
    arktest.assertEQ(trace, "sv");
    arktest.assertTrue(items[0] === items[1]);

    trace = "";
    new FixedArray<FillValue>(size(0), item());
    arktest.assertEQ(trace, "sv");

    const functions = new FixedArray<(n: int) => int>(2, n => n + 1);
    arktest.assertTrue(functions[0] === functions[1]);
    arktest.assertEQ(functions[0](3), 4);

    arktest.assertEQ(new FixedArray<int>(Length.Two, 1).length, 2);
    arktest.assertEQ(new ValueArray<int>(Length.Two).length, 2);

    const nested = make<string>("hello")();
    arktest.assertTrue(nested[0] === nested[1]);
    arktest.assertEQ(nested[0][0], "hello");
    const numbers = repeated(2, 4294967297);
    arktest.assertEQ(numbers[1], 4294967297);

    trace = "";
    arktest.expectThrow(() => { new ValueArray<int>(size(0), fail()); }, (e) => e instanceof Error);
    arktest.assertEQ(trace, "sx");
    trace = "";
    arktest.expectThrow(() => { new FixedArray<FillValue>(fail(), item()); }, (e) => e instanceof Error);
    arktest.assertEQ(trace, "x");
}
