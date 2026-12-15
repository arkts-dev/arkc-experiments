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

class A {}
class B {}
class Sub extends A {}
interface I { name(): string }
enum Text { Empty = "" }
type Choice = string;

function guarded(x: A | B): boolean {
    const isA = x instanceof A;
    if (isA) {
        return /* @@ known */x instanceof A;
    }
    return /* @@ excluded */x instanceof A;
}

function saved(value: string | undefined, replacement: string | undefined): void {
    const present = value !== undefined;
    const copy = value;
    value = replacement;
    if (present) {
        const a = /* @@ same */copy != null;
        const b = value != null;
    }
}

function strings(choice: Choice, value: string): void {
    if (choice === "yes") {
        const a = /* @@ literal */choice !== "no";
        const b = /* @@ tag */typeof choice == "string";
    }
    const c = choice == value;
    const d = /* @@ impossible */"other" === choice;
}

function exclusion(x: string): void {
    if (x != "a") {
        const a = /* @@ left */x === "a";
        const b = /* @@ right */"a" === x;
    }
}

function compare<T extends long | float>(x: T, y: string | undefined | double, s: string): void {
    const possible = x === y;
    const different = /* @@ disjoint */x == s;
}

function values(i: int, n: double, x: Text, a: A): void {
    const same = /* @@ self */i == i;
    const maybeNaN = n != n;
    const mixed = n == i;
    const payload = /* @@ payload */x == "";
    const possible = a instanceof I;
    const possibleSubtype = a instanceof Sub;
    const absent = /* @@ strict */null === undefined;
    const loose = /* @@ loose */undefined == null;
    const folded = /* @@ folded */1 != 2;
}

function cast(x: A | B): B {
    if (x instanceof A) {
        return /* @@ failed */x as B;
    }
    return x as B;
}

function widen(x: Sub): A { return x as A; }
function narrow(x: A): Sub { return x as Sub; }
function erased(x: Object): Array<int> { return /* @@ unchecked */x as Array<int>; }
function suppressed(x: A): B {
    // @SuppressWarnings("constant-condition")
    const known = x instanceof A;
    // @SuppressWarnings("impossible-cast")
    return x as B;
}

/* @@@ known Warning Warning W378312: This test is always true. */
/* @@@ excluded Warning Warning W378312: This test is always false. */
/* @@@ same Warning Warning W378312: This test is always true. */
/* @@@ tag Warning Warning W378312: This test is always true. */
/* @@@ tag Warning Warning W1188180: Use 'instanceof' for type tests. 'typeof' returns a string tag. */
/* @@@ disjoint Warning Warning W378312: This test is always false. */
/* @@@ payload Warning Warning W378312: This test is always false. */
/* @@@ self Warning Warning W378312: This test is always true. */
/* @@@ strict Warning Warning W378312: This test is always false. */
/* @@@ loose Warning Warning W378312: This test is always true. */
/* @@@ folded Warning Warning W378312: This test is always true. */
/* @@@ failed Warning Warning W682544: Cast from 'A' to 'B' always fails. */
/* @@@ unchecked Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@? 78:12 Warning Warning W816719: This cast has no effect. */

final class Final {}

function observations(fn: () => int, closed: Final, open: A): void {
    const reflexive = /* @@ reflexive */fn === fn;
    const distinct = /* @@ distinct */fn === "text";
    // @SuppressWarnings("typeof-comparison")
    const callable = /* @@ callable */typeof fn === "string";
    // @SuppressWarnings("typeof-comparison")
    const isObject = /* @@ object */typeof closed === "object";
    // @SuppressWarnings("typeof-comparison")
    const either = typeof open === "object";
}

/* @@@ reflexive Warning Warning W378312: This test is always true. */
/* @@@ distinct Warning Warning W378312: This test is always false. */
/* @@@ callable Warning Warning W378312: This test is always false. */
/* @@@ object Warning Warning W378312: This test is always true. */
