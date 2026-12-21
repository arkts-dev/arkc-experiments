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

module typed_numeric_operations

function blend(x: int, y: double): double { return x * y + x; }
function shift(x: long, by: int): long { return x >>> by; }
function addToShort(x: short, y: byte): short { x += y; return x; }
function widen(x: double): double { return x; }
function call(x: short): double { return widen(x); }
function generic<T extends long>(x: T, by: int): long { return x >>> by; }

function main(): void {
    arktest.assertEQ(blend(4, 0.125), 4.5);
    arktest.assertEQ(shift(9007199254740994, 1), 4503599627370497);
    arktest.assertEQ(generic<long>(9007199254740994, 1), 4503599627370497);
    const wrapped: short = -32768;
    arktest.assertEQ(addToShort(32767, 1), wrapped);
    arktest.assertEQ(call(-36), -36.0);
}
