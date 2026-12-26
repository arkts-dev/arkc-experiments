/**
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

module if_arm_declaration

let calls = 0

function next(): int {
    return ++calls
}

function check(take: boolean): void {
    if (take) let value = next()
    value = 42
    const read = (): int => value
    arktest.assertEQ(read(), 42)
}

function main(): void {
    if (true) let a: int = 1
    arktest.assertEQ(a, 1)
    if (false) let b = next()
    b = 2
    arktest.assertEQ(b, 2)
    check(false)
    arktest.assertEQ(calls, 0)
    check(true)
    arktest.assertEQ(calls, 1)
}
