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

class CCC {}

interface I {
    foo() : boolean;
    new() : CCC;
    enum() : int;
    await() : boolean;
    async() : number;
}


/* @@? 20:5 Error Syntax error ESY81515: Interfaces cannot declare constructor signatures. */
/* @@? 20:5 Error Syntax error ESY0224: Expected an identifier, got 'new'. */
/* @@? 20:9 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 20:11 Error Syntax error ESY0138: Expected a type. */
/* @@? 20:11 Error Syntax error ESY0228: Expected ','. */
/* @@? 21:5 Error Syntax error ESY0224: Expected an identifier, got 'enum'. */
/* @@? 21:10 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 21:12 Error Syntax error ESY0138: Expected a type. */
/* @@? 21:12 Error Syntax error ESY0228: Expected ','. */
/* @@? 22:5 Error Syntax error ESY0224: Expected an identifier, got 'await'. */
/* @@? 22:11 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 22:13 Error Syntax error ESY0138: Expected a type. */
/* @@? 22:13 Error Syntax error ESY0228: Expected ','. */
/* @@? 23:5 Error Syntax error ESY0224: Expected an identifier, got 'async'. */
/* @@? 23:11 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 23:13 Error Syntax error ESY0138: Expected a type. */
/* @@? 23:13 Error Syntax error ESY0228: Expected ','. */
