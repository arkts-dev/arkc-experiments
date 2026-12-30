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

function foo1(bar: () => int|string|undefined) {
   let x = bar();
   console.println("x = " + x);
}

function foo2(bar: () => int|string) {
   let x = bar();
   console.println("x = " + x);
}

class C{}

function main(): void {
  foo1(() => { return /* @@ label1 */new C(); });
  foo1(() => { console.println("TEST"); });
  foo1(() => /* @@ label2 */new C());
  foo1(() => console.println("TEST"));

  foo2(() => { return /* @@ label3 */new C(); });
  foo2(() => /* @@ label4 */{ console.println("TEST"); });
  foo2(() => /* @@ label5 */new C());
  foo2(() => /* @@ label6 */console.println("TEST"));
}


/* @@@ label1 Error Semantic error ESE0091: Cannot return a value of type 'C' where 'Int|String|undefined' is required. */
/* @@@ label2 Error Semantic error ESE0091: Cannot return a value of type 'C' where 'Int|String|undefined' is required. */
/* @@@ label3 Error Semantic error ESE0091: Cannot return a value of type 'C' where 'Int|String' is required. */
/* @@@ label5 Error Semantic error ESE0091: Cannot return a value of type 'C' where 'Int|String' is required. */
/* @@@ label6 Error Semantic error ESE0091: Cannot return a value of type 'undefined' where 'Int|String' is required. */

/* @@? 29:8 Error Semantic error ESE0046: Argument 1 has type '(() => C)'. Expected '(() => Int|String|undefined)'. */

/* @@? 31:8 Error Semantic error ESE0046: Argument 1 has type '(() => C)'. Expected '(() => Int|String|undefined)'. */

/* @@? 34:8 Error Semantic error ESE0046: Argument 1 has type '(() => C)'. Expected '(() => Int|String)'. */

/* @@? 35:8 Error Semantic error ESE0046: Argument 1 has type '(() => undefined)'. Expected '(() => Int|String)'. */

/* @@? 36:8 Error Semantic error ESE0046: Argument 1 has type '(() => C)'. Expected '(() => Int|String)'. */

/* @@? 37:8 Error Semantic error ESE0046: Argument 1 has type '(() => undefined)'. Expected '(() => Int|String)'. */
