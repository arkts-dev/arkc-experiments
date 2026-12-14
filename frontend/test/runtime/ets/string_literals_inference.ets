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

function foo(x: string) {
    x = "c"
    return x
}

function id<T>(v: Object): T {
    return v as T
}

function getColor(colors: Array<string|number>, id: int) {
    return colors[id]
}

function f1(a: string): string {
    return a
}

function f2(a: string): string {
    return a
}

function f3(a: string) {
    return a + "cc"
}

function f4(a: string): string {
    return a
}

class A {
    p: string = "bb"
}

function test_inference_from_return() {
    let arr = Array.create<string|number>(3, 0);
    arr[0] = "default"
    arr[1] = 42
    arr[2] = "invisible"
    let s = getColor(arr, 0)
    arktest.assertEQ(s, "default")
    const color: string | number = s
    arktest.assertEQ(color, "default")
    let label: string | number = s
    label = "dd"
    arktest.assertEQ(label, "dd")
}

function test_inference_from_conditional(cond: boolean) {
    let x1 = cond ? "aa" : "bb"  // type of x1 is string
    arktest.assertEQ(x1, "aa")
    x1 = "abc"
    arktest.assertEQ(x1, "abc")
    let x2: string = cond ? "yes" : "no"
    arktest.assertEQ(x2, "yes")
    let x3 = cond ? "one" : new A  // type of x3 is string|A
    arktest.assertEQ(x3, "one")
    x3 = "bb"
    arktest.assertEQ(x3, "bb")

    const x4 = cond ? "aa" : "bb"
    let y4 = f2(x4)
    let z4 = f2(y4)
    arktest.assertEQ(z4, "aa")

    let x5 = ((p: boolean) => p ? "bb" : "aa")(cond)  // type of x5 is string
    arktest.assertEQ(x5, "bb")
    x5 = "xyz"
    arktest.assertEQ(x5, "xyz")
}

function main() {
    const x1 = "xyz"
    let y1 = f1(x1)
    arktest.assertEQ(y1, "xyz")

    let s = id<string>("b")
    arktest.assertEQ(s, "b")
    arktest.assertNE(s, "a")
    arktest.assertEQ(foo(s), "c")
    let y = s
    arktest.assertEQ(y, "b")
    arktest.assertEQ(f4(s), "b")

    test_inference_from_conditional(true)
    test_inference_from_return()

    arktest.assertEQ(f3("aa"), "aacc")

    let a = new A
    let x2 = a.p
    arktest.assertEQ(f2(x2), "bb")
    let z = x2
    arktest.assertEQ(f2(z), "bb")

    let x3: string[] = ["aa", "bb", "aa"]
    let y3 = f2(x3[0])
    arktest.assertEQ(y3, "aa")
    arktest.assertEQ(x3[1], "bb")

    let x4 = ["aa", "bb", "aa", 43]  // type of x4 is (string|int)[]
    x4[0] = "cc"
    arktest.assertEQ(x4[0], "cc")
    arktest.assertEQ(x4[1], "bb")
    x4[2] = 55
    x4[3] = "xyz"
    arktest.assertEQ(x4[2], 55)
    arktest.assertEQ(x4[3], "xyz")
}
