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

function ternaryEffect(flag: boolean): int {
    let x: string | null = "x";
    let ignored = flag ? (x = null) : null;
    return /* @@ ternary */x.length;
}
function coalesceEffect(input: string | null): int {
    let x: string | null = null;
    let ignored = input ?? (x = "set");
    return /* @@ coalesce */x.length;
}
function recurrentHeader(): void {
    let x: string | null = "x";
    while (/* @@ recurrent */x.length > 0 && (x = null) === null) {}
}
function doBodyBeforeTest(): void {
    let x: string | null = null;
    do { /* @@ doBody */x.length; } while ((x = "set") !== null);
}
function forBodyBeforeUpdate(flag: boolean): void {
    let x: string | null = null;
    for (; flag; x = "set") { /* @@ forBody */x.length; break; }
}
function destructuringWrite(): int {
    let x: string | null = "x";
    [x] = [null];
    return /* @@ destructure */x.length;
}
function falseTruthiness(value: string | null): int {
    if (!value) { return /* @@ falsy */value.length; }
    return 0;
}
/* @@@ ternary Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ coalesce Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ recurrent Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ doBody Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ forBody Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ destructure Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ falsy Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function zeroIterations(flag: boolean): int {
    let x: string | null = "before";
    for (x = null; flag; x = "after") {}
    return /* @@ zero */x.length;
}
function capturedWrite(): int {
    let x: string | null = "before";
    const clear = (): boolean => { [x] = [null]; return true; };
    if (x !== null && clear()) { return /* @@ captured */x.length; }
    return 0;
}
let globalLoopValue: string | null = null;
function clearGlobalLoopValue(): void { globalLoopValue = null; }
function globalLoopWrite(): int {
    for (globalLoopValue of ["set"]) {
        clearGlobalLoopValue();
        return /* @@ globalLoop */globalLoopValue.length;
    }
    return 0;
}
/* @@@ zero Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ captured Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ globalLoop Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function bodyReturnDoesNotTerminateLoop(flag: boolean, other: boolean): int {
    let x: string | null = null;
    if (flag) {
        while (other) { return 0; }
        x = null;
    } else {
        x = "set";
    }
    return /* @@ bodyReturn */x.length;
}
/* @@@ bodyReturn Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
