/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

let global_f1: Function = (): int => 11
let global_f2: Function;
global_f2 = global_f1;
let global_f3: Function;
global_f3 = (): int => 13

function main(): void {
    arktest.assertEQ(global_f1.unsafeCall(), 11)
    arktest.assertEQ(global_f2.unsafeCall(), 11)
    arktest.assertEQ(global_f3.unsafeCall(), 13)

    let f1: Function = (): int => 17
    arktest.assertEQ(f1.unsafeCall(), 17)

    let f2: Function;
    f2 = f1;
    arktest.assertEQ(f2.unsafeCall(), 17)

    let f3: Function;
    f3 = (): int => 19
    arktest.assertEQ(f3.unsafeCall(), 19)
}
