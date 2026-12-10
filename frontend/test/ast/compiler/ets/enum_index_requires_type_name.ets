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


enum Color { Red = 1, Blue = 2 }

let evaluations = 0;
function makeColor(): Color {
    ++evaluations;
    return Color.Red;
}

function fromCall(key: Color): string {
    return /* @@ call */makeColor()[key];
}

function fromLocal(value: Color, key: Color): string {
    return /* @@ local */value[key];
}

interface Indexable { $_get(key: Color): string }
function fromUnion(value: Color | Indexable, key: Color): string {
    return /* @@ union */value[key];
}

function staticFromCall(): void {
    makeColor().values();
}

function staticFromLocal(value: Color): void {
    value.values();
}

function staticConstantFromCall(): Color {
    return makeColor().Blue;
}

/* @@@ call Error Semantic error ESE1473553: Enum indexing requires an enum type name. */
/* @@@ local Error Semantic error ESE1473553: Enum indexing requires an enum type name. */
/* @@@ union Error Semantic error ESE1473553: Enum indexing requires an enum type name. */
/* @@? 39:17 Error Semantic error ESE0207: 'values' is a static property of 'Color' */
/* @@? 43:11 Error Semantic error ESE0207: 'values' is a static property of 'Color' */
/* @@? 47:24 Error Semantic error ESE0207: 'Blue' is a static property of 'Color' */
