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

module object_initializers

import { Runtime } from "arkruntime";

class Child { value: int = 0; }
class Outer { text: string = ""; child: Child = new Child(); }

interface Left { x: int; }
interface Right { y: string; }

let order = 0;

function mark(x: int): int {
    order = order * 10 + x;
    return x;
}

class Item {
    value: int = 0;
    constructor(start: int = mark(1)) { this.value = start; }
    set key(x: int) { this.value += mark(x); }
}

class Box<T> {
    item: T | undefined;
    set wrapped(x: T) { this.item = x; }
}

abstract class AbstractBox {
    stored: int = 0;
    set value(n: int) { this.stored = n; }
}

class OptionalBox {
    stored: string | undefined = "initial";
    set value(s: string | undefined) {
        this.stored = s;
        mark(2);
    }
}

class BigBox { value: bigint = 0n; }
class Hidden { private constructor() {} value: int = 0; }

function effect(): void { mark(1); }

function copied(value: bigint): boolean {
    const box: BigBox = { value };
    return !Runtime.isSameReference(value, box.value);
}

function main(): void {
    const outer: Outer = { text: "_$NESTED_BLOCK_EXPRESSION$_", child: { value: 7 } };
    arktest.assertEQ(outer.text, "_$NESTED_BLOCK_EXPRESSION$_");
    arktest.assertEQ(outer.child.value, 7);

    const values: (Left | Right)[] = [{ x: 1 }, { y: "ok" }];
    arktest.assertTrue(values[0] instanceof Left);
    arktest.assertTrue(values[1] instanceof Right);
    const reverse: (Left | Right)[] = [{ y: "ok" }, { x: 1 }];
    arktest.assertTrue(reverse[0] instanceof Right);
    arktest.assertTrue(reverse[1] instanceof Left);

    const item: Item = { key: mark(2) };
    arktest.assertEQ(item.value, 3);
    arktest.assertEQ(order, 122);
    const box: Box<int> = { wrapped: 7 };
    arktest.assertEQ(box.item, 7);

    const inherited: AbstractBox = { value: 8 };
    arktest.assertEQ(inherited.stored, 8);
    order = 0;
    const optional: OptionalBox = { value: effect() };
    arktest.assertEQ(optional.stored, undefined);
    arktest.assertEQ(order, 12);
    arktest.assertTrue(copied(7n));

    const visible: Hidden | Child = { value: 7 };
    arktest.assertEQ(visible.value, 7);
}
