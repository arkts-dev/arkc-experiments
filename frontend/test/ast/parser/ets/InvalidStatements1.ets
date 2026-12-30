/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

export type function f(): void {
}

export type let x: number = 7

label1:
let x = 77

class A {
    let x: number = 5;
}

function f() {
    struct A {
        let x:number;
    }
    function s(): void {}
}

try
    let x: number = 89
} catch(a) {
}

try x: number;

try
    let x: number;
catch
finally {}

class A {
    let x: number = 5;
}

throw
"abc"
// there were more errors

/* @@? 16:13 Error Syntax error ESY1024135: Expected a type declaration or a list of names in braces after 'export type'. */
/* @@? 19:13 Error Syntax error ESY1024135: Expected a type declaration or a list of names in braces after 'export type'. */
/* @@? 22:1 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 22:5 Error Semantic error ESE0351: The name 'x' is already declared in this scope. */
/* @@? 25:5 Error Syntax error ESY0227: Unexpected token 'let'. */
/* @@? 28:1 Error Semantic error ESE0130: Another overload of 'f' has the same parameter types. */
/* @@? 28:1 Error Semantic error ESE71336: Exported function 'f' requires a type annotation. */
/* @@? 29:5 Error Syntax error ESY0040: Struct declarations are not allowed here. */
/* @@? 30:9 Error Syntax error ESY0227: Unexpected token 'let'. */
/* @@? 32:5 Error Syntax error ESY0135: A function declaration cannot be nested here. */
/* @@? 36:5 Error Syntax error ESY0230: Expected '{', got 'let'. */
/* @@? 40:1 Error Syntax error ESY0039: A 'try' block requires a 'catch' or 'finally' clause. */
/* @@? 40:5 Error Syntax error ESY0230: Expected '{', got 'identifier'. */
/* @@? 40:8 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 42:1 Error Syntax error ESY0039: A 'try' block requires a 'catch' or 'finally' clause. */
/* @@? 43:5 Error Syntax error ESY0230: Expected '{', got 'let'. */
/* @@? 45:9 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 47:1 Error Syntax error ESY0040: Class declarations are not allowed here. */
/* @@? 48:5 Error Syntax error ESY0227: Unexpected token 'let'. */
/* @@? 52:1 Error Syntax error ESY0172: A line break cannot follow 'throw'. */
/* @@? 76:1 Error Syntax error ESY0230: Expected '}', got 'end of file'. */
