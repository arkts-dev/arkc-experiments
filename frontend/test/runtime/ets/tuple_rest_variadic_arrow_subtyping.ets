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

// Cross both the fixed tuple wrapper and typed invocation arity boundaries.
type Values<T> = [T, T, T, T, T, T, T, T, T, T, T, T, T, T, T, T, T];
type Rest<T> = (...values: Values<T>) => T;
function numericRest(...values: Values<int>): int {
    let last = values[16];
    values[0] = 99;
    return last;
}
function makeNumeric(): Rest<int> { return numericRest; }
function makeGeneric<T>(): Rest<T> {
    return (...values: Values<T>): T => values[16];
}
function fixed(a0: int, a1: int, a2: int, a3: int, a4: int, a5: int, a6: int, a7: int, a8: int, a9: int, a10: int, a11: int, a12: int, a13: int, a14: int, a15: int, a16: int): int { return a16; }
function applyRest<T>(value: (...values: Values<T>) => T, values: Values<T>): T {
    return value(...values);
}
type OptionalTuple = (p0?: string, p1?: string, p2?: string, p3?: string, p4?: string, p5?: string, p6?: string, p7?: string, p8?: string, p9?: string, p10?: string, p11?: string, p12?: string, p13?: string, p14?: string, p15?: string, p16?: string, ...tail: []) => string;
function makeOptionalTuple(): OptionalTuple {
    return (p0?: string, p1?: string, p2?: string, p3?: string, p4?: string, p5?: string, p6?: string, p7?: string, p8?: string, p9?: string, p10?: string, p11?: string, p12?: string, p13?: string, p14?: string, p15?: string, p16?: string, ...tail: []): string => p16 === undefined ? "missing" : p16;
}
type WiderValues<T> = [T, T, T, T, T, T, T, T, T, T, T, T, T, T, T, T, T, boolean];
function applyWider<T>(value: (...values: Values<T>) => T, values: WiderValues<T>): T {
    return value(...values);
}
let reads: int = 0;
function next(): int { reads++; return reads; }
function main(): void {
    let original: Values<int> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17];
    let numeric = makeNumeric();
    let wider: WiderValues<int> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, true];
    arktest.assertEQ(applyWider<int>(numeric, wider), 17);
    arktest.assertEQ(wider[0], 1);
    arktest.assertEQ(applyRest<int>(numeric, original), 17);
    arktest.assertEQ(applyRest<int>(fixed, original), 17);
    arktest.assertEQ(original[0], 1);
    arktest.assertEQ(numericRest(...original), 17);
    arktest.assertEQ(original[0], 1);
    arktest.assertEQ(numeric(next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next(), next()), 17);
    arktest.assertEQ(reads, 17);
    let optional = makeOptionalTuple();
    arktest.assertEQ(optional(), "missing");
    arktest.assertEQ(optional("first"), "missing");
    arktest.assertEQ(optional.unsafeCall(), "missing");
    arktest.assertEQ(optional("value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "last"), "last");
    let genericCall = makeGeneric<string>();
    arktest.assertEQ(genericCall("value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "value", "last"), "last");
}
