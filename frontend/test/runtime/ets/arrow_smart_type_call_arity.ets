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

import { Function0 } from "arkruntime";

function main(): void {
    testContexts();
    let value: (x: int, y: int) => int = (x: int): int => x;
    arktest.assertEQ(value(7, 0), 7);
    const alias = value;
    arktest.assertEQ(alias(8, 0), 8);
    let nullable: ((x: int, y: int) => int) | undefined = (x: int): int => x;
    if (nullable !== undefined) { arktest.assertEQ(nullable(9, 0), 9); }
}

type Unary = (x: int) => int;
type Zero = () => int;

function apply<T>(x: T, f: (v: T, index: int) => T): T { return f(x, 1); }
function call(f: Unary): int { return f(4); }
function select(f: (x: int, y: int) => string): int { return 1; }
function select(f: Unary): int { return f(3); }

function testContexts(): void {
    // The target's parameter name must not hide a capture or a written parameter.
    const index = 5;
    arktest.assertEQ(apply(1, (index: int) => index), 1);
    arktest.assertEQ(apply(1, () => index), 5);
    const xs: Array<Unary> = [() => 9];
    arktest.assertEQ(xs[0](1), 9);
    const optional: (value?: int) => int = () => 42;
    arktest.assertEQ(optional(), 42);
    arktest.assertEQ(optional(10), 42);
    arktest.assertEQ(call() { return 6; }, 6);
    // The failed binary candidate cannot supply a parameter to the unary one.
    arktest.assertEQ(select(() => 8), 8);
    arktest.assertEQ(select() { return 8; }, 8);
    const mixed: Array<Unary | Zero> = [() => 7];
    arktest.assertTrue(mixed[0] instanceof Function0);
}
