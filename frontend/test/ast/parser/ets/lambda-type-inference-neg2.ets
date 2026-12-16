/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

function foo(callback: (x: int, y: int) => int): void {
    let x: int = callback(2, 3);
}

function main(): void {
    foo(/* @@ label */(y) => {});
}

// This test should be negative because of the return type mismatch

/* @@? 21:5 Error Semantic error ESE0127: No matching call signature for foo(((p1: Int, p2: Int) => undefined)) */
/* @@? 21:23 Error Semantic error ESE0046: Type '((p1: Int, p2: Int) => undefined)' is not compatible with type '((p1: Int, p2: Int) => Int)' at index 1 */
