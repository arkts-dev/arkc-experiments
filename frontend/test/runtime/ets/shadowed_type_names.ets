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

module shadowed_type_names

class string<T> {
    int: T
    constructor(int: T) { this.int = int }
}

class void {
    value: int = 41
}

class never extends void {}
class object extends never {}

class Properties {
    string: string<int> = new string<int>(42)
    int: int = 1
    boolean(): boolean { return true }
}

function pass<number>(number: number): number { return number }
function choose<bigint>(value: bigint): bigint { return value }

function apply<void>(input: void): void {
    const identity = (): void => input
    return identity()
}

function main() {
    const properties = new Properties()
    arktest.assertTrue(properties.boolean())
    arktest.assertEQ(properties.string.int, 42)
    const create = (): void => new object()
    const value: never = new never()
    arktest.assertEQ(create().value + properties.int, 42)
    arktest.assertEQ(value.value, 41)
    arktest.assertEQ(apply(value).value, 41)
    const int = pass("value")
    const char = choose(int)
    arktest.assertEQ(char, "value")
    const objects = new object[1](new object())
    arktest.assertEQ(objects[0].value, 41)
}
