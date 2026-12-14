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

let trace = 0;

function value(n: int): int {
    trace = trace * 10 + n;
    return n;
}

function numbers(n: int): FixedArray<int> {
    return [value(n)];
}

function digits(...xs: int[]): int {
    return xs[0] * 100 + xs[1] * 10 + xs[2];
}

function overwrite(xs: FixedArray<int>): int {
    xs[0] = 9;
    return 3;
}

function overwriteTuple(xs: [int]): int {
    xs[0] = 9;
    return 3;
}

function append(xs: FixedArray<string>): FixedArray<string> {
    return ["yes", ...xs];
}

function main() {
    arktest.assertEQ(append(["yes"]).length, 2);

    arktest.assertEQ(digits(value(1), ...numbers(2), value(3)), 123);
    arktest.assertEQ(trace, 123);

    const xs: FixedArray<int> = [2];
    arktest.assertEQ(digits(1, ...xs, overwrite(xs)), 123);
    arktest.assertEQ(xs[0], 9);

    trace = 0;
    const array: FixedArray<int> = [value(1), ...numbers(2), value(3)];
    arktest.assertEQ(trace, 123);
    arktest.assertEQ(array[1], 2);

    const pair: [int] = [2];
    const tuple: [int, int, int] = [1, ...pair, overwriteTuple(pair)];
    arktest.assertEQ(tuple[1], 2);
    arktest.assertEQ(pair[0], 9);
}
