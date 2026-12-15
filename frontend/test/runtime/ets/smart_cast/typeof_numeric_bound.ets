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

class Custom extends Integral {
    toByte(): byte { return 0; }
    toShort(): short { return 0; }
    toInt(): int { return 0; }
    toLong(): long { return 0; }
    toFloat(): float { return 0.0f; }
    toDouble(): double { return 0.0; }
}

function value<T extends Numeric>(x: T): int {
    if (typeof x === "int") { return x; }
    return -1;
}

function truth<T extends Integral | undefined>(x: NonNullable<T>): boolean {
    return x ? true : false;
}

function main() {
    const custom = new Custom();
    arktest.assertEQ(value<Numeric>(0), 0);
    arktest.assertEQ(value<Numeric>(custom), -1);
    arktest.assertFalse(truth<Integral | undefined>(0));
    arktest.assertTrue(truth<Integral | undefined>(custom));
}
