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

type FixedPair = (x: int, y: int) => int;
function consume(value: FixedPair): void {}
class Holder { constructor(value: FixedPair) {} }
function reject(value: (...items: [int, int]) => int): void {
    consume(value);
    new Holder(value);
    let copy: FixedPair = value;
}

/* @@? 20:5 Error Semantic error ESE0127: No matching call signature for consume(((...p1: [Int, Int]) => Int)) */
/* @@? 20:13 Error Semantic error ESE0046: Type '((...p1: [Int, Int]) => Int)' is not compatible with type '((p1: Int, p2: Int) => Int)' at index 1 */
/* @@? 21:5 Error Semantic error ESE0127: No matching construct signature for arrow_rest_cannot_enter_fixed_context.Holder(((...p1: [Int, Int]) => Int)) */
/* @@? 21:16 Error Semantic error ESE0046: Type '((...p1: [Int, Int]) => Int)' is not compatible with type '((p1: Int, p2: Int) => Int)' at index 1 */
/* @@? 22:27 Error Semantic error ESE0318: Type '((...p1: [Int, Int]) => Int)' cannot be assigned to type '((p1: Int, p2: Int) => Int)' */
