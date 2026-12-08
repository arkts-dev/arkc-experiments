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

enum Word { A = "a" }
function retainDomain(value: string | Word): "a" {
    if (value === "a") { return value; }
    return "a";
}
function retainAny(value: Any): "a" {
    if (value == "a") { return value; }
    return "a";
}
function writeInTest(value: "a" | "b"): "a" {
    if (value == "a" && (value = "b") == "b") { return value; }
    return "a";
}
function fallthrough(value: "a" | "b"): "a" {
    switch (value) {
        case "a":
        case "b": return value;
        default: return "a";
    }
}
function main() {}

/* @@? 18:33 Error Semantic error ESE0091: Type '"a"|Word' is not compatible with the enclosing method's return type '"a"' */
/* @@? 22:32 Error Semantic error ESE0091: Type 'Any' is not compatible with the enclosing method's return type '"a"' */
/* @@? 26:56 Error Semantic error ESE0091: Type '"b"' is not compatible with the enclosing method's return type '"a"' */
/* @@? 32:26 Error Semantic error ESE0091: Type '"a"|"b"' is not compatible with the enclosing method's return type '"a"' */

class Item { read(): int { return 1; } }
function strictUnknownNil(value: Item | null | undefined, marker: null | undefined): Item {
    if (value !== marker) { return value; }
    return new Item();
}

/* @@? 45:36 Error Semantic error ESE0091: Type 'Item|null|undefined' is not compatible with the enclosing method's return type 'Item' */

function normalizedJoin<T extends "b">(value: T, choose: boolean): "a" {
    if (choose) {
        if (value === "a") { return "a"; }
    }
    return value;
}

/* @@? 55:12 Error Semantic error ESE0091: Type 'T' is not compatible with the enclosing method's return type '"a"' */

function replacedByOtherOperand(value: "a" | "b"): "a" {
    if (value !== (value = "b")) {
        return /* @@ replaced */value;
    }
    return "a";
}
/* @@@ replaced Error Semantic error ESE0091: Type '"b"' is not compatible with the enclosing method's return type '"a"' */
