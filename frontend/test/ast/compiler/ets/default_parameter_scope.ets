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

let seed: int = 1;

function self(seed: int = seed): int {
    return seed;
}

function later(x: int = seed, seed: int = 2): int {
    return x;
}

function missing(x: int = bodyLocal): int {
    let bodyLocal: int = 11;
    return x;
}

function duplicate(x: int = 7): int {
    let x: int = 42;
    return x;
}

/* @@? 18:27 Error Semantic error ESE0365: Variable 'seed' is accessed before initialization. */
/* @@? 22:25 Error Semantic error ESE0365: Variable 'seed' is accessed before initialization. */
/* @@? 26:27 Error Semantic error ESE0143: Cannot resolve name 'bodyLocal'. */
/* @@? 32:9 Error Semantic error ESE0351: The name 'x' is already declared in this scope. */
