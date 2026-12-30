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

enum Weight: double { One = 1.0 }

function shift(x: float, y: int): int { return /* @@ shift */x << y; }
function mask(x: int): long { return /* @@ mask */x & 1.0; }
function invert(x: double): long { return /* @@ invert */~x; }
function enumMask(value: Weight): long { return /* @@ enumMask */1 & value; }
function enumInvert(value: Weight): long { return /* @@ enumInvert */~value; }
function compound(x: double, y: double): double {
    /* @@ compound */x &= y;
    return x;
}
function folded(): long { return /* @@ folded */~(5.5); }
function foldedShift(): int { return /* @@ foldedShift */1 << 2.5; }
function ordinary(x: float, y: float): float { return x * y + x / y; }
function explicit(x: float): int { return x.toInt() & 1; }
function suppressed(x: float): int {
    // @SuppressWarnings("floating-point-bitwise")
    return x & 1;
}

/* @@@ shift Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ mask Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ invert Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ enumMask Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ enumInvert Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ compound Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ folded Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
/* @@@ foldedShift Warning Warning W480355: This bitwise operation converts a floating-point operand to an integer. Convert the operand explicitly. */
