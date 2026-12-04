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

type Candidate = string | undefined | double;

function loose<T extends long | float>(x: T, y: Candidate): double {
    if (x == y) { return y; }
    return -1.0;
}

function strict<T extends long | float>(x: T, y: Candidate): double {
    if (x === y) { return y; }
    return -1.0;
}

function reversedLoose<T extends long | float>(x: T, y: Candidate): double {
    if (y == x) { return y; }
    return -1.0;
}

function reversedStrict<T extends long | float>(x: T, y: Candidate): double {
    if (y === x) { return y; }
    return -1.0;
}

class Other {}
type Present<T> = NonNullable<T>;

function afterExclusion<T extends long | float | null>(x: Present<T>, y: Candidate | Other): double {
    if (!(y instanceof Other) && x === y) { return y; }
    return -1.0;
}

function main() {
    arktest.assertEQ(loose<long>(7, 7.0), 7.0);
    arktest.assertEQ(strict<float>(7.0f, 7.0), 7.0);
    arktest.assertEQ(reversedLoose<float>(7.0f, 7.0), 7.0);
    arktest.assertEQ(reversedStrict<long>(7, 7.0), 7.0);
    arktest.assertEQ(strict<long>(7, 8.0), -1.0);
    arktest.assertEQ(loose<long>(7, "7"), -1.0);
    arktest.assertEQ(reversedStrict<float>(7.0f, undefined), -1.0);
    arktest.assertEQ(afterExclusion<long>(7, 7.0), 7.0);
    arktest.assertEQ(afterExclusion<long>(7, new Other()), -1.0);
}
