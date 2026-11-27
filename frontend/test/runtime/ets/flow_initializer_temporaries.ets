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

let values: int[] | undefined = [7, 9];
const first = values?.[0];
let absent: int[] | undefined = undefined;
const missing = absent?.[0];

let stored: int = 0;
get total(): int { return stored; }
set total(value: int) { stored = value; }

namespace Accessor {
    let stored: int = 0;
    get total(): int { return stored; }
    set total(value: int) { stored = value; }
    export function increment(): void { total = total + 1; }
    export function current(): int { return total; }
}

function main(): void {
    arktest.assertEQ(first, 7);
    arktest.assertEQ(missing, undefined);
    for (let index = 0; index < 3; index++) {
        total = index;
        Accessor.increment();
    }
    arktest.assertEQ(total, 2);
    arktest.assertEQ(Accessor.current(), 3);
}
