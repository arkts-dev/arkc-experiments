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

function main() {
    let suite = new arktest.ArkTestsuite("Array.of")
    suite.addTest("Array.of Number", testArrayOfNumber)
    suite.addTest("Array.of StringOneValue", testArrayOfStringOneValue)
    suite.addTest("Array.of StringManyValues", testArrayOfStringManyValues)
    suite.addTest("Array.of NumberWithInt", testArrayOfNumberWithInt);
    return suite.run()
}

function testArrayOfNumber() {
    let arr = Array.of<number>(1.0, 2.0, 3.0, 4.0)
    for (let i: int = 0; i < arr.length; i++) {
        arktest.assertEQ(arr[i], (i + 1).toDouble())
    }
}

function testArrayOfStringOneValue() {
    let arr = Array.of<string>("abcd")
    arktest.assertEQ(arr[0], "abcd")
}

function testArrayOfStringManyValues() {
    let arr = Array.of<string>("abcd", "ef", "123")
    arktest.assertEQ(arr[0], "abcd")
    arktest.assertEQ(arr[1], "ef")
    arktest.assertEQ(arr[2], "123")
}

function testArrayOfNumberWithInt() {
    const single = Array.of<int>(3)
    arktest.assertEQ(single.length, 1)
    arktest.assertEQ(single[0], 3)
    let arr = Array.of<number>(1, 2, 3)
    for (let i: int = 0; i < arr.length; i++) {
        arktest.assertEQ(arr[i], (i + 1).toDouble())
    }
}

