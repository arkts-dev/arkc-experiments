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

class Holder { key: int; constructor(key: int) { this.key = key; } }
function inspect(tag: int): int {
 let x: Holder;
 switch (tag) {
  case 1:
  case ((x = new Holder(2)).key + 0): return /* @@ fallthrough */x.key;
 }
 return 0;
}


function breakBeforeDefault(tag: int): int {
    let x: Holder;
    switch (tag) { case 1: break; default: x = new Holder(2); }
    return /* @@ break */x.key;
}
function arrowKeepsOuterBreak(tag: int): int {
    let x: Holder;
    switch (tag) {
        case 1: break;
        default: const fn = (): int => 0; x = new Holder(2);
    }
    return /* @@ arrowBreak */x.key;
}
function skippedCoalesce(text: string): int {
    let x: Holder;
    // @SuppressWarnings("W971874")
    let ignored = text ?? ((x = new Holder(2)).key.toString());
    return /* @@ coalesce */x.key;
}
function optionalCoalesce(text: string | null): int {
    let x: Holder;
    let ignored = text ?? ((x = new Holder(2)).key.toString());
    return /* @@ optional */x.key;
}
function defaultDeclarationOverwritesTest(tag: int): int {
    switch (tag) {
        default: let x: Holder; return /* @@ declaration */x.key;
        case ((x = new Holder(2)).key + 0): return 0;
    }
}

function logicalStatement(flag: boolean): int {
    let x: Holder;
    flag && ((x = new Holder(2)).key > 0);
    return /* @@ logical */x.key;
}
function logicalStatementBeforeBreak(tag: int, flag: boolean): int {
    let x: Holder;
    switch (tag) {
        case 1: flag && ((x = new Holder(2)).key > 0); break;
        default: x = new Holder(3);
    }
    return /* @@ logicalBreak */x.key;
}

/* @@@ fallthrough Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ break Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ arrowBreak Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ coalesce Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ optional Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ declaration Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ logical Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
/* @@@ logicalBreak Error Semantic error ESE0375: Variable 'x' is used before being assigned. */
