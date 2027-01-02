/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

@interface MyAnno {
    a : int
    b : float
    c : boolean
}

@interface Anno {
    a: ValueArray<boolean>
    b: ValueArray<int>
    c: string
}

@Anno({a: [true & false, false ^ true, true | false], b: [1 + 1 + 1 ^ 11, 48 ? 10 : 20], c: "a" + "b"})
@MyAnno({a = 1 + -1, b = 1554 ^ 10, c = 12 >= 10})
function foo() {}

@MyAnno({a = 10 as int, b = 1.0f as float, c = (123 as int) > (10 as int)})
function foo1() {}

function main() {
    arktest.assertTrue(true)
}
