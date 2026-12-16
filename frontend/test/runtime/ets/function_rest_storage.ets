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

import { Function1, Function2 } from "arkruntime";

function write(...xs: FixedArray<Object>): int {
    xs[0] = new Object();
    return xs.length;
}
function call(f: (...xs: FixedArray<string>) => int, input: FixedArray<string>): void {
    arktest.assertEQ(f(...input), 1);
    arktest.assertEQ(f("a", "b"), 2);
    arktest.assertTrue((f as Object) instanceof Function1);
}
function packed(head: int, ...xs: ValueArray<int>): int {
    return head + xs[0] + xs.length;
}
function sum(f: (head: int, ...xs: ValueArray<int>) => int): void {
    arktest.assertTrue((f as Object) instanceof Function2);
    arktest.assertEQ(f(1, 2, 3), 5);
    const xs: ValueArray<int> = [2, 3];
    arktest.assertEQ(f(1, ...xs), 5);
    arktest.assertEQ(f.unsafeCall(1, 2, 3), 5);
}
function resize(f: (...xs: string[]) => int): void {
    const xs = ["a"];
    arktest.assertEQ(f(...xs), 2);
    arktest.assertEQ(xs.length, 1);
}
class A {}
class B extends A { id: int = 17; }
function collect<T extends FixedArray<A>>(...xs: T): T { return xs; }

function forward<U extends FixedArray<A>, T extends U>(...xs: T): T { return xs; }

function inferred<T>(fn: (...xs: FixedArray<T>) => int): (...xs: FixedArray<T>) => int { return fn; }
function size(...items: string[]): int { return items.length; }

function main(): void {
    arktest.assertEQ(inferred(size)("a", "b"), 2);
    const input: FixedArray<string> = ["original"];
    call(write, input);
    arktest.assertEQ(input[0], "original");
    sum(packed);
    resize((...xs: Object[]) => { xs.push(new Object()); return xs.length; });
    const first: B = collect<FixedArray<B>>(new B())[0];
    arktest.assertEQ(first.id, 17);
    const specialized = collect<FixedArray<B>>;
    arktest.assertEQ(specialized(new B())[0].id, 17);
    const next: B = forward<FixedArray<A>, FixedArray<B>>(new B())[0];
    arktest.assertEQ(next.id, 17);
    arktest.assertEQ(reduce([1, 2], (acc: int, n: int) => acc + n, 0), 3);
}
