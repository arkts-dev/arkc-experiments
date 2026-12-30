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

import { Tuple1, Tuple2 } from "arkruntime";

type Pair = [int, int];
class Extended extends Tuple2<int, int> {
    constructor() { super(1, 2); }
}
function onlyOne<T extends [int]>(x: T): T { return x; }
function direct(...xs: [int]): int { return xs[0]; }
class Item { constructor(...xs: [int]) {} }
function invalid(xs: Pair, callback: (...xs: [int]) => int): void {
    let a: [int] = xs;
    let b: Tuple1<int> = xs;
    let c: [] = xs;
    onlyOne(xs);
    direct(...xs);
    callback(...xs);
    new Item(...xs);
}
function union(xs: [int] | [string, int]): void {
    xs[0] = 4;
    xs[1];
}
function readonlySlot(xs: readonly [int] | [int, int]): void {
    xs[0] = 1;
}

function shorten(xs: readonly [string, boolean]): readonly [string] {
    return xs;
}

/* @@? 19:24 Error Semantic error ESE0178: Cannot extend a final class. */
/* @@? 26:20 Error Semantic error ESE0318: Type '[Int, Int]' is not assignable to type '[Int]'. */
/* @@? 27:26 Error Semantic error ESE0318: Type '[Int, Int]' is not assignable to type 'Tuple1<Int>'. */
/* @@? 28:17 Error Semantic error ESE0318: Type '[Int, Int]' is not assignable to type '[]'. */
/* @@? 29:5 Error Semantic error ESE0228: Type argument '[Int, Int]' does not satisfy constraint '[Int]'. */
/* @@? 30:5 Error Semantic error ESE0127: No matching call signature for direct([Int, Int]). */
/* @@? 31:5 Error Semantic error ESE0127: No matching call signature for ([Int, Int]). */
/* @@? 32:5 Error Semantic error ESE0127: No matching construct signature for tuple_arity.Item([Int, Int]). */
/* @@? 35:5 Error Semantic error ESE0244: The member must have the same type in every member of the union. */
/* @@? 36:8 Error Semantic error ESE0198: The tuple index is out of bounds. */
/* @@? 39:5 Error Semantic error ESE0058: Cannot assign to an element of a readonly array or tuple. */
/* @@? 43:12 Error Semantic error ESE0091: Cannot return a value of type 'readonly [String, Boolean]' where 'readonly [String]' is required. */
