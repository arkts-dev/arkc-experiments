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

interface Self<T> { compare(value: T): int; }
class Item implements Self<Item> { compare(value: Item): int { return 1; } }
interface Input<T> {
    read<U extends Self<U>, V extends U = U>(value: T, item: V): V;
}
interface Specialized extends Input<int> {
    read<X extends Self<X>, Y extends X = X>(value: int, item: Y): Y { return item; }
}
class Plain implements Specialized {}
class Reader implements Specialized {
    read<A extends Self<A>, B extends A = A>(value: int, item: B): B { return item; }
}
function generic(value: Input<int>, item: Item): Item { return value.read<Item>(1, item); }
function specialized(value: Specialized, item: Item): Item { return value.read<Item>(1, item); }

class A {}
class B extends A {}
class C extends B {}
interface ValueInput<T extends A> { read(value: T): A; }
interface ValueSpecialized extends ValueInput<B> { read(value: B): B { return new B(); } }
class ValueReader implements ValueSpecialized { read(value: B): C { return new C(); } }
function covariant(value: ValueInput<B>): A { return value.read(new B()); }
namespace Bound {
    export interface Self<R, T> {
        value(): R;
        compare(other: T): int;
    }
    export class Item implements Self<string, Item> {
        value(): string { return "item"; }
        compare(other: Item): int { return 1; }
    }
    export interface Input<T, R> {
        read<U extends Self<R, U>, V extends U = U>(value: T, item: V): V;
    }
    export interface Specialized<R> extends Input<int, R> {
        read<X extends Self<R, X>, Y extends X = X>(value: int, item: Y): Y { return item; }
    }
    export class Plain implements Specialized<string> {}
    export class Parent<R> {
        read<X extends Self<R, X>, Y extends X = X>(value: int, item: Y): Y { return item; }
    }
    export class Reader extends Parent<string> implements Specialized<string> {}
}
function bound(value: Bound.Input<int, string>, item: Bound.Item): Bound.Item {
    return value.read<Bound.Item>(1, item);
}
namespace Binding {
    export class A {}
    export class B extends A {}
    export interface Input<T> { read(value: T): int; }
    export interface Specialized<T extends A> extends Input<T> { read(value: T): int; }
    export class Parent<T extends A> implements Specialized<T> {
        read(value: T): int { return 11; }
        read(value: B): int { return 22; }
    }
    export class Applied extends Parent<B> {}
    export function input(value: Input<B>): int { return value.read(new B()); }
    export function specialized(value: Specialized<B>): int { return value.read(new B()); }
}
function main() {
    const item = new Item();
    arktest.assertTrue(generic(new Plain(), item) === item);
    arktest.assertTrue(specialized(new Plain(), item) === item);
    arktest.assertTrue(generic(new Reader(), item) === item);
    arktest.assertTrue(specialized(new Reader(), item) === item);
    arktest.assertTrue(covariant(new ValueReader()) instanceof C);
    const boundItem = new Bound.Item();
    arktest.assertTrue(bound(new Bound.Plain(), boundItem) === boundItem);
    arktest.assertTrue(bound(new Bound.Reader(), boundItem) === boundItem);
    // Specializing Parent's T does not reselect its implementation binding.
    arktest.assertEQ(Binding.input(new Binding.Applied()), 11);
    arktest.assertEQ(Binding.specialized(new Binding.Applied()), 11);
}
