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

function direct(): void {
    let value: (x: int, y: int) => int = (x: int): int => x;
    value(1);
}
function copied(): void {
    let value: (x: int, y: int) => int = (x: int): int => x;
    const alias = value;
    alias(1);
}
function nullable(): void {
    let value: ((x: int, y: int) => int) | undefined = (x: int): int => x;
    if (value !== undefined) { value(1); }
}

/* @@? 18:5 Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@? 18:5 Error Semantic error ESE0127: No matching call signature for (1) */
/* @@? 23:5 Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@? 23:5 Error Semantic error ESE0127: No matching call signature for (1) */
/* @@? 27:32 Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@? 27:32 Error Semantic error ESE0127: No matching call signature for (1) */

function optional(): void {
    let f: (x?: number, y?: string) => void = () => {};
    f = (x: number) => {};
}

/* @@? 39:9 Error Semantic error ESE0318: Type '((p1: Double, p2?: String|undefined) => undefined)' cannot be assigned to type '((p1?: Double|undefined, p2?: String|undefined) => undefined)' */
