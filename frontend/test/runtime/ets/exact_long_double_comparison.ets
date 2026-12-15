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

function erased(x: Any, y: Any, equal: boolean) {
    arktest.assertEQ(x == y, equal);
    arktest.assertEQ(y === x, equal);
}

function check(x: long, y: double, order: int) {
    erased(x, y, order == 0);
    const less = x < y;
    const equal = y === x;
    arktest.assertEQ(less ? -1 : equal ? 0 : 1, order);
    arktest.assertEQ(x == y, order == 0);
    arktest.assertEQ(y === x, order == 0);
    arktest.assertEQ(y != x, order != 0);
    arktest.assertEQ(x !== y, order != 0);
    arktest.assertEQ((x < y), order < 0);
    arktest.assertEQ(y > x, order < 0);
    arktest.assertEQ(x >= y, order >= 0);
    arktest.assertEQ(y <= x, order >= 0);
    arktest.assertEQ(x > y, order > 0);
    arktest.assertEQ((y < x), order > 0);
    arktest.assertEQ(x <= y, order <= 0);
    arktest.assertEQ(y >= x, order <= 0);
}

function bounded<T extends long, U extends double>(n: T, d: U): boolean {
    return n > d && n !== d && d < n && !(d == n);
}

let trace = 0;
function integer(): long { trace = trace * 10 + 1; return 9007199254740993; }
function real(): double { trace = trace * 10 + 2; return 9007199254740992.0; }

function main() {
    arktest.assertTrue(bounded<long, double>(9007199254740993, 9007199254740992.0));
    arktest.assertTrue(integer() > real());
    arktest.assertFalse(real() === integer());
    arktest.assertEQ(trace, 1221);
    check(9007199254740993, 9007199254740992.0, 1);
    check(-9007199254740993, -9007199254740992.0, -1);
    check(9007199254740992, 9007199254740992.0, 0);
    check(9223372036854775807, 9223372036854775808.0, -1);
    check(-9223372036854775808, -9223372036854775808.0, 0);
    check(-9223372036854775808, -9223372036854777856.0, 1);
    check(9223372036854775807, 9223372036854774784.0, 1);
    check(0, -0.0, 0);
    check(1, 1.5, -1);
    check(-1, -1.5, 1);
    check(0, 1.0 / 0.0, -1);
    check(0, -1.0 / 0.0, 1);
}
