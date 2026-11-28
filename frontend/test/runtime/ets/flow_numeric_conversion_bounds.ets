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

type Real = Double;

type MaybeNumber<T extends Double> = T | undefined;

function unchanged<T>(value: T): T { return value; }

function guardedDouble<T>(value: T): T {
    if (value instanceof Double) {
        arktest.assertEQ(value + 0.5, 1.75);
        arktest.assertEQ(2.0 - value, 0.75);
        arktest.assertEQ(value * value, 1.5625);
        arktest.assertEQ(value / 0.5, 2.5);
        arktest.assertEQ(value % 1.0, 0.25);
        arktest.assertEQ(-value, -1.25);
        arktest.assertEQ(+value, 1.25);
        arktest.assertTrue(value > 1.0);
        arktest.assertTrue(value < 2.0);
        const original: T = value;
        return unchanged<T>(original);
    }
    return value;
}

function guardedLong<T>(value: T): T {
    if (value instanceof Long) {
        arktest.assertEQ(value + 1, 4294967297 as long);
        arktest.assertEQ(value << 1, 8589934592 as long);
        arktest.assertEQ(value | 3, 4294967299 as long);
        arktest.assertEQ(value >> 32, 1 as long);
        arktest.assertTrue(value > 2147483647);
        arktest.assertEQ(-value, -4294967296 as long);
    }
    return value;
}

function bounded<T extends Long>(value: T): long {
    return (value + 3) - 1;
}

function nullable<T extends Double>(value: MaybeNumber<T>): double {
    if (value !== undefined) {
        return value + 0.5;
    }
    return 0.0;
}

function guardedBoolean<T>(value: T): T {
    if (value instanceof Boolean) {
        arktest.assertFalse(value & false);
        arktest.assertTrue(value | true);
    }
    return value;
}

function numericWrites(): void {
    let small: byte = 127;
    arktest.assertEQ(small++, 127);
    arktest.assertEQ(small, -128);
    small += 1;
    arktest.assertEQ(small, -127);
    let medium: short = 32767;
    arktest.assertEQ(++medium, -32768);
    medium -= 1;
    arktest.assertEQ(medium, 32767);
    let large: long = 4294967296 as long;
    arktest.assertEQ(++large, 4294967297 as long);
    large *= 2;
    arktest.assertEQ(large, 8589934594 as long);
    let floating: Double = 1.25;
    arktest.assertEQ(floating++, 1.25);
    floating += 0.5;
    arktest.assertEQ(floating, 2.75);
}

function main(): void {
    arktest.assertEQ(guardedDouble<double>(1.25), 1.25);
    arktest.assertEQ(guardedDouble<string>("other"), "other");
    arktest.assertEQ(guardedLong<long>(4294967296 as long), 4294967296 as long);
    arktest.assertEQ(bounded<long>(4294967296 as long), 4294967298 as long);
    arktest.assertEQ(nullable<double>(1.25), 1.75);
    arktest.assertEQ(nullable<double>(undefined), 0.0);
    arktest.assertTrue(guardedBoolean<boolean>(true));
    let real: Real = 1.25;
    arktest.assertEQ(real * 2.0, 2.5);
    numericWrites();
}
