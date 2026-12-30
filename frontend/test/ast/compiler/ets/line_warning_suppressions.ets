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


function exact(value: Object): Array<int> {
    // @SuppressWarnings("unchecked-cast")
    return value as Array<int>;
}
function multiple(value: Object): Array<int> {
    // @SuppressWarnings("unchecked-cast", "W0015")
    return value! as Array<int>;
}
function nextLineOnly(value: Object, other: Object): Array<int> {
    // @SuppressWarnings("W369037")
    let first = value as Array<int>;
    return /* @@ next */other as Array<int>;
}
function blankLineConsumes(value: Object): Array<int> {
    // @SuppressWarnings("W369037")

    return /* @@ blank */value as Array<int>;
}
// @SuppressWarnings("W369037")
function declarationDoesNotSuppressBody(value: Object): Array<int> {
    return /* @@ body */value as Array<int>;
}
function wrongCode(value: Object): Array<int> {
    // @SuppressWarnings("W0015")
    return /* @@ wrong */value as Array<int>;
}
function malformed(value: Object): Array<int> {
    // @SuppressWarnings("W369037",)
    return /* @@ malformed */value as Array<int>;
}
function blockComment(value: Object): Array<int> {
    /*
    // @SuppressWarnings("W369037")
    */ return /* @@ block */value as Array<int>;
}
function templateText(value: Object): Array<int> {
    const text = `text
// @SuppressWarnings("W369037")
`; return /* @@ template */value as Array<int>;
}
function trailingComment(value: Object): Array<int> {
    let first = /* @@ trailing */value as Array<int>; // @SuppressWarnings("W369037")
    return first;
}
function overflowingId(value: Object): Array<int> {
    // @SuppressWarnings("W369037", "W4294967296")
    return value as Array<int>;
}
function wrongName(value: Object): Array<int> {
    // @SuppressWarnings("unreachable-statement")
    return /* @@ wrongName */value as Array<int>;
}
function partlyUsed(value: Object): Array<int> {
    // @SuppressWarnings("unchecked-cast", "constant-condition")
    return value as Array<int>;
}
function unknownName(value: int): int {
    // @SuppressWarnings("no-such-warning")
    return value;
}

// @SuppressWarnings("W369037")
/* @@@ wrongName Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ next Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ blank Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ body Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ wrong Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ malformed Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ block Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ template Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@@ trailing Warning Warning W369037: Unchecked cast from 'Object' to 'Array<Int>'. */
/* @@? 31:27 Warning Warning W326047: The next line has no 'W369037' warning to suppress. */
/* @@? 35:23 Warning Warning W326047: The next line has no 'W369037' warning to suppress. */
/* @@? 40:27 Warning Warning W326047: The next line has no 'W0015' warning to suppress. */
/* @@? 62:38 Warning Warning W326047: The next line has no 'W4294967296' warning to suppress. */
/* @@? 66:27 Warning Warning W326047: The next line has no 'unreachable-statement' warning to suppress. */
/* @@? 70:45 Warning Warning W326047: The next line has no 'constant-condition' warning to suppress. */
/* @@? 74:27 Warning Warning W326047: The next line has no 'no-such-warning' warning to suppress. */
/* @@? 78:23 Warning Warning W326047: The next line has no 'W369037' warning to suppress. */
/* @@? 58:77 Warning Warning W326047: The next line has no 'W369037' warning to suppress. */
