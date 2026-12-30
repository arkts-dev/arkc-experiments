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

interface A {
  name?: string;

  foo(): string;

  foo(a: string): string;
}

interface B extends A {
  value: string;
  foo(): string {
    return this.value;
  }
}

interface C extends B {
}


function main() {
  let b = /* @@ label1 */{name: "name", value: "value"} as B;
  let c = /* @@ label2 */{name: "name", value: "value"} as C;
}


/* @@@ label1 Error Semantic error ESE381904: The object literal must implement method 'foo(a: String): String' from 'A'. */
/* @@@ label2 Error Semantic error ESE381904: The object literal must implement method 'foo(a: String): String' from 'A'. */
/* @@? 17:3 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
