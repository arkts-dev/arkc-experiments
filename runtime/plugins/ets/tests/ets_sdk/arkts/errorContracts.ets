/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { collections } from "@arkts.collections";
import { Decimal, DecimalConfig } from "@arkts.math.Decimal";

function checkError(action: () => void, code: int, message: string): void {
    arktest.expectThrow(action, (e: Throwable) => {
        if (!(e instanceof Error)) {
            return false;
        }
        arktest.assertEQ(e.name, "BusinessError");
        arktest.assertEQ(e.code, code);
        arktest.assertEQ(e.message, message);
        return true;
    });
}

function main(): void {
    let bits = new collections.BitVector(0);
    bits.push(1);
    arktest.assertEQ(bits[0], 1);
    checkError(() => { bits.flipBitByIndex(1); }, 10200001,
        'The value of "index" is out of range. It must be >= 0 && <= 0. Received value is: 1');
    checkError(() => { bits.resize(-1); }, 10200001,
        'The value of "length" is out of range. It must be >= 0. Received value is: -1');

    arktest.assertEQ(new Decimal("1.2").add("0.3").valueOf(), "1.5");
    checkError(() => { new Decimal("1.5").toFraction(0); }, 401,
        'The type of "Ctor(maxD)" must be Integer. Received value is: 0');
    checkError(() => { new Decimal(1).clamp(2, 1); }, 10200001,
        "The value of min is out of range. It must be <= 1. Received value is: 2");
    checkError(() => { Decimal.set({crypto: true} as DecimalConfig); }, 10200061, "Crypto unavailable");
    Decimal.set({precision: 100000} as DecimalConfig);
    try {
        checkError(() => { new Decimal(-1).acos(); }, 10200060,
            'Precision limit exceeded, "sd" must be <= PI_PRECISION');
    } finally {
        Decimal.set({defaults: true} as DecimalConfig);
    }
}
