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


function exact(value: string): "yes" {
    // @SuppressWarnings("unchecked-cast")
    return value as "yes";
}
function multiple(value: string): "yes" {
    // @SuppressWarnings("unchecked-cast", "W0015")
    return value! as "yes";
}
function nextLineOnly(value: string): "yes" {
    // @SuppressWarnings("W369037")
    let first = value as "yes";
    return /* @@ next */value as "yes";
}
function blankLineConsumes(value: string): "yes" {
    // @SuppressWarnings("W369037")

    return /* @@ blank */value as "yes";
}
// @SuppressWarnings("W369037")
function declarationDoesNotSuppressBody(value: string): "yes" {
    return /* @@ body */value as "yes";
}
function wrongCode(value: string): "yes" {
    // @SuppressWarnings("W0015")
    return /* @@ wrong */value as "yes";
}
function malformed(value: string): "yes" {
    // @SuppressWarnings("W369037",)
    return /* @@ malformed */value as "yes";
}
function blockComment(value: string): "yes" {
    /*
    // @SuppressWarnings("W369037")
    */ return /* @@ block */value as "yes";
}
function templateText(value: string): "yes" {
    const text = `text
// @SuppressWarnings("W369037")
`; return /* @@ template */value as "yes";
}
function trailingComment(value: string): "yes" {
    let first = /* @@ trailing */value as "yes"; // @SuppressWarnings("W369037")
    return value as "yes";
}
function overflowingId(value: string): "yes" {
    // @SuppressWarnings("W369037", "W4294967296")
    return value as "yes";
}
function wrongName(value: string): "yes" {
    // @SuppressWarnings("unreachable-statement")
    return /* @@ wrongName */value as "yes";
}
function partlyUsed(value: string): "yes" {
    // @SuppressWarnings("unchecked-cast", "constant-condition")
    return value as "yes";
}
function unknownName(value: int): int {
    // @SuppressWarnings("no-such-warning")
    return value;
}

// @SuppressWarnings("W369037")
/* @@@ wrongName Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ next Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ blank Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ body Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ wrong Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ malformed Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ block Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ template Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ trailing Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@? 31:27 Warning Warning W326047: No warning 'W369037' to suppress on the next line. */
/* @@? 35:23 Warning Warning W326047: No warning 'W369037' to suppress on the next line. */
/* @@? 40:27 Warning Warning W326047: No warning 'W0015' to suppress on the next line. */
/* @@? 62:38 Warning Warning W326047: No warning 'W4294967296' to suppress on the next line. */
/* @@? 66:27 Warning Warning W326047: No warning 'unreachable-statement' to suppress on the next line. */
/* @@? 70:45 Warning Warning W326047: No warning 'constant-condition' to suppress on the next line. */
/* @@? 74:27 Warning Warning W326047: No warning 'no-such-warning' to suppress on the next line. */
/* @@? 78:23 Warning Warning W326047: No warning 'W369037' to suppress on the next line. */
