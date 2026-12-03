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

class Holder {
    value: int;
    constructor(value: int) { this.value = value; }
}

function first(): int { return 1; }
function second(): int { return 2; }
function defaultValue(value: int = 4): int { return value; }

function main(): void {
    let holder = new Holder(0);
    arktest.assertEQ((holder = new Holder(3)).value, 3);
    arktest.assertEQ(holder.value, 3);

    let items = new FixedArray<int | undefined>(1);
    const replacement = new FixedArray<int | undefined>(1);
    replacement[0] = 5;
    arktest.assertEQ((items = replacement)[0], 5);
    arktest.assertEQ(items[0], 5);

    let callback: () => int = first;
    arktest.assertEQ((callback = second)(), 2);
    arktest.assertEQ(callback(), 2);

    let left = 0;
    let right = 0;
    arktest.assertEQ(left = right = 7, 7);
    arktest.assertEQ(left, 7);
    arktest.assertEQ(right, 7);
    arktest.assertEQ(defaultValue(), 4);
}
