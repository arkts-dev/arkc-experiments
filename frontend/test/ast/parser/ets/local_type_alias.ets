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

class A{}

let myAssertEqual = (actualValue: boolean, expectValue: boolean) => {
  type a = A;
}

function test() {
  type a = A;

  if (true) {
    type a = A;
  }
}

class C {
  type a = A;

  foo(){
    type a = A;
  }
}

interface I{
   type a = A;
}


/* @@? 19:3 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 23:3 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 26:5 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 31:7 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 31:12 Error Semantic error ESE395839: A class cannot be used as a value. */
/* @@? 34:5 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 39:9 Error Semantic error ESE0371: Cannot find type 'a'. */
/* @@? 39:11 Error Syntax error ESY0180: An interface member cannot have an initializer. */
