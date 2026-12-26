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
function negativeZero(): double { return -0.0; }
function negativeZeroLiteral(): double { return -0; }
function widenInteger(value: int): double { return -value; }
function boxed(): Object { return 17; }
function letter(): char { return identity<char>(c'λ'); }
function empty(): string | null { return null; }
function truth(): boolean { return true; }

function main(): void {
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
