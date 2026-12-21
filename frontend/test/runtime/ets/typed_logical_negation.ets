/**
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

module typed_logical_negation

let trace: int = 0;
function left(value: boolean): boolean { trace = trace * 10 + 1; return value; }
function right(value: boolean, fail: boolean): boolean {
    trace = trace * 10 + 2;
    if (fail) { throw new Error("right"); }
    return value;
}

function invert(value: boolean): boolean { return !value; }
function erased(value: Any): boolean { return !value; }
function nonzero(a: int, b: int): boolean { return !!(a + b); }
function unordered(leftValue: double, rightValue: double): boolean {
    if (!(leftValue < rightValue)) { return true; }
    return false;
}

function conjunction(a: boolean, b: boolean, fail: boolean): int {
    trace = 0;
    if (!(left(a) && right(b, fail))) { return trace * 10 + 3; }
    return trace * 10 + 4;
}
function disjunction(a: boolean, b: boolean, fail: boolean): int {
    trace = 0;
    if (!(left(a) || right(b, fail))) { return trace * 10 + 3; }
    return trace * 10 + 4;
}

function main(): void {
    arktest.assertTrue(invert(false));
    arktest.assertFalse(invert(true));
    arktest.assertTrue(erased(undefined));
    arktest.assertTrue(erased(0));
    arktest.assertTrue(erased(Double.NaN));
    arktest.assertFalse(erased("0"));
    arktest.assertFalse(nonzero(2, -2));
    arktest.assertTrue(nonzero(2, 1));
    arktest.assertTrue(unordered(Double.NaN, 1.0));
    arktest.assertTrue(unordered(1.0, Double.NaN));
    arktest.assertFalse(unordered(0.0, 1.0));
    arktest.assertEQ(conjunction(false, true, true), 13);
    arktest.assertEQ(conjunction(true, true, false), 124);
    arktest.assertEQ(disjunction(true, false, true), 14);
    arktest.assertEQ(disjunction(false, false, false), 123);
    arktest.expectThrow(() => { conjunction(true, false, true); });
    arktest.assertEQ(trace, 12);
    arktest.expectThrow(() => { disjunction(false, true, true); });
    arktest.assertEQ(trace, 12);
}
