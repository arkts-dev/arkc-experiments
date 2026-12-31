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


func: readonly  (Y : object | long [] )  => [  ]

/* @@? 17:7 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 17:7 Error Semantic error ESE0143: Cannot resolve name 'readonly'. */
/* @@? 17:20 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 17:20 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 17:22 Error Syntax error ESY0227: Unexpected token 'object'. */
/* @@? 17:18 Error Semantic error ESE0143: Cannot resolve name 'Y'. */
/* @@? 17:22 Error Semantic error ESE134683: 'object' names a type and cannot be used as a value. */
/* @@? 17:36 Error Syntax error ESY15348: An element access requires an index. */
/* @@? 17:39 Error Semantic error ESE0395: Expected a parameter name, an optional parameter or a rest parameter. */
/* @@? 17:39 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 17:42 Error Syntax error ESY0227: Unexpected token '=>'. */
