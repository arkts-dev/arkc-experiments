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

class A<T> {}
class B<T> {}

class C {
  foo<T, U>(...p: [A<T>, B<U>]) {}
}

(new C()).foo({v.r2/* @@ label */}
)

/* @@? 23:1 Error Semantic error ESE8745: Type parameter 'T' can not be inferred for the call to 'foo'. Specify the type argument explicitly. */
/* @@? 23:34 Error Syntax error ESY0228: Unexpected token, expected ':'. */
/* @@? 24:1 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 32:1 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 32:1 Error Syntax error ESY0016: Unexpected token. */
/* @@? 23:16 Error Semantic error ESE0073: Key in class composite should be identifier only */
