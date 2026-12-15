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

enum NumberValue { One = 1, AlsoOne = 1, Two = 2 }
enum Word { Yes = "yes", AlsoYes = "yes", No = "no" }

function numeric(value: int): int {
    switch (value) {
        case undefined: return 0;
        case "one": return 1;
        case 1.0: return 2;
        case NumberValue.Two: return 3;
        default: return 4;
    }
}
function enumNumber(value: NumberValue): int {
    switch (value) {
        case NumberValue.One: return 1;
        case NumberValue.AlsoOne: return 2;
        case 2: return 3;
        default: return 4;
    }
}
function generic<T>(value: T): boolean {
    switch (value) {
        case "yes": return true;
        default: return false;
    }
}
function equal(left: Object | null | undefined, right: Object | null | undefined): boolean {
    return left == right;
}
function mixed(value: Object | null | undefined, key: Object | null | undefined): boolean {
    switch (value) {
        case key: return true;
        default: return false;
    }
}

let trace: string = "";
function tag(value: string): string { trace += "t"; return value; }
function key(value: string): string { trace += value; return value; }
function order(value: string): string {
    trace = "";
    switch (tag(value)) {
        case key("a"): trace += "A";
        case key("b"): trace += "B"; break;
        default: trace += "D";
        case key("c"): trace += "C";
    }
    return trace;
}
function label(): int {
    let count = 0;
    outer: while (count < 4) {
        count++;
        switch (count) {
            case "one": return 100;
            case 1.0: continue outer;
            case 2.0: break outer;
        }
    }
    return count;
}
function stop(): never { throw new Error("stop"); }
function neverCase(): void {
    switch (1) {
        case stop(): break;
        case "one": break;
    }
}
function character(value: char, compared: int): boolean {
    switch (value) {
        case compared: return true;
        default: return false;
    }
}
function empty(value: string): string {
    trace = "";
    switch (tag(value)) {}
    return trace;
}
function labelled(value: int): int {
    let result = 0;
    done: switch (value) {
        case 1: result = 1; break done;
        case 2: result = 2; break;
        default: result = 3;
    }
    return result;
}
let completed: int = 0;
function finish(): void { completed++; }
function voidCase(value: undefined): boolean {
    switch (value) {
        case finish(): return true;
        default: return false;
    }
}
function neverDiscriminant(): void {
    switch (stop()) {
        case "one": break;
        default: break;
    }
}
function main(): void {
    arktest.assertEQ(character(c'a', 97), c'a' == 97);
    arktest.assertEQ(character(c'a', 98), c'a' == 98);
    arktest.assertEQ(empty("unused"), "t");
    arktest.assertEQ(labelled(1), 1);
    arktest.assertEQ(labelled(2), 2);
    arktest.assertEQ(labelled(3), 3);
    arktest.assertTrue(voidCase(undefined));
    arktest.assertEQ(completed, 1);
    arktest.assertEQ(numeric(1), 2);
    arktest.assertEQ(numeric(2), 4);
    arktest.assertEQ(numeric(3), 4);
    arktest.assertEQ(enumNumber(NumberValue.AlsoOne), 2);
    arktest.assertEQ(enumNumber(NumberValue.Two), 4);
    arktest.assertTrue(generic("yes"));
    arktest.assertFalse(generic(Word.Yes));
    arktest.assertFalse(generic(1));
    arktest.assertEQ(mixed(null, undefined), null == undefined);
    arktest.assertEQ(mixed(Word.AlsoYes, "yes"), Word.AlsoYes == "yes");
    arktest.assertEQ(mixed(1, 1.0), equal(1, 1.0));
    arktest.assertEQ(mixed("1", 1), equal("1", 1));
    arktest.assertEQ(mixed("1", 1n), equal("1", 1n));
    let instance = new Object();
    arktest.assertTrue(mixed(instance, instance));
    arktest.assertFalse(mixed(instance, new Object()));
    arktest.assertEQ(order("a"), "taAB");
    arktest.assertEQ(order("b"), "tabB");
    arktest.assertEQ(order("c"), "tabcC");
    arktest.assertEQ(order("d"), "tabcDC");
    arktest.assertEQ(label(), 2);
    let stopped = false;
    try { neverCase(); } catch (error) { stopped = true; }
    arktest.assertTrue(stopped);
    stopped = false;
    try { neverDiscriminant(); } catch (error) { stopped = true; }
    arktest.assertTrue(stopped);
}
