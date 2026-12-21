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

module typed_short_circuit

let trace = 0;
const stop = new Error("stop");

function mark(n: int, value: boolean): boolean {
    trace = 10 * trace + n;
    return value;
}

function fail(): never { throw stop; }

function nested(a: boolean, b: boolean, c: boolean): boolean {
    return mark(1, a) && (mark(2, b) || mark(3, c));
}

function guarded(s: string | undefined, min: int): boolean {
    return s !== undefined && s.length >= min;
}

function branch(a: boolean, b: boolean): int {
    if ((mark(1, a) || mark(2, b)) && mark(3, true)) { return 1; }
    return 2;
}

function required(ready: boolean): boolean { return ready || fail(); }
function either(ready: boolean): int { return ready || fail() ? 3 : 4; }
function both(ready: boolean): int {
    if (ready && fail()) { return 5; }
    return 6;
}

function main(): void {
    arktest.assertFalse(nested(false, true, true));
    arktest.assertEQ(trace, 1);
    trace = 0;
    arktest.assertTrue(nested(true, true, false));
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.assertFalse(nested(true, false, false));
    arktest.assertEQ(trace, 123);
    trace = 0;
    arktest.assertEQ(branch(true, false), 1);
    arktest.assertEQ(trace, 13);
    trace = 0;
    arktest.assertEQ(branch(false, false), 2);
    arktest.assertEQ(trace, 12);
    arktest.assertFalse(guarded(undefined, 0));
    arktest.assertTrue(guarded("abc", 3));
    arktest.assertFalse(guarded("abc", 4));
    arktest.assertTrue(required(true));
    arktest.expectThrow(() => { required(false); }, e => e === stop);
    arktest.assertEQ(either(true), 3);
    arktest.assertEQ(both(false), 6);
    arktest.expectThrow(() => { either(false); }, e => e === stop);
    arktest.expectThrow(() => { both(true); }, e => e === stop);
}
