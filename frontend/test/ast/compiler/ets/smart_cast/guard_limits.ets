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

import { Action } from "./library_types";

function objectTag(x: Object | null): Object {
    if (typeof x === "object") { return /* @@ nullish */x; }
    throw new Error();
}

function signature(x: Any): int {
    if (typeof x === "function") { return /* @@ call */x(); }
    return 0;
}

function byTag(x: Action | (() => int)): int {
    if (typeof x === "function") { return /* @@ tagged */x(); }
    return 0;
}

function byMembership(x: Action | (() => int)): int {
    const callable = x instanceof Function;
    if (callable) { return /* @@ saved */x(); }
    return 0;
}

function numericTag(x: Numeric | Function): Function {
    if (typeof x === "int") { return /* @@ integer */x; }
    throw new Error();
}

function numericWidth(x: int | double): double {
    if (x === 1.0) { return /* @@ width */x; }
    return 0.0;
}

function stringMiss(x: string | int): int {
    if (x !== "stop") { return /* @@ miss */x; }
    return 0;
}

function loose(x: Any): undefined {
    if (x == null) { return /* @@ loose */x; }
    return undefined;
}

/* @@@ nullish Error Semantic error ESE0091: Cannot return a value of type 'Object|null' where 'Object' is required. */
/* @@@ call Error Semantic error ESE0002: Type 'Function' has no call signatures. */
/* @@@ tagged Error Semantic error ESE0289: This expression is not callable. */
/* @@@ saved Error Semantic error ESE0289: This expression is not callable. */
/* @@@ integer Error Semantic error ESE0091: Cannot return a value of type 'Int' where 'Function' is required. */
/* @@@ width Error Semantic error ESE0091: Cannot return a value of type 'Int|Double' where 'Double' is required. */
/* @@@ miss Error Semantic error ESE0091: Cannot return a value of type 'String|Int' where 'Int' is required. */
/* @@@ loose Error Semantic error ESE0091: Cannot return a value of type 'undefined|null' where 'undefined' is required. */

function singleton(value: Any): Object {
    if (value instanceof Null) { return /* @@ singleton */value; }
    return new Object();
}

/* @@@ singleton Error Semantic error ESE0091: Cannot return a value of type 'null' where 'Object' is required. */
