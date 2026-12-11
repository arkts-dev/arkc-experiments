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

function equal(left: Any, right: Any): boolean { return left == right; }
function strict(left: Any, right: Any): boolean { return left === right; }

function main(): void {
    const low: long = 9007199254740992;
    const high: long = 9007199254740993;
    const middle: double = 9007199254740992.0;

    arktest.assertTrue(equal(low, middle));
    arktest.assertTrue(equal(middle, low));
    arktest.assertFalse(equal(high, middle));
    arktest.assertFalse(equal(middle, high));
    arktest.assertFalse(equal(low, high));
    arktest.assertTrue(strict(low, middle));
    arktest.assertFalse(strict(high, middle));
    arktest.assertTrue(equal(-9223372036854775808, -9223372036854775808.0));
    arktest.assertFalse(equal(9223372036854775807, 9223372036854775808.0));
    arktest.assertFalse(equal(1, 1.5));
    arktest.assertFalse(equal(1, Double.NaN));
}
