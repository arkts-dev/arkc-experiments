/**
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

function main() {

    let numInt: int = 1
    let strInt = "intStr"
    let numShort: short = 2
    let strShort = "shortStr"
    let numLong: long = 3
    let strLong = "longStr"
    let numFloat: float = 4.0f
    let strFloat = "floatStr"
    let numDouble: double = 5.0
    let strDouble = "doubleStr"
    let num = 1
    let str = "str"

    console.group(num, str)
    console.groupEnd()
    console.group(str)
    console.groupEnd()
    console.group('count %d')
    console.groupEnd()
    console.group()
    console.groupEnd()
    console.group(num, str, "sdsf")
    console.groupEnd()
    console.group(numInt, strInt)
    console.groupEnd()
    console.group(numShort, strShort)
    console.groupEnd()
    console.group(numLong, strLong)
    console.groupEnd()
    console.group(numFloat, strFloat)
    console.groupEnd()
    console.group(numDouble, strDouble)
    console.groupEnd()
}
