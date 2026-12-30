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

interface Mark {}
interface Kind {}
class Token implements Mark {}
class Special extends Token implements Kind {}
class Base { read(v: Token): int { return 1; } }
class Parent extends Base { override read(v: Object): int { return 2; } }
interface Entry<T extends Mark> { read(v: T): int }
class Child extends Parent implements Entry<Special> {
    override read(v: Kind): int { return 3; }
}
function throughEntry(x: Entry<Special>): int { return x.read(new Special()); }
function throughBase(x: Base): int { return x.read(new Special()); }
function main() {
    let x = new Child();
    arktest.assertEQ(x.read(new Special()), 3);
    arktest.assertEQ(throughBase(x), 2);
    arktest.assertEQ(throughEntry(x), 2);
}

/* @@? 21:42 Error Semantic error ESE0136: Method 'read(v: Object): Int' in 'Parent' does not override any method. */
/* @@? 23:54 Error Semantic error ESE0190: 'Child' must implement abstract method 'read(v: Special): Int' from 'Entry'. */
/* @@? 24:18 Error Semantic error ESE0136: Method 'read(v: Kind): Int' in 'Child' does not override any method. */
