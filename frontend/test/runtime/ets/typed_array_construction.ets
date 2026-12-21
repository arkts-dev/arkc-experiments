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

module typed_array_construction

let trace = 0;
function mark(x: int): int {
    trace = 10 * trace + x;
    return x;
}
function stop(): int {
    throw new Error("stop");
}
function nested(): FixedArray<ValueArray<int>> {
    return [[mark(1), mark(2)], [mark(3)]];
}
function interrupted(): int[] {
    return [mark(4), stop(), mark(5)];
}
function collect(...xs: FixedArray<int>): FixedArray<int> { return xs; }
function make(): FixedArray<int> { return collect(mark(6), mark(7)); }
function empty(): FixedArray<int> { return collect(); }
function apply(f: (...xs: ValueArray<int>) => int): int {
    return f(mark(8), mark(9));
}
function pair(f: (...xs: [string, int]) => string): string {
    return f("item", 7);
}

function main(): void {
    const xs = nested();
    arktest.assertEQ(trace, 123);
    arktest.assertEQ(xs[0][1], 2);
    arktest.assertEQ(xs[1][0], 3);
    arktest.expectThrow(() => { interrupted(); }, (e) => e.message === "stop");
    arktest.assertEQ(trace, 1234);
    trace = 0;
    const values = make();
    arktest.assertEQ(trace, 67);
    arktest.assertEQ(values[1], 7);
    arktest.assertTrue(empty() !== empty());
    arktest.assertEQ(apply((...args: ValueArray<int>): int => args[0] + args[1]), 17);
    arktest.assertEQ(trace, 6789);
    arktest.assertEQ(pair((...args: [string, int]): string => args[0] + args[1].toString()), "item7");
}
