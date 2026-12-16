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

type None = () => int;
type One = (x: int) => int;
type Open = (...xs: FixedArray<int>) => int;
type Pair = (...xs: [int, int]) => int;
type Shifted = (x: int, ...xs: [int]) => int;
type Empty = (...xs: []) => int;
class A {}
class B extends A {}

function collect<T extends FixedArray<A>>(...xs: T): T { return xs; }
function apply<T>(fn: (value: T) => int, x: T): int { return fn(x); }
function check(none: None, one: One, pair: Pair, either: None | One): void {
    const a: One = none;
    const b: One = () => 1;
    const c: Open = one;
    const d: Shifted = pair;
    const e: Empty = none;
    const f: (x: int, y: int) => int = pair;
    const g: (x?: int) => int = (x: int | undefined) => 0;
    apply(none, 1);
    either(1);
    collect<FixedArray<B>>(new A());
}

/* @@? 28:20 Error Semantic error ESE0318: Type '(() => Int)' cannot be assigned to type '((p1: Int) => Int)' */
/* @@? 30:21 Error Semantic error ESE0318: Type '((p1: Int) => Int)' cannot be assigned to type '((...p1: FixedArray<Int>) => Int)' */
/* @@? 31:24 Error Semantic error ESE0318: Type '((...p1: [Int, Int]) => Int)' cannot be assigned to type '((p1: Int, ...p2: [Int]) => Int)' */
/* @@? 32:22 Error Semantic error ESE0318: Type '(() => Int)' cannot be assigned to type '((...p1: []) => Int)' */
/* @@? 33:40 Error Semantic error ESE0318: Type '((...p1: [Int, Int]) => Int)' cannot be assigned to type '((p1: Int, p2: Int) => Int)' */
/* @@? 34:33 Error Semantic error ESE0318: Type '((p1: Int|undefined) => Int)' cannot be assigned to type '((p1?: Int|undefined) => Int)' */
/* @@? 35:5 Error Semantic error ESE0127: No matching call signature for apply((() => Int), Int) */
/* @@? 35:11 Error Semantic error ESE0046: Type '(() => Int)' is not compatible with type '((p1: Int) => Int)' at index 1 */
/* @@? 36:5 Error Semantic error ESE0289: This expression is not callable. */
/* @@? 37:5 Error Semantic error ESE0127: No matching call signature for collect(A) */
/* @@? 37:28 Error Semantic error ESE0323: Type 'A' is not compatible with rest parameter type 'B' at index 1 */

function unresolved<T extends FixedArray<A>>(fn: (...xs: T) => int): void {
    collect<T>();
    collect<T>(new A());
    fn(new A());
    const widened: (...xs: FixedArray<A>) => int = fn;
    const reference = collect<T>;
    const literal = (...xs: T): T => xs;
}

/* @@? 53:5 Error Semantic error ESE748216: Cannot determine the runtime array class for 'T'. */
/* @@? 54:5 Error Semantic error ESE748216: Cannot determine the runtime array class for 'T'. */
/* @@? 55:5 Error Semantic error ESE748216: Cannot determine the runtime array class for 'T'. */
/* @@? 56:52 Error Semantic error ESE0318: Type '((...p1: T) => Int)' cannot be assigned to type '((...p1: FixedArray<A>) => Int)' */
/* @@? 57:23 Error Semantic error ESE748216: Cannot determine the runtime array class for 'T'. */
/* @@? 58:21 Error Semantic error ESE748216: Cannot determine the runtime array class for 'T'. */
