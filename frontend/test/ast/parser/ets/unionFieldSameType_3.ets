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

class A {
    fld: (p: string) => number = (p: string): number => p.length + 1
}
class B {
    fld: (p: string) => number = (p: string): number => p.length + 10
}
let u1: A|B = new A
let u2: A|B = new B

function main() {
    arktest.assertEQ(u1.fld('abc'), 4.0)
    arktest.assertEQ(u2.fld('abc'), 13.0)
}
/* @@? 26:22 Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@? 27:22 Warning Warning W73227: Narrow the union receiver before accessing this property. */
