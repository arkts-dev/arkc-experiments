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

/*---
desc: Module bindings shadow names from the standard scope.
---*/

let String = true
function Record(): int { return 42 }
interface Object {}
class Impl implements Object {}
let Array = 6666

function main(): void {
    arktest.assertTrue(String)
    arktest.assertEQ(Record(), 42)
    let local: object = new Impl()
    arktest.assertTrue(local instanceof Object)
    arktest.assertFalse(new object() instanceof Object)
    arktest.assertEQ(Array, 6666)
    let values: int[] = [1, 2]
    arktest.assertEQ(values.length, 2)
}
