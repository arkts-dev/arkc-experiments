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

module typed_constants

function identity<T>(arg: T): T { return arg; }

function large(): long { return identity<long>(9007199254740993); }
function narrow(): byte { return 127; }
function half(): float { return identity<float>(0.5f); }
function negativeFraction(): float { return -1.25; }
function negativeZero(): double { return -0.0; }
function negativeZeroLiteral(): double { return -0; }
function widenInteger(value: int): double { return -value; }
function boxed(): Object { return 17; }
function letter(): char { return identity<char>(c'λ'); }
function empty(): string | null { return null; }
function truth(): boolean { return true; }

function addBytes(x: byte, y: byte): int { return x + y; }
function multiplyBytes(x: byte, y: byte): int { return x * y; }
function addShorts(x: short, y: short): int { return x + y; }
function power(base: double, exponent: double): double { return base ** exponent; }
function divide(x: long, y: long): long { return x / y; }
function remainder(x: long, y: long): long { return x % y; }

function checkArithmetic(): void {
    arktest.assertEQ(negativeFraction(), -1.25f);
    arktest.assertEQ((16777216 + 1) as float, 16777216.0f);
    arktest.assertEQ((120 as byte) + (100 as byte), addBytes(120, 100));
    arktest.assertEQ((120 as byte) * (3 as byte), multiplyBytes(120, 3));
    arktest.assertEQ((30000 as short) + (10000 as short), addShorts(30000, 10000));
    arktest.assertEQ((-2.0) ** 2.0, power(-2.0, 2.0));
    arktest.assertEQ((-2.0) ** 3.0, power(-2.0, 3.0));
    arktest.assertEQ((-0.0) ** -3, Double.NEGATIVE_INFINITY);
    arktest.assertEQ(-9223372036854775808 / -1, divide(Long.MIN_VALUE, -1));
    arktest.assertEQ(-9223372036854775808 % -1, remainder(Long.MIN_VALUE, -1));
    arktest.assertEQ(-(-9223372036854775808), Long.MIN_VALUE);
    arktest.assertEQ(1 << (33 as long), 2);
    arktest.assertEQ(-1 >>> 1, 2147483647);
    arktest.assertEQ((1 as long) << 65, 2);
    arktest.assertFalse(0.0 / 0.0 == 0.0 / 0.0);
    arktest.assertEQ(Double.bitCastToLong(0.0 / 0.0), 0x7ff8000000000000);
    arktest.assertEQ(Double.bitCastToLong(-1.0 % 0.0), 0x7ff8000000000000);
    arktest.assertEQ(Float.bitCastToInt(0.0f / 0.0f), 0x7fc00000);
    arktest.assertEQ(Float.bitCastToInt(-1.0f % 0.0f), 0x7fc00000);
}

let observations: int = 0;
function observe(): int { observations++; return 7; }

function checkValues(): void {
    const result: byte = 3 * 4 == 12 ? 60 + 50 : 1;
    const alias: byte = result;
    arktest.assertEQ(alias, 110);
    const sum = 60 + 50;
    let b: byte = sum;
    let s: short = sum;
    arktest.assertEQ(b, 110);
    arktest.assertEQ(s, 110);
    arktest.assertTrue(sum instanceof Int);
    arktest.assertEQ(`id=${123456789012345678901234567890n},${1 + 1},${false}`,
                     "id=123456789012345678901234567890,2,false");
    arktest.assertTrue(123456789012345678901234567890n == 123456789012345678901234567890n);
    const selected = true ? 8 : observe();
    arktest.assertEQ(selected, 8);
    arktest.assertEQ(observations, 0);
    arktest.assertEQ(true && observe(), 7);
    arktest.assertEQ(false || observe(), 7);
    arktest.assertTrue(true || observe());
    arktest.assertFalse(false && observe());
    arktest.assertEQ(observations, 2);
    const absent: undefined = undefined;
    const emptyValue: null = null;
    arktest.assertEQ(absent ?? 12, 12);
    arktest.assertEQ(emptyValue ?? 13, 13);
}

function checkRuntimeDivision(): void {
    observations = 0;
    arktest.expectThrow(() => { observe() / 0; }, e => e instanceof ArithmeticError);
    arktest.assertEQ(observations, 1);
    arktest.expectThrow(() => { observe() % 0; }, e => e instanceof ArithmeticError);
    arktest.assertEQ(observations, 2);
}

function main(): void {
    checkArithmetic();
    checkValues();
    checkRuntimeDivision();
    arktest.assertEQ(large() - 9007199254740992, 1);
    arktest.assertEQ(narrow(), 127);
    arktest.assertEQ(half(), 0.5f);
    arktest.assertEQ(1.0 / negativeZero(), Double.NEGATIVE_INFINITY);
    arktest.assertEQ(1.0 / negativeZeroLiteral(), Double.NEGATIVE_INFINITY);
    arktest.assertEQ(1.0 / widenInteger(0), Double.POSITIVE_INFINITY);
    arktest.assertEQ(widenInteger(7), -7.0);
    arktest.assertTrue(boxed() instanceof Int);
    arktest.assertEQ(letter(), c'λ');
    arktest.assertTrue(empty() === null);
    arktest.assertTrue(truth());
}
