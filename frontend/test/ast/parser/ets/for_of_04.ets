/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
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

let v: double;

function main(): void {
  let res = 0;
  for (v: double of a) {
    res += v;
  }
}

for (i in 50) {
  a += 10
}
/* @@? 20:9 Error Syntax error ESY0212: A loop using an existing variable cannot add a type annotation. */
/* @@? 20:11 Error Syntax error ESY0230: Expected ';', got 'identifier'. */
/* @@? 20:11 Error Semantic error ESE134683: 'double' names a type and cannot be used as a value. */
/* @@? 20:18 Error Syntax error ESY0230: Expected ';', got 'identifier'. */
/* @@? 20:18 Error Semantic error ESE0143: Cannot resolve name 'of'. */
/* @@? 20:21 Error Syntax error ESY0230: Expected ')', got 'identifier'. */
/* @@? 20:21 Error Semantic error ESE0143: Cannot resolve name 'a'. */
/* @@? 20:22 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 20:24 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 25:8 Error Syntax error ESY6987: ArkTS does not support 'for...in' loops. */
