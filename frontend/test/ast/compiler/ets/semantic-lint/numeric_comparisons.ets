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

function compare(i: int, n: long, f: float, d: double, s: short): void {
    const a = /* @@ equal */i == f;
    const b = /* @@ strict */f === i;
    const c = /* @@ unequal */n != f;
    const e = /* @@ order */d >= n;
    const g = /* @@ other */n < d;
    const h = /* @@ reverse */f <= i;
    const j = /* @@ strictNe */i !== f;
    const k = /* @@ greater */n > f;
    const folded = 1 < 2.0f;
    const exactFloatLiteral = f >= 16777218;
    const exactDoubleLiteral = 9007199254740994 < d;
    const inexactFloatLiteral = /* @@ inexactFloat */16777217 == f;
    const inexactDoubleLiteral = /* @@ inexactDouble */d < 9007199254740993;
    const foldedInexact = /* @@ foldedInexact */9007199254740993 > 9007199254740992.0;
    const exact = i == d;
    const orderExact = i < d;
    const exactReverse = d === i;
    const same = f > d;
    const integers = i != n;
    const small = s < f;
    // @SuppressWarnings("mixed-numeric-comparison")
    const suppressed = n < d;
}

/* @@@ equal Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ strict Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ unequal Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ order Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ other Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ reverse Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ strictNe Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ greater Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ inexactFloat Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ inexactDouble Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
/* @@@ foldedInexact Warning Warning W1009975: The floating-point type in this comparison cannot represent every value of the integer type. */
