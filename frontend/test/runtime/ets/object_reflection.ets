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

import { Type, reflect } from "arkruntime";

class Base {
    private secret: int = 4;
    protected parent: string = "base";
    baseValue: int = 5;
    static ignored: int = 7;
}
class Child extends Base {
    child: int = 3;
}
class DerivedArray extends Array<int> {
    private label: string = "derived";
    public tag: string = "public";
    constructor() { super(2, 5); }
}

function named(x: int): int { return x; }

function checkFields(): void {
    const o = new Child();
    const cls = Type.of(o);
    const base = Type.from<Base>();
    arktest.assertEQ(cls.getInstanceFields().length, 1);
    arktest.assertEQ(cls.getInstanceField("child")!.getValue(o), 3);
    arktest.assertEQ(cls.getInstanceField("baseValue"), undefined);
    arktest.assertEQ(base.getInstanceField("secret"), undefined);
    arktest.assertEQ(base.getInstanceField("parent"), undefined);
    arktest.assertEQ(base.getInstanceFields().length, 1);
    arktest.assertEQ(base.getInstanceField("baseValue")!.getValue(o), 5);
    const fields = reflect.getInstanceFieldsRecursive(cls);
    arktest.assertEQ(fields.length, 2);
    arktest.assertEQ(fields.map((field: reflect.InstanceField): string => field.getName()).join("|"), "baseValue|child");
    arktest.assertEQ(fields[0].getValue(o), 5);
    arktest.assertEQ(fields[1].getValue(o), 3);
    arktest.assertEQ(reflect.getInstanceFieldsRecursiveByName(cls, "ignored"), undefined);
    arktest.assertEQ(reflect.getInstanceFieldsRecursiveByName(cls, "secret"), undefined);
    arktest.assertEQ(reflect.getInstanceFieldsRecursiveByName(cls, "parent"), undefined);
}

class ArrayFields {
    private readonly hidden: ValueArray<int> = [9, 10];
    public readonly visible: ValueArray<int> = [11, 12];
}

function checkArrayFields(): void {
    const obj = new ArrayFields();
    const type = Type.of(obj);
    arktest.assertEQ(type.getInstanceField("hidden"), undefined);
    arktest.assertEQ(type.getInstanceFields().length, 1);
    arktest.assertTrue(type.getInstanceField("visible")!.getValue(obj) === obj.visible);
}

function checkRecords(): void {
    const rec = new Record<string, Any>();
    rec.set("first", 4);
    rec.set("second", "two");
    arktest.assertEQ(rec.keys().next().value, "first");
    arktest.assertEQ(rec.values().next().value, 4);
    const entry = rec.entries().next().value!;
    arktest.assertEQ(entry[0], "first");
    arktest.assertEQ(entry[1], 4);
    arktest.assertEQ(Array.from(rec.keys()).join("|"), "first|second");
    arktest.assertEQ(rec.get("second"), "two");
    arktest.assertTrue(rec.has("second"));
    arktest.assertFalse(rec.has("missing"));
    const copy = new Record<string, Any>();
    for (const pair of rec.entries()) {
        copy.set(pair[0], pair[1]);
    }
    arktest.assertEQ(copy.size, 2);
    arktest.assertEQ(copy.get("second"), "two");
}

function checkArrayDomain(): void {
    const arr = new DerivedArray();
    const fields = reflect.getInstanceFieldsRecursive(Type.of(arr));
    arktest.assertEQ(fields.length, 1);
    arktest.assertEQ(fields[0].getName(), "tag");
    arktest.assertEQ(fields[0].getValue(arr), "public");
    arktest.assertEQ(arr.length, 2);
    arktest.assertEQ(arr[0], 2);
    arktest.assertEQ(arr[1], 5);

    const array = new Array<int>(2, 5);
    arktest.assertEQ(reflect.getInstanceFieldsRecursive(Type.of(array)).length, 0);
    arktest.assertEQ(array.length, 2);
    arktest.assertEQ(array[0], 2);
    arktest.assertEQ(array[1], 5);
}

function checkTypedIndexing(): void {
    const text = "xy";
    arktest.assertEQ(text.length, 2);
    arktest.assertEQ(text.charAt(0), c'x');
    arktest.assertEQ(text.charAt(1), c'y');

    const fixed: FixedArray<int | undefined> = [3, undefined];
    arktest.assertEQ(fixed.length, 2);
    arktest.assertEQ(fixed[0], 3);
    arktest.assertEQ(fixed[1], undefined);

    const booleanValues: ValueArray<boolean> = [true, false];
    arktest.assertEQ(booleanValues.length, 2);
    arktest.assertEQ(booleanValues[1], false);
    const byteValues: ValueArray<byte> = [1, 2];
    arktest.assertEQ(byteValues.length, 2);
    arktest.assertEQ(byteValues[1], 2 as byte);
    const charValues: ValueArray<char> = [c'x', c'y'];
    arktest.assertEQ(charValues.length, 2);
    arktest.assertEQ(charValues[1], c'y');
    const shortValues: ValueArray<short> = [1, 2];
    arktest.assertEQ(shortValues.length, 2);
    arktest.assertEQ(shortValues[1], 2 as short);
    const intValues: ValueArray<int> = [6, 8];
    arktest.assertEQ(intValues.length, 2);
    arktest.assertEQ(intValues[1], 8);
    const longValues: ValueArray<long> = [1, 2];
    arktest.assertEQ(longValues.length, 2);
    arktest.assertEQ(longValues[1], 2 as long);
    const floatValues: ValueArray<float> = [1, 2];
    arktest.assertEQ(floatValues.length, 2);
    arktest.assertEQ(floatValues[1], 2 as float);
    const doubleValues: ValueArray<double> = [1, 2];
    arktest.assertEQ(doubleValues.length, 2);
    arktest.assertEQ(doubleValues[1], 2 as double);
}

function main(): void {
    checkTypedIndexing();
    checkFields();
    checkArrayFields();
    checkRecords();
    checkArrayDomain();
    arktest.assertEQ(named.name, "named");
    arktest.assertEQ(Type.ofAny(null), Type.from<null>());
    arktest.assertEQ(Type.ofAny(undefined), undefined);
}
