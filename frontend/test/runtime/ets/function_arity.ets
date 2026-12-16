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

import { Function0, Function1, Function2 } from "arkruntime";

function choose(f: (x: int) => int): int { return 1; }
function choose(f: () => int): int { return 2; }
function optional(x: int = 7): int { return x; }
function invoke(f: (x?: int) => int): int { return f() + f(3); }
function required(f: (x: int) => int): int { return f(4); }

function inspect(fn: Function): void {
    arktest.assertTrue(fn instanceof Function1);
    arktest.assertFalse(fn instanceof Function0);
    arktest.assertFalse(fn instanceof Function2);
    arktest.assertEQ(fn.unsafeCall(), 7);
    arktest.assertEQ(fn.unsafeCall(5, 6), 5);
}

class Function3 {}

function erased(value: Any): void {
    // All three declarations use Function1. A cast cannot recover the source
    // parameter list from an invocation interface.
    arktest.assertTrue((value as ((a?: int) => int)) === value);
    arktest.assertTrue((value as ((...xs: int[]) => int)) === value);
    try {
        value as (() => int);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

function main(): void {
    const zero = (): int => 8;
    arktest.assertEQ(choose(zero), 2);
    arktest.assertEQ(choose(() => 5), 1);
    arktest.assertEQ(choose() { return 5; }, 1);
    arktest.assertEQ(choose((x: int) => x), 1);
    arktest.assertEQ(invoke(optional), 10);
    arktest.assertEQ(required(optional), 4);
    inspect(optional);
    erased((a: int) => a);
    const add = (a: int, b: int, c: int) => a + b + c;
    arktest.assertFalse((add as Object) instanceof Function3);
    arktest.assertEQ(add(1, 2, 3), 6);
    const dyn: Function = add;
    try {
        dyn.unsafeCall(1, 2);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ArgumentsUnderapplicationError);
    }
    arktest.assertEQ(dyn.unsafeCall(1, 2, 3, 4), 6);
}
