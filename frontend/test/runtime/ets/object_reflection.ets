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

import { Type } from "arkruntime";

class Base {
    private secret: int = 4;
    protected parent: string = "base";
    static ignored: int = 7;
}
class Child extends Base {
    child: int = 3;
    missing: null | undefined = undefined;
    nil: Object | null = null;
}
class DerivedArray extends Array<int> {
    private label: string = "derived";
    constructor() { super(2, 5); }
}

function checkDerivedArray(): void {
    const arr = new DerivedArray();
    arktest.assertEQ(Object.keys(arr).join("|"), "0|1");
    const entries = Object.entries(arr);
    arktest.assertEQ(entries.length, 3);
    arktest.assertEQ(entries[1]![0], "actualLength");
    arktest.assertEQ(entries[1]![1], 2);
    arktest.assertEQ(entries[0]![0], "buffer");
    arktest.assertTrue(entries[0]![1] instanceof FixedArray<Any>);
    arktest.assertEQ(entries[2]![0], "label");
    arktest.assertEQ(entries[2]![1], "derived");
}

enum Color { Red, Blue }
function named(x: int): int { return x; }

function check(o: Object, keys: string[], values: Any[]): void {
    arktest.assertEQ(Object.keys(o).join("|"), keys.join("|"));
    const actual = Object.values(o);
    const entries = Object.entries(o);
    arktest.assertEQ(actual.length, values.length);
    arktest.assertEQ(entries.length, keys.length);
    for (let i = 0; i < keys.length; i++) {
        arktest.assertEQ(actual[i], values[i]);
        arktest.assertEQ(entries[i]![0], keys[i]);
        arktest.assertEQ(entries[i]![1], values[i]);
        arktest.assertTrue(Object.hasOwn(o, keys[i]));
    }
    arktest.assertFalse(Object.hasOwn(o, "nonexistent"));
}

function checkArray(o: Object, values: Any[]): void {
    check(o, ["0", "1"], values);
    arktest.assertEQ(Object.getOwnPropertyNames(o).join("|"), "0|1|length");
    arktest.assertTrue(Object.hasOwn(o, "length"));
    arktest.assertTrue(Object.hasOwn(o, 0));
    arktest.assertFalse(Object.hasOwn(o, -1));
    arktest.assertFalse(Object.hasOwn(o, 2));
}

function main(): void {
    checkDerivedArray();
    const o = new Child();
    check(o, ["secret", "parent", "child", "missing", "nil"], [4, "base", 3, undefined, null]);
    arktest.assertFalse(Object.hasOwn(o, "ignored"));
    arktest.assertEQ(Type.of(o).getInstanceField("secret"), undefined);
    arktest.assertEQ(Type.from<Base>().getInstanceField("secret"), undefined);
    checkArray(new Array<int>(2, 5), [2, 5]);
    checkArray([3, undefined] as FixedArray<int | undefined>, [3, undefined]);
    checkArray([6, 8] as ValueArray<int>, [6, 8]);
    checkArray([true, false] as ValueArray<boolean>, [true, false]);
    checkArray([c'x', c'y'] as ValueArray<char>, [c'x', c'y']);
    checkArray([1, 2] as ValueArray<byte>, [1 as byte, 2 as byte]);
    checkArray([1, 2] as ValueArray<short>, [1 as short, 2 as short]);
    checkArray([1, 2] as ValueArray<long>, [1 as long, 2 as long]);
    checkArray([1, 2] as ValueArray<float>, [1 as float, 2 as float]);
    checkArray([1, 2] as ValueArray<double>, [1 as double, 2 as double]);
    checkArray("xy", ["x", "y"]);
    check(new Int(2), [], []);
    check(named, [], []);
    arktest.assertEQ(Object.getOwnPropertyNames(named).join("|"), "length|name");
    arktest.assertEQ(named.name, "named");
    check(Color.Red, ["value", "name", "#ordinal"], [0, "Red", 0]);
    arktest.assertEQ(Type.ofAny(null), Type.from<null>());
    arktest.assertEQ(Type.ofAny(undefined), undefined);
}
