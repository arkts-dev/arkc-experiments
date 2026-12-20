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

/*---
files: ['./library.ets']
---*/

module typed_calls

import { keep, select } from "./library";

function forwarded(value: int): int {
    const saved = value;
    return keep<int>(saved);
}

function selected(value: string): string {
    const saved = keep<string>(value);
    return select(saved);
}

function absent(value: undefined): undefined {
    return value;
}

let order = 0;

function record(value: int): int {
    order = order * 10 + value;
    return value;
}

function combine(left: int, right: int): int {
    return left + right;
}

function nested(first: int, second: int): int {
    return combine(record(first), record(second));
}

interface Reader<T> {
    read(value: T): T;
}

class Base implements Reader<string> {
    read(value: string): string { return "base:" + value; }
}

class Child extends Base {
    override read(value: string): string { return "child:" + value; }
    throughBase(value: string): string { return super.read(value); }
    throughThis(value: string): string { return this.read(value); }
}

function reader(value: Reader<string>): Reader<string> {
    record(1);
    return value;
}

function read(value: Reader<string>, input: string): string {
    return reader(value).read(keep(input));
}

function render(value: int): string { return value.toString(); }
function asDouble(value: long): double { return value.toDouble(); }
function upper(value: char): char { return value.toUpperCase(); }

class Label {
    toDouble(): double { return 11.0; }
    static toDouble(value: Label): double { return 22.0; }
}

function custom(value: Label): double { return value.toDouble(); }

interface Source<T> { get(): T; }
class Produce implements Source<Object> {
    get(): Object { return new Object(); }
}

function ignoreResult(source: Source<string>, value: int): void {
    record(value);
    source.get();
    record(value);
}

function main(): void {
    arktest.assertEQ(nested(3, 5), 8);
    arktest.assertEQ(order, 35);
    const child = new Child();
    arktest.assertEQ(read(child, "abc"), "child:abc");
    arktest.assertEQ(order, 351);
    arktest.assertEQ(child.throughBase("abc"), "base:abc");
    arktest.assertEQ(child.throughThis("abc"), "child:abc");
    arktest.assertEQ(render(17), "17");
    arktest.assertEQ(asDouble(12345), 12345.0);
    arktest.assertEQ(upper(c'a'), c'A');
    arktest.assertEQ(custom(new Label()), 11.0);
    arktest.assertTrue(absent(undefined) === undefined);
    arktest.assertEQ(forwarded(23456), 23456);
    arktest.assertEQ(selected("input"), "string");

    order = 0;
    let caught = false;
    try {
        // @SuppressWarnings("unchecked-cast")
        ignoreResult(new Produce() as Source<string>, 7);
    } catch (e) {
        caught = e instanceof ClassCastError;
    }
    arktest.assertTrue(caught);
    arktest.assertEQ(order, 7);
}
