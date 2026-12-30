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

class Item {
    constructor(fail: boolean) { if (fail) { throw new Error("expected"); } }
    read(): int { return 17; }
}
function allocatingBeforeStore(value: Item | undefined, error: Error, fail: boolean): int {
    try {
        value = new Item(fail);
        throw error;
    } catch (caught) {
        return /* @@ allocation */value.read();
    }
}
function partialPrefix(value: Item | undefined, candidate: Item, error: Error, choose: boolean): int {
    try {
        if (choose) { throw error; }
        value = candidate;
        throw error;
    } catch (caught) {
        return /* @@ prefix */value.read();
    }
}
function overwritten(value: Item | undefined, candidate: Item, error: Error): int {
    try {
        value = candidate;
        value = undefined;
        throw error;
    } catch (caught) {
        return /* @@ overwritten */value.read();
    }
}
function allocatingConversion(value: Object | undefined, number: int, error: Error): Object {
    try {
        value = number;
        throw error;
    } catch (caught) {
        return /* @@ conversion */value;
    }
}

function unreachableCatchStillChecked() {
    try {} catch (caught) { let value: int = /* @@ diagnostic */"wrong"; }
}

/* @@@ allocation Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ prefix Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ overwritten Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ conversion Error Semantic error ESE0091: Cannot return a value of type 'Object|undefined' where 'Object' is required. */

/* @@@ diagnostic Error Semantic error ESE0318: Type 'String' is not assignable to type 'Int'. */

function capturedReplacement(value: Item | undefined, candidate: Item, error: Error): int {
    const replace = () => { value = undefined; };
    try {
        value = candidate;
        replace();
        throw error;
    } catch (caught) {
        return /* @@ capture */value.read();
    }
}

/* @@@ capture Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function overwrittenGuard(x: string | undefined, first: boolean, problem: Error): string {
    try {
        if (first) {
            if (x !== undefined) { throw problem; }
        } else if (undefined !== x) {
            x = undefined;
            throw problem;
        }
    } catch (caught) {
        return /* @@ overwritten_guard */x;
    }
    return "absent";
}

/* @@@ overwritten_guard Error Semantic error ESE0091: Cannot return a value of type 'String|undefined' where 'String' is required. */
