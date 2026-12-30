/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

export { A, B }
export type { C, D }
export { type E }
export { F, type G }
export { type H, type I }
export { J, K, type L }

export {type a as default};
export type { /* @@ first */type M, N }     // expect: CTE
export type { O, /* @@ second */type P }     // expect: CTE
export type { /* @@ third */type Q, /* @@ fourth */type R }     // expect: CTE

class A {}
class B {}
class C {}
class D {}
class E {}
class F {}
class G {}
class H {}
class I {}
class J {}
class K {}
class L {}
class M {}
class N {}
class O {}
class P {}
class Q {}
class R {}

let a = 0;



/* @@@ first Error Syntax error ESY135857: Use 'type' on the clause or on the individual specifier, but not both. */
/* @@@ second Error Syntax error ESY135857: Use 'type' on the clause or on the individual specifier, but not both. */
/* @@@ third Error Syntax error ESY135857: Use 'type' on the clause or on the individual specifier, but not both. */
/* @@@ fourth Error Syntax error ESY135857: Use 'type' on the clause or on the individual specifier, but not both. */
/* @@? 23:14 Error Semantic error ESE1024134: Cannot export 'a' as a type. */
/* @@? 47:5 Error Semantic error ESE71336: Exported variable 'a' requires a type annotation. */
