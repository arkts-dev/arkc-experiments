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

module typed_numeric_comparisons

function genericOrder<T extends long>(x: T, y: double): int {
    if (x > y) { return 1; }
    return 0;
}

function mixedOrder(x: long, y: double): int {
    if (x < y) { return -1; }
    if (x > y) { return 1; }
    return x === y ? 0 : 2;
}

function reverseOrder(y: double, x: long): int {
    if (y <= x) { return y == x ? 0 : -1; }
    if (y >= x) { return 1; }
    return y != x ? 2 : 3;
}

function compareFloat(x: float, y: float): int {
    if (x < y) { return -1; }
    if (x >= y) { return 1; }
    return x !== y ? 2 : 3;
}

function exactFloatLong(x: long, y: float): int { return x === y ? 1 : 0; }
function distinguish(x: int, y: float): int { return x > y ? 1 : 0; }
function signedOrder(x: byte, y: long): int { return x < y ? 1 : 0; }
function shortOrder(x: short, y: int): int { return x <= y ? 1 : 0; }
function charOrder(x: char, y: char): int { return x > y ? 1 : 0; }

let order = 0;
function left(x: long): long { order = order * 10 + 1; return x; }
function right(y: double): double { order = order * 10 + 2; return y; }
function record(digit: int): int { order = order * 10 + digit; return digit; }

function withEffects(x: long, y: double): int {
    return left(x) >= right(y) ? record(3) : record(4);
}

function main(): void {
    arktest.assertEQ(genericOrder<long>(9007199254740993, 9007199254740992.0), 1);
    arktest.assertEQ(mixedOrder(9007199254740993, 9007199254740992.0), 1);
    arktest.assertEQ(mixedOrder(9223372036854775807, 9223372036854775808.0), -1);
    arktest.assertEQ(mixedOrder(-9223372036854775808, -9223372036854775808.0), 0);
    arktest.assertEQ(reverseOrder(9007199254740992.0, 9007199254740993), -1);
    arktest.assertEQ(reverseOrder(9223372036854775808.0, 9223372036854775807), 1);
    arktest.assertEQ(reverseOrder(-0.0, 0), 0);
    arktest.assertEQ(mixedOrder(0, Double.NaN), 2);
    arktest.assertEQ(reverseOrder(Double.NaN, 0), 2);
    arktest.assertEQ(compareFloat(Float.NaN, 1.0f), 2);
    arktest.assertEQ(compareFloat(1.0f, Float.NaN), 2);
    arktest.assertEQ(compareFloat(-0.0f, 0.0f), 1);
    arktest.assertEQ(exactFloatLong(9007199254740993, 9007199254740992.0f), 0);
    arktest.assertEQ(exactFloatLong(9007199254740992, 9007199254740992.0f), 1);
    arktest.assertEQ(distinguish(16777217, 16777216.0f), 1);
    arktest.assertEQ(signedOrder(-128, 1), 1);
    arktest.assertEQ(shortOrder(-32768, 0), 1);
    arktest.assertEQ(charOrder(c'\uffff', c'\u0000'), 1);
    arktest.assertEQ(withEffects(9007199254740993, 9007199254740992.0), 3);
    order = order * 10 + 9;
    arktest.assertEQ(withEffects(0, Double.NaN), 4);
    arktest.assertEQ(order, 1239124);
}
