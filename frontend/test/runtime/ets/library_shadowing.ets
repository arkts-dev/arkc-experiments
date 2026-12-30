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

module library_shadowing;

import * as Core from std.core

class String { value: int = 17 }
class Object { value: int = 18 }
class Int { value: int = 19 }
class Double { value: int = 20 }
class BigInt { value: int = 21 }
class Array<T> { value: int = 22 }
class ReadonlyArray<T> { value: int = 23 }
class Enum {}
class Error {}
class IllegalArgumentError {}

enum Kind { Number = 1, Boolean = 2 }

class Names {
    String: String = new String()
    Int(): Int { return new Int() }
}

function identity<Int>(x: Int): Int { return x }

function local(Object: Object): int {
    const String: int = 24
    return Object.value + String
}

function main() {
    const standard: Core.String = "library"
    const integer: std.core.Int = 7
    const values: readonly int[] = new int[2](integer)
    const item: Core.Enum = Kind.Number
    const names = new Names()
    arktest.assertEQ(names.String.value, 17)
    arktest.assertEQ(names.Int().value, 19)
    arktest.assertEQ(local(new Object()), 42)
    arktest.assertEQ(identity<Core.String>(standard), "library")
    arktest.assertEQ(new Double().value, 20)
    arktest.assertEQ(new BigInt().value, 21)
    arktest.assertEQ(new Array<int>().value, 22)
    arktest.assertEQ(new ReadonlyArray<int>().value, 23)
    arktest.assertEQ(values[1], 7)
    arktest.assertEQ(item.name, "Number")
}
