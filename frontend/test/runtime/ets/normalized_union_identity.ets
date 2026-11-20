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

class Base { value: int = 1; }
class Derived extends Base {}
class Cell<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function normalize(value: Cell<Base | Derived>): Cell<Base> { return value; }
function widen<T extends Int>(value: T | Int): Long { return value; }
function main(): void {
    arktest.assertEQ(widen<Int>(7), Int.toLong(7));
    let original = new Cell<Base | Derived>(new Derived());
    let normalized = normalize(original);
    arktest.assertEQ(normalized.value.value, 1);
    normalized.value = new Base();
    arktest.assertEQ(original.value.value, 1);
}
