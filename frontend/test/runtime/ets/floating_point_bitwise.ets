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

enum Flag { One = 1 }

function mask(x: double, y: int): long {
    // @SuppressWarnings("floating-point-bitwise")
    return x & y;
}
function shift(x: int, y: double): int {
    // @SuppressWarnings("floating-point-bitwise")
    return x << y;
}
function complement(x: float): int {
    // @SuppressWarnings("floating-point-bitwise")
    return ~x;
}
function checkEnumOperands(x: double): void {
    // @SuppressWarnings("floating-point-bitwise")
    const masked: Any = Flag.One | x;
    // @SuppressWarnings("floating-point-bitwise")
    const shifted: Any = x << Flag.One;
    arktest.assertTrue(masked instanceof Long);
    arktest.assertTrue(shifted instanceof Long);
    arktest.assertEQ(masked, 5);
    arktest.assertEQ(shifted, 8);
}
function main(): void {
    // @SuppressWarnings("floating-point-bitwise")
    arktest.assertEQ(mask(5.5, 3), 5.5 & 3);
    // @SuppressWarnings("floating-point-bitwise")
    arktest.assertEQ(shift(1, 34.5), 1 << 34.5);
    // @SuppressWarnings("floating-point-bitwise")
    arktest.assertEQ(complement(5.5f), ~5.5f);
    arktest.assertEQ(mask(Double.POSITIVE_INFINITY, 3), 3);
    arktest.assertEQ(mask(Double.NaN, 3), 0);
    arktest.assertEQ(shift(1, 34.5), 4);
    arktest.assertEQ(complement(5.5f), -6);
    checkEnumOperands(4.5);
}
