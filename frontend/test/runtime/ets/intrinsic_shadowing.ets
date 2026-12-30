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

module intrinsic_shadowing;

class FixedArray<T> {
    item: T
    constructor(x: T) { this.item = x }
}
type ValueArray<T> = FixedArray<T>
type NonNullable<T> = FixedArray<T>
type Awaited<T> = ValueArray<T>
class Any { n: int = 42 }
class ReturnType extends Any {}

enum Answer { Yes, No }

class Fields {
    Any: Any = new Any()
    FixedArray: int = 1
    ValueArray: int = 2
    Awaited(): int { return 3 }
    ReturnType(): int { return 4 }
    NonNullable(): int { return 5 }
}

function first<FixedArray>(x: FixedArray): FixedArray { return x }
function choose<Any, Awaited = Any>(x: Awaited): Awaited { return x }
function id<NonNullable, ValueArray, ReturnType>(a: NonNullable, b: ValueArray, c: ReturnType): ReturnType {
    return c
}

function main() {
    const box: Awaited<Any> = new FixedArray<Any>(new ReturnType())
    const alias: NonNullable<Any> = box
    arktest.assertEQ(alias.item.n, 42)
    arktest.assertEQ(first<string>("value"), "value")
    arktest.assertEQ(choose<string>("item"), "item")
    arktest.assertEQ(id<int, Any, string>(1, new Any(), "kept"), "kept")
    const fields = new Fields()
    arktest.assertEQ(fields.Any.n, 42)
    arktest.assertEQ(fields.FixedArray + fields.ValueArray + fields.Awaited() +
                     fields.ReturnType() + fields.NonNullable(), 15)
    const values = Answer.values()
    arktest.assertEQ(values.length, 2)
    arktest.assertTrue(values[1] === Answer.No)
}
