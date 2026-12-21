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

module invoke_order
let digits = 0;
function mark(x: int): int {
    digits = digits * 10 + x;
    return x;
}

function fixed(): (a: int, b?: int) => int {
    mark(1);
    return (a: int, b?: int) => mark(a + (b ?? 0));
}

function tuple(): [int, int] {
    mark(3);
    return [4, 5];
}

function emptyTuple(): [] {
    mark(6);
    return [];
}

function raised(): int {
    mark(4);
    throw new Error();
}

function discard(callback: () => string): void {
    callback();
}

function invoke(callback: (x: int, y?: int) => int): int {
    return callback(mark(3));
}

function abort(callback: (x: int, y?: int) => int): int {
    return callback(raised(), mark(7));
}

function main(): void {
    arktest.assertEQ(invoke(fixed()), 3);
    arktest.assertEQ(digits, 133);
    digits = 0;
    try {
        abort(fixed());
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(digits, 14);
    }
    digits = 0;
    arktest.assertEQ(fixed()(mark(2)), 2);
    arktest.assertEQ(digits, 122);
    digits = 0;
    arktest.assertEQ(fixed()(mark(2), mark(3)), 5);
    arktest.assertEQ(digits, 1235);
    digits = 0;
    try {
        fixed()(raised(), mark(7));
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(digits, 14);
    }

    digits = 0;
    const take = (a: int, ...values: [int, int]) => mark(a + values[1]);
    arktest.assertEQ(take(mark(2), ...tuple()), 7);
    arktest.assertEQ(digits, 237);

    digits = 0;
    const empty = (...values: []) => values.length;
    arktest.assertEQ(empty(...emptyTuple()), 0);
    arktest.assertEQ(digits, 6);

    const rest = (...args: FixedArray<int>) => args.length;
    arktest.assertEQ(rest(2, 4), 2);
    arktest.assertEQ(rest(), 0);
    const widen = (n: long) => n;
    arktest.assertEQ(widen(mark(1)), 1 as long);

    const unchecked: Any = (): Any => undefined;
    try {
        // @SuppressWarnings("unchecked-cast")
        discard(unchecked as () => string);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}
