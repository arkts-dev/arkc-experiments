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

module typed_bigint_and_string_operators

function multiply(x: bigint, y: bigint): bigint { return (x + y) * y; }
function integral(x: bigint, y: long): boolean { return x > y; }
function floating(x: bigint, y: double): boolean { return x <= y; }
function lexical(x: string, y: string): boolean { return x < y; }

function main(): void {
    arktest.assertTrue(multiply(9007199254740992n, 2n) == 18014398509481988n);
    arktest.assertTrue(integral(9007199254740993n, 9007199254740992));
    arktest.assertFalse(integral(9007199254740993n, 9007199254740993));
    arktest.assertTrue(floating(9007199254740993n, 9007199254740992.0));
    arktest.assertFalse(floating(9007199254740993n, Double.NaN));
    arktest.assertTrue(lexical("alpha", "zulu"));
    arktest.assertFalse(lexical("alpha", "alpha"));
    arktest.assertFalse(lexical("zulu", "alpha"));
}
