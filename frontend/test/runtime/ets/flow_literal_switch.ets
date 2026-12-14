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

type Token = string;
function select(value: Token): Token {
    switch (value) {
        case "a": { const result: string = value; return result; }
        case "b": { const result: string = value; return result; }
        default: { const result: string = value; return result; }
    }
}
function fallthrough(value: Token): string {
    switch (value) {
        case "a":
        case "b": return value;
        default: return "a";
    }
}
function middleDefault(value: Token): Token {
    switch (value) {
        case "a": { const result: string = value; return result; }
        default: { const result: string = value; return result; }
        case "c": { const result: string = value; return result; }
    }
}
function afterMatch(value: Token): string {
    switch (value) {
        case "a": return "c";
        case "b": return "c";
        case "c": break;
    }
    return value;
}
function afterDefault(value: Token): string {
    switch (value) {
        case "a": return "c";
        case "b": return "c";
        default: break;
    }
    return value;
}
function changed(value: Token): string {
    switch (value) {
        case (value = "b"): return value;
        default: return value;
    }
}
function onlyB(value: string): string { return value; }
function ignoresDeadWrite(value: string): int {
    switch (value) {
        case (false ? (value = "b") : "a"): return 1;
        case onlyB(value): return 2;
        default: return 0;
    }
}
function nullishMarker(value: string | null | undefined, marker: null | undefined): string {
    const expected = marker;
    switch (value) {
        case expected: return "nil";
        default: return value;
    }
}
function stop<T extends never>(): T { throw new Error("stopped"); }
function empty<T extends never>(): () => void {
    return () => { switch (stop<T>()) { default: return new Object(); } };
}
function main() {
    arktest.assertEQ(select("a"), "a");
    arktest.assertEQ(select("b"), "b");
    arktest.assertEQ(select("c"), "c");
    arktest.assertEQ(fallthrough("a"), "a");
    arktest.assertEQ(fallthrough("b"), "b");
    arktest.assertEQ(fallthrough("c"), "a");
    arktest.assertEQ(middleDefault("a"), "a");
    arktest.assertEQ(middleDefault("b"), "b");
    arktest.assertEQ(middleDefault("c"), "c");
    arktest.assertEQ(afterMatch("c"), "c");
    arktest.assertEQ(afterDefault("c"), "c");
    arktest.assertEQ(changed("a"), "b");
    arktest.assertEQ(changed("b"), "b");
    arktest.assertEQ(ignoresDeadWrite("a"), 1);
    arktest.assertEQ(ignoresDeadWrite("b"), 2);
    arktest.assertEQ(nullishMarker("value", undefined), "value");
    arktest.assertEQ(nullishMarker(null, undefined), "nil");
    arktest.assertEQ(nullishMarker(undefined, null), "nil");
    let caught = false;
    try { empty<never>()(); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
}
