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

type Loop<T, U extends Loop<T, U>> = {
    [P in T]: U[P] extends boolean ? number : string;
};

/* @@? 16:24 Error Semantic error ESE0311: Circular type alias reference */
/* @@? 16:38 Error Syntax error ESY177354: Using object literals to declare types in place is not supported. Please declare types and interfaces explicitly! */
/* @@? 17:6 Error Semantic error ESE0343: Indexed signatures are not allowed. Use arrays instead! */
/* @@? 17:8 Error Syntax error ESY0227: Unexpected token 'in'. */
/* @@? 17:12 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 17:12 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 17:13 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 17:16 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 17:17 Error Semantic error ESE0343: Indexed signatures are not allowed. Use arrays instead! */
/* @@? 17:18 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 17:20 Error Syntax error ESY0227: Unexpected token 'extends'. */
/* @@? 17:28 Error Syntax error ESY0295: boolean is a predefined type, cannot be used as an identifier */
/* @@? 17:36 Error Syntax error ESY0227: Unexpected token '?'. */
/* @@? 17:38 Error Syntax error ESY0295: number is a predefined type, cannot be used as an identifier */
/* @@? 17:45 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 17:47 Error Syntax error ESY0295: string is a predefined type, cannot be used as an identifier */
