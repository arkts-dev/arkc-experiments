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

async WeakMap => ...delete const { }


/* @@? 16:1 Error Syntax error ESY0202: At the top level, 'async' applies only to functions. */
/* @@? 16:7 Error Semantic error ESE0132: Cannot infer the type of parameter 'WeakMap'. */
/* @@? 16:18 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 16:21 Error Syntax error ESY0227: Unexpected token 'delete'. */
/* @@? 16:21 Error Semantic error ESE0143: Cannot resolve name 'delete'. */
/* @@? 16:28 Error Syntax error ESY0227: Unexpected token 'const'. */
/* @@? 16:34 Error Syntax error ESY0224: Expected an identifier, got '{'. */
/* @@? 16:36 Error Syntax error ESY0227: Unexpected token '}'. */
