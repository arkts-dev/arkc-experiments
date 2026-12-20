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

module string_conversion_order

let order = 0;

function fixedChars(): FixedArray<char> {
    order = order * 10 + 1;
    return [c'A', c'B'];
}

function valueChars(): ValueArray<char> {
    order = order * 10 + 2;
    return [c'C', c'D'];
}

function genericFixed<T extends FixedArray<char>>(value: T): string {
    return new String(value);
}

function genericValue<T extends ValueArray<char>>(value: T): string {
    return new String(value);
}

class Display {
    public override toString(): string {
        order = order * 10 + 3;
        return "object";
    }
}

function show<T>(value: T): string {
    return new String(value);
}

function union(value: Display | null | undefined): string {
    return new String(value);
}

function absent(): null {
    order = order * 10 + 4;
    return null;
}

function missing(): undefined {
    order = order * 10 + 5;
    return undefined;
}

function fail(): null {
    throw new Error("argument");
}

function main(): void {
    arktest.assertEQ(new String(fixedChars()), "AB");
    arktest.assertEQ(new String(valueChars()), "CD");
    arktest.assertEQ(genericFixed(fixedChars()), "AB");
    arktest.assertEQ(genericValue(valueChars()), "CD");
    arktest.assertEQ(show(new Display()), "object");
    arktest.assertEQ(union(null), "null");
    arktest.assertEQ(union(undefined), "undefined");
    arktest.assertEQ(union(new Display()), "object");
    arktest.assertEQ(new String(new Int(7)), "7");
    arktest.assertEQ(new String(9.25 as float), "9.25");
    arktest.assertEQ(new String(c'x'), "x");
    arktest.assertEQ(new String(absent()), "null");
    arktest.assertEQ(new String(missing()), "undefined");
    new String(absent());
    arktest.assertEQ(order, 121233454);
    let caught = false;
    try {
        new String(fail());
    } catch (e) {
        caught = e.message === "argument";
    }
    arktest.assertTrue(caught);
}
