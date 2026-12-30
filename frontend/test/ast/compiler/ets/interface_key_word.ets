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
/* @@? 21:5 Error Syntax error ESY0316: The keyword 'enum' cannot be used as an identifier. */
/* @@? 22:5 Error Syntax error ESY0316: The keyword 'await' cannot be used as an identifier. */
/* @@? 23:5 Error Syntax error ESY0316: The keyword 'async' cannot be used as an identifier. */
