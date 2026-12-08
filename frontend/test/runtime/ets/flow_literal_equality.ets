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

type Token = "a" | "b";
function positive(value: Token): "a" {
    if (value === "a") { return value; }
    if ("a" == value) { return value; }
    return "a";
}
function negative(value: Token): "b" {
    if ("a" != value) { return value; }
    return "b";
}
function negated(value: Token): "b" {
    if (!(value === "a")) { return value; }
    return "b";
}
function wide(value: string | undefined): "a" {
    if (value == "a") { return value; }
    return "a";
}
function conjunction(value: "a" | "b" | "c"): "b" {
    if (value != "a" && value !== "c") { return value; }
    return "b";
}
type Marker = "a";
function aliasMarker(value: Token, marker: Marker): "a" {
    if (value === marker) { return value; }
    return "a";
}
enum Word { A = "a" }
function compareAny(value: Any): boolean { return value === "a"; }
function enumDomain(value: string | Word): boolean {
    if (value == "a") { return value instanceof Word; }
    return false;
}
function reverseAliasMarker(value: Token, marker: Marker): "a" {
    if (marker === value) { return value; }
    return "a";
}
function looseMarker(value: string | null | undefined, marker: null | undefined): string {
    if (value != marker) { return value; }
    return "nil";
}
function differentNil(value: string | null | undefined, marker: null | undefined): boolean {
    if (value !== marker) { return value === null || value === undefined; }
    return false;
}
function selected(value: Token, choose: boolean): Token { return choose ? value : "b"; }
function narrowPastDeadWrite(value: "a" | "b"): "b" {
    if (value === (false ? (value = "a") : "b")) {
        return value;
    }
    return "b";
}
function main() {
    arktest.assertEQ(narrowPastDeadWrite("a"), "b");
    arktest.assertEQ(narrowPastDeadWrite("b"), "b");
    arktest.assertEQ(positive(selected("a", true)), "a");
    arktest.assertEQ(positive(selected("a", false)), "a");
    arktest.assertEQ(negative(selected("b", true)), "b");
    arktest.assertEQ(negative(selected("a", true)), "b");
    arktest.assertEQ(negated("b"), "b");
    arktest.assertEQ(negated("a"), "b");
    arktest.assertEQ(wide("a"), "a");
    arktest.assertEQ(wide(undefined), "a");
    arktest.assertEQ(conjunction("b"), "b");
    arktest.assertEQ(conjunction("a"), "b");
    arktest.assertEQ(aliasMarker("a", "a"), "a");
    arktest.assertEQ(aliasMarker("b", "a"), "a");
    arktest.assertEQ(reverseAliasMarker("a", "a"), "a");
    arktest.assertEQ(reverseAliasMarker("b", "a"), "a");
    arktest.assertEQ(looseMarker("value", undefined), "value");
    arktest.assertEQ(looseMarker(null, undefined), "nil");
    arktest.assertEQ(looseMarker(undefined, null), "nil");
    arktest.assertTrue(differentNil(null, undefined));
    arktest.assertTrue(differentNil(undefined, null));
    arktest.assertFalse(differentNil(null, null));
    arktest.assertTrue(compareAny(Word.A));
    arktest.assertTrue(enumDomain(Word.A));
    arktest.assertFalse(enumDomain("a"));
}
