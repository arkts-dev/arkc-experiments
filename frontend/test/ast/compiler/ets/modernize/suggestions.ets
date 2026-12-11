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

class First { read(): int { return 1; } }
class Second { read(): int { return 2; } }

function useUnion(value: First | Second): int {
    return /* @@ union */value.read();
}

function useTruthiness(value: string, explicit: Boolean): int {
    if (explicit) {
        return 0;
    }
    if (/* @@ truthiness */value) {
        return 1;
    }
    // @SuppressWarnings("implicit-truthiness")
    return value ? 2 : 3;
}

function useNumericPrecision(value: long, other: double): double {
    const safe = (1 as long) + other;
    return /* @@ precision */value + safe;
}

function compareWithPromotion(value: int, other: float): boolean {
    return /* @@ order */value < other;
}

/* @@@ union Warning Warning W6529: This method call dispatches across a union. Narrow the receiver before calling the method. */
/* @@@ truthiness Warning Warning W65467: This condition uses implicit truthiness. Write an explicit Boolean test. */
/* @@@ precision Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ order Warning Warning W696598: Implicit conversion to 'float' can lose precision. Use an explicit conversion if rounding is intended. */
