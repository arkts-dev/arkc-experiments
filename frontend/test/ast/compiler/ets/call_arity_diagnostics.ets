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

function choose(f: (n: int) => int): int { return f(0); }
function choose(f: (s: string, n: int) => string): string { return f("", 0); }

function demonstrate(flag: boolean): void {
    /* @@ call */choose(flag ? (x) => x : (x) => x, true);
}

class Item {
    constructor(value: number, done: () => void) { done(); }
}

function create(): void {
    /* @@ construct */new Item(10.0);
}

class Receiver {
    private visit(callback: (n: int) => int): void {}
}
function visit(this: Receiver, callback: (s: string) => string): void /* @@ extension_decl */{}

function extensionArity(flag: boolean): void {
    /* @@ extension */new Receiver().visit(flag ? (x) => x : (x) => x, true);
}

/* @@@ call Error Semantic error ESE0124: Expected 1 arguments, got 2. */
/* @@@ call Error Semantic error ESE0127: No matching call signature for choose(..., true) */
/* @@@ construct Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@@ construct Error Semantic error ESE0127: No matching construct signature for call_arity_diagnostics.Item(10) */
/* @@@ extension_decl Warning Warning W0013: The extension function 'visit' has the same name with non-public method in class Receiver */
/* @@@ extension Error Semantic error ESE0124: Expected 1 arguments, got 2. */
/* @@@ extension Error Semantic error ESE0124: Expected 2 arguments, got 3. */
/* @@@ extension Error Semantic error ESE0127: No matching call signature for visit(..., true) */
/* @@@ extension Error Semantic error ESE0127: No matching call signature for visit(Receiver, ..., true) */
