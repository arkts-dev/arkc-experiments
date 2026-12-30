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

class Leaf {}

function absent(x: null): undefined {
    return /* @@ absent */x?.missing;
}

function maybe(x: Leaf | null) {
    return x?.missing;
}

function argument(x: undefined, leaf: Leaf) {
    return /* @@ call */x?.missing(leaf.unknown());
}

function index(x: null, leaf: Leaf) {
    return /* @@ index */x?.[leaf.unknown()];
}

function conditional(x: null) {
    return x == null ? undefined : x.missing;
}

function receiver(leaf: Leaf) {
    return leaf.unknown()?.missing;
}

/* @@@ absent Warning Warning W0014: The operand of 'optional chain' is always 'null' or 'undefined'. */
/* @@@ call Warning Warning W0014: The operand of 'optional chain' is always 'null' or 'undefined'. */
/* @@@ index Warning Warning W0014: The operand of 'optional chain' is always 'null' or 'undefined'. */
/* @@? 23:15 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf'. */
/* @@? 27:41 Error Semantic error ESE0087: Property 'unknown' does not exist on type 'Leaf'. */
/* @@? 31:35 Error Semantic error ESE0087: Property 'unknown' does not exist on type 'Leaf'. */
/* @@? 35:36 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 39:17 Error Semantic error ESE0087: Property 'unknown' does not exist on type 'Leaf'. */
