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

let myAssertEqual = (actualValue: boolean, expectValue: boolean) => {
  enum E {E1}
}

function test() {
  enum E {E1}

  if (true) {
    enum E {E1}
  }
}

class C {
  enum E {E1}

  foo(){
    enum E {E1}
  }
}

interface I{
   enum E {E1}
}


/* @@? 17:3 Error Syntax error ESY0040: Enum declarations are not allowed here. */
/* @@? 21:3 Error Syntax error ESY0040: Enum declarations are not allowed here. */
/* @@? 24:5 Error Syntax error ESY0040: Enum declarations are not allowed here. */
/* @@? 29:3 Error Syntax error ESY0233: Expected a constructor, method, accessor or property. */
/* @@? 32:5 Error Syntax error ESY0040: Enum declarations are not allowed here. */
/* @@? 37:4 Error Syntax error ESY0224: Expected an identifier, got 'enum'. */
/* @@? 37:12 Error Semantic error ESE0371: Cannot find type 'E1'. */
/* @@? 37:11 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 38:1 Error Syntax error ESY0227: Unexpected token '}'. */
