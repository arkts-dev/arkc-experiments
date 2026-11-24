/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 *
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
 
function foo(bar: () => int) {
    let x , bar();
 }
 
 function main(): void {
   foo(() => {});
 }


/* @@? 18:11 Error Syntax error ESY0105: Variable must be initialized or it's type must be declared. */
/* @@? 18:13 Error Semantic error ESE0351: Variable 'bar' has already been declared. */
/* @@? 18:16 Error Syntax error ESY0105: Variable must be initialized or it's type must be declared. */
/* @@? 18:16 Error Syntax error ESY0227: Unexpected token '('. */
/* @@? 18:17 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 18:18 Error Syntax error ESY0228: Unexpected token, expected ')'. */
/* @@? 22:4 Error Semantic error ESE0127: No matching call signature for foo((() => undefined)) */
/* @@? 22:8 Error Semantic error ESE0046: Type '(() => undefined)' is not compatible with type '(() => Int)' at index 1 */
