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

function f1(a: int, ...b: int[] = 47): bool {
    console.log(a, b...);
    let x = (x instanceof A);
    return x instanceof A;
}

function f2(a?: int = 44): void {}

function f3(a: int = ): void;

function f4() {
    55 = int;
    69++
    --58
    78 = type
}

function f5(...b: int[] = 47, c?: int = 88): void {}

let x = (: int => { return 7; }

let x: number => 77
let x = new int(7);
let x = new int{8};

interface C {
    f(a: int = 0): void;
}

class A {
    f1(): void {
        async x = 9
    }

    f2() {
        this.99++;
    }
}

function f6(a: int = 9 @@): void;

function f7(a: (b: int = 0) => int): void {
}
/* @@? 16:35 Error Syntax error ESY0192: A rest parameter cannot be optional or have a default value. */
/* @@? 16:40 Error Semantic error ESE0371: Cannot find type 'bool'. */
/* @@? 17:21 Error Syntax error ESY0227: Unexpected token '...'. */
/* @@? 17:21 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 17:24 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 18:14 Error Semantic error ESE0365: Variable 'x' is accessed before initialization. */
/* @@? 22:13 Error Syntax error ESY0216: A parameter cannot have both '?' and an initializer. */
/* @@? 24:10 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 24:22 Error Syntax error ESY0128: Expected a default value after '='. */
/* @@? 27:8 Error Syntax error ESY0072: Invalid assignment target. */
/* @@? 27:10 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 28:7 Error Syntax error ESY0053: Invalid target for '++' or '--'. */
/* @@? 30:5 Error Syntax error ESY0071: Invalid operand for a prefix operator. */
/* @@? 30:8 Error Syntax error ESY0072: Invalid assignment target. */
/* @@? 33:27 Error Syntax error ESY0192: A rest parameter cannot be optional or have a default value. */
/* @@? 33:31 Error Syntax error ESY0216: A parameter cannot have both '?' and an initializer. */
/* @@? 35:10 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 35:12 Error Syntax error ESY0228: Expected ')'. */
/* @@? 35:16 Error Syntax error ESY0227: Unexpected token '=>'. */
/* @@? 37:5 Error Semantic error ESE0351: The name 'x' is already declared in this scope. */
/* @@? 37:15 Error Syntax error ESY0227: Unexpected token '=>'. */
/* @@? 37:18 Error Syntax error ESY0227: Unexpected token '77'. */
/* @@? 38:5 Error Semantic error ESE0351: The name 'x' is already declared in this scope. */
/* @@? 39:5 Error Semantic error ESE0351: The name 'x' is already declared in this scope. */
/* @@? 39:16 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 47:15 Error Syntax error ESY0228: Expected '('. */
/* @@? 47:17 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 47:17 Error Syntax error ESY0112: Expected an identifier. */
/* @@? 48:5 Error Syntax error ESY0230: Expected '=>', got '}'. */
/* @@? 48:5 Error Syntax error ESY0227: Unexpected token '}'. */
/* @@? 48:5 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 50:10 Error Semantic error ESE0046: Argument 1 has type '(() => undefined)'. Expected 'Int|undefined'. */
/* @@? 51:13 Error Syntax error ESY0227: Unexpected token '.99'. */
/* @@? 51:16 Error Syntax error ESY0053: Invalid target for '++' or '--'. */
/* @@? 55:1 Error Syntax error ESY0227: Unexpected token 'function'. */
/* @@? 55:12 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 55:24 Error Syntax error ESY0227: Unexpected token '@@'. */
/* @@? 57:1 Error Syntax error ESY0227: Unexpected token 'function'. */
/* @@? 57:26 Error Syntax error ESY0133: A function type cannot specify a default parameter value. */
/* @@? 30:10 Error Semantic error ESE0143: Cannot resolve name 'type'. */
/* @@? 35:9 Error Semantic error ESE0395: Expected a parameter name, an optional parameter or a rest parameter. */
/* @@? 101:1 Error Syntax error ESY0230: Expected '}', got 'end of file'. */
