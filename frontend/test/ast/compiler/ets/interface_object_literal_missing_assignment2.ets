/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

class A {}

interface Y {
  b: int;
}

interface Z {
  c: int;
}

interface X extends Y, Z {
  id?: string;
  nm?: number;
  a?: A;
}

function foo(x: X) {}
foo(/* @@ label */{})


/* @@@ label Error Semantic error ESE0401: Non-optional property 'c' in super type 'Z' of type 'X' is missing in object literal. */
/* @@@ label Error Semantic error ESE0401: Non-optional property 'b' in super type 'Y' of type 'X' is missing in object literal. */
/* @@? 27:3 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@? 28:3 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@? 29:3 Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
