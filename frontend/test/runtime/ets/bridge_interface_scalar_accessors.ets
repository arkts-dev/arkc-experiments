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

interface Input<T> { read(value: T): int; }
interface Specialized extends Input<int> {
    read(value: int): int { return 11; }
}
class Reader implements Specialized { read(value: Object): int { return 22; } }
class PrimitiveReader implements Specialized { read(value: int): int { return 33; } }
class Parent<T> { read(value: T): int { return 77; } }
class InheritedReader extends Parent<Object> implements Specialized {}
function generic(value: Input<int>): int { return value.read(1); }
function specialized(value: Specialized): int { return value.read(1); }

let observed: int = 0;
interface Property<T> {
    get item(): T;
    set item(value: T);
}
interface IntProperty extends Property<int> {
    get item(): int;
    set item(value: int);
}
class Store implements IntProperty {
    get item(): int { return 44; }
    set item(value: Object) { observed = value as int; }
}
function property(value: Property<int>): void {
    arktest.assertEQ(value.item, 44);
    value.item = 55;
    arktest.assertEQ(observed, 55);
}
function intProperty(value: IntProperty): void {
    arktest.assertEQ(value.item, 44);
    value.item = 66;
    arktest.assertEQ(observed, 66);
}
function main() {
    arktest.assertEQ(generic(new InheritedReader()), 77);
    arktest.assertEQ(specialized(new InheritedReader()), 77);
    arktest.assertEQ(generic(new Reader()), 22);
    arktest.assertEQ(specialized(new Reader()), 22);
    arktest.assertEQ(generic(new PrimitiveReader()), 33);
    arktest.assertEQ(specialized(new PrimitiveReader()), 33);
    property(new Store());
    intProperty(new Store());
}
