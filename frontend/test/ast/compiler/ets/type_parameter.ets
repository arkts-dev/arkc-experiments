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

type foo<T  = T>

let a : foo<number> = 1;


/* @@? 16:15 Error Semantic error ESE0183: Type parameter 'T' must be declared before it is used. */
/* @@? 18:1 Error Syntax error ESY0230: Expected '=', got 'let'. */
/* @@? 18:1 Error Syntax error ESY0138: Expected a type. */
