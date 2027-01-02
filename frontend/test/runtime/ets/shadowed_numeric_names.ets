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

module shadowed_numeric_names

import * as Core from std.core

class int {
    value: Core.Int = 42
}

type double = int
type boolean = int
type number = int
enum Choice { first, second }
enum Tiny { first = 5 as byte, second }
enum Tag: short { short = 2, next }
enum Label { text = "text" }

function main() {
    const x: double = new int()
    const y: boolean = x
    const z: number = y
    arktest.assertEQ(z.value, 42)
    arktest.assertEQ(Choice.second.valueOf(), 1)
    arktest.assertEQ(Tiny.second.valueOf(), 6)
    arktest.assertEQ(Tag.next.valueOf(), 3)
    arktest.assertEQ(Label.text.valueOf(), "text")
    const a = new int[1](new int())
    arktest.assertEQ(a[0].value, 42)
    let evaluations = 0
    const discard = (): void => { ++evaluations }
    discard()
    arktest.assertEQ(evaluations, 1)
}
