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

let a = new null()
new null()
new undefined(1, "123")
new never()
new []()

type A = undefined | null | int
new A()
type B = Object | string
new B
WeakSet [12] = new undefined()

// Each rejected construction retains its own diagnostic.



/* @@? 16:9 Error Semantic error ESE0290: Cannot construct a value of type 'null'. */
/* @@? 17:1 Error Semantic error ESE0290: Cannot construct a value of type 'null'. */
/* @@? 18:1 Error Semantic error ESE0290: Cannot construct a value of type 'undefined'. */
/* @@? 19:1 Error Semantic error ESE0290: Cannot construct a value of type 'never'. */
/* @@? 20:1 Error Semantic error ESE0292: This expression is not constructible. */
/* @@? 23:1 Error Semantic error ESE0300: Cannot construct a value of this union type. */
/* @@? 26:1 Error Semantic error ESE395839: A class cannot be used as a value. */

/* @@? 26:16 Error Semantic error ESE0290: Cannot construct a value of type 'undefined'. */
/* @@? 25:1 Error Semantic error ESE0300: Cannot construct a value of this union type. */
