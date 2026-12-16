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

function pair(value: (...items: [int, int]) => int): (x: int, y: int) => int {
    return value;
}
function empty(value: (...items: []) => int): () => int {
    return value;
}
function prefix(value: (x: int, ...items: [int]) => int): (x: int, y: int) => int {
    return value;
}
function optional(value: (x?: int, ...items: []) => int): (x?: int) => int {
    return value;
}
function generic<T>(value: (...items: [T, T]) => T): (x: T, y: T) => T {
    return value;
}

/* @@? 17:12 Error Semantic error ESE0091: Type '((...p1: [Int, Int]) => Int)' is not compatible with the enclosing method's return type '((p1: Int, p2: Int) => Int)' */
/* @@? 20:12 Error Semantic error ESE0091: Type '((...p1: []) => Int)' is not compatible with the enclosing method's return type '(() => Int)' */
/* @@? 23:12 Error Semantic error ESE0091: Type '((p1: Int, ...p2: [Int]) => Int)' is not compatible with the enclosing method's return type '((p1: Int, p2: Int) => Int)' */
/* @@? 26:12 Error Semantic error ESE0091: Type '((p1?: Int|undefined, ...p2: []) => Int)' is not compatible with the enclosing method's return type '((p1?: Int|undefined) => Int)' */
/* @@? 29:12 Error Semantic error ESE0091: Type '((...p1: [T, T]) => T)' is not compatible with the enclosing method's return type '((p1: T, p2: T) => T)' */
