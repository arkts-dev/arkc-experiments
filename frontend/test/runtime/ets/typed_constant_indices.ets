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

module typed_constant_indices

type Named = [string, int];
type Counted = [int, int, string];

function count(x: Named | Counted): int {
    const n: int = 4;
    return x[n / 2 - 1];
}

function select(flag: boolean): int {
    const yes = 1 < 2;
    switch (flag) {
        case yes: return 1;
        case !yes: return 2;
    }
}

function main(): void {
    arktest.assertEQ(select(true), 1);
    arktest.assertEQ(select(false), 2);

    let a: Named = ["hi", 4];
    let b: Counted = [1, 7, "ok"];
    arktest.assertEQ(count(a), 4);
    arktest.assertEQ(count(b), 7);

    const k = 1 - 1;
    a[k + 1] = 9;
    arktest.assertEQ(a[k], "hi");
    arktest.assertEQ(a[k + 1], 9);
}
