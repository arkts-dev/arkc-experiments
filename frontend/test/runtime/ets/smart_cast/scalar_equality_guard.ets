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

function flag(x: Any): boolean {
    if (x === true) { return x; }
    return false;
}

function large(x: Any): bigint {
    const one = 1n == x;
    if (one) { return x; }
    return 0n;
}

function saved<T extends long | float>(x: T, y: string | double | undefined): double {
    const equal = x === y;
    if (equal) { return y; }
    return -1.0;
}

function main() {
    arktest.assertEQ(saved<long>(1, 1.0), 1.0);
    arktest.assertEQ(saved<float>(1.0f, 1.0), 1.0);
    arktest.assertEQ(saved<long>(1, "1"), -1.0);
    arktest.assertEQ(saved<float>(1.0f, undefined), -1.0);
    arktest.assertTrue(flag(true));
    arktest.assertFalse(flag(1));
    arktest.assertEQ(large(1n), 1n);
    arktest.assertEQ(large(1), 0n);
}
