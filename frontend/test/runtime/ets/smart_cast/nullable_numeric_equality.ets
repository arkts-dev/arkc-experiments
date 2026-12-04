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

type Candidate = string | double | undefined;

function strict<T extends long | float | null>(x: T, y: Candidate): double {
    if (x === y) { return y; }
    return -1.0;
}

function loose<T extends long | float | null>(x: T, y: Candidate): double | undefined {
    if (x == y) { return y; }
    return -1.0;
}

function main() {
    arktest.assertEQ(strict<null>(null, undefined), -1.0);
    arktest.assertTrue(loose<null>(null, undefined) === undefined);
    arktest.assertEQ(strict<float>(7.0f, 7.0), 7.0);
    arktest.assertEQ(loose<long>(7, 7.0), 7.0);
}
