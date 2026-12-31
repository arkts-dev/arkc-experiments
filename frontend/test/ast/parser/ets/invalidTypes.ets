/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

class Class1 {
  public x: int;
  public constructor(): int {
    this.x = 15;
    return;
  }
}

let var1: [...number[], ...string[]];

let var2: [...number[], string];

let var3: [number?];

let var4: [number: ...int];

let var5: [number number];

class Class2 {
  static method1(): this {}
}

let var6: [a0: , a1: ];


/* @@? 18:23 Error Syntax error ESY0140: A constructor cannot declare a return type. */
/* @@? 24:12 Error Syntax error ESY0138: Expected a type. */
/* @@? 24:12 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 24:12 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 24:15 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 24:21 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 24:23 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 24:25 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 24:28 Error Syntax error ESY0227: Unexpected token 'string'. */
/* @@? 24:34 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 24:36 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 26:12 Error Syntax error ESY0138: Expected a type. */
/* @@? 26:12 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 26:12 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 26:15 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 26:21 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 26:23 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 26:25 Error Syntax error ESY0227: Unexpected token 'string'. */
/* @@? 26:25 Error Semantic error ESE134683: 'string' names a type and cannot be used as a value. */
/* @@? 26:31 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 28:18 Error Syntax error ESY771384: ArkTS does not support optional tuple elements. */
/* @@? 30:18 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 30:18 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 30:20 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 30:23 Error Syntax error ESY0227: Unexpected token 'int'. */
/* @@? 30:23 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 30:26 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 32:19 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 35:21 Error Syntax error ESY0044: The 'this' type is not allowed here. */
/* @@? 38:12 Error Semantic error ESE0371: Cannot find type 'a0'. */
/* @@? 38:14 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 38:14 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 38:16 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 38:18 Error Syntax error ESY0227: Unexpected token 'a1'. */
/* @@? 38:22 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 38:22 Error Syntax error ESY0227: Unexpected token ']'. */
