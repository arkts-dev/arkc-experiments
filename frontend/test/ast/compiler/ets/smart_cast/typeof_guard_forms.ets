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

function byName(x: string | int): string {
    const name = "string";
    if (typeof x == name) { return /* @@ name */x; }
    return "";
}

function byFoldedText(x: string | int): string {
    if ("str" + "ing" === typeof x) { return /* @@ folded */x; }
    return "";
}

function byTag(x: string | int): string {
    const tag = typeof x;
    if (tag == "string") { return /* @@ tag */x; }
    return "";
}

function byInequality(x: string | int): string {
    if (typeof x !== "string") { return ""; }
    return /* @@ inequality */x;
}

function bySwitch(x: string | int): string {
    switch (typeof x) {
        case "string": return /* @@ branch */x;
        default: return "";
    }
}

/* @@@ name Error Semantic error ESE0091: Type 'String|Int' is not compatible with the enclosing method's return type 'String' */
/* @@@ folded Error Semantic error ESE0091: Type 'String|Int' is not compatible with the enclosing method's return type 'String' */
/* @@@ tag Error Semantic error ESE0091: Type 'String|Int' is not compatible with the enclosing method's return type 'String' */
/* @@@ inequality Error Semantic error ESE0091: Type 'String|Int' is not compatible with the enclosing method's return type 'String' */
/* @@@ branch Error Semantic error ESE0091: Type 'String|Int' is not compatible with the enclosing method's return type 'String' */
