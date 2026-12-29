/**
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

class A {
    static static f(): void;
    native native f2(): void {
        console.log(f);
    }

    static private abstract static f3(): int {
        return 7
    }

    native async f4();
    async abstract f5();

    static {
        let x: number = 99
    }

    static {
        let y: number = 75
    }
}

abstract abstract class B {
    x: number = 77;

    async $_get(): int {
        return 5;
    }

    async $_set(): void;

    async $_iterator(a: int): int {
        return a + 1;
    }
}

declare namespace abc {
    class C {
        x: number = 53;
    }
}

declare native class Z {}

function s(): void {
    class C {
        private x: number;
    }

    interface I {
        private f(): void;
        static static g(): void;
    }
}

interface I1 {
    class A {}

    get color(): string {
        return "red";
    }

    x: number =
}

/* @@? 17:12 Error Syntax error ESY0115: Duplicate modifier 'static'. */
/* @@? 17:20 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 18:12 Error Syntax error ESY0115: Duplicate modifier 'native'. */
/* @@? 18:30 Error Semantic error ESE0083: Native and abstract methods cannot have a body. */
/* @@? 19:21 Error Semantic error ESE0173: Access static member 'f' through class 'A'. */
/* @@? 22:12 Error Syntax error ESY0120: Access modifier must precede field and method modifiers. */
/* @@? 22:36 Error Semantic error ESE0047: Invalid method modifier(s): an abstract method can't have private, override, static, final or native modifier. */
/* @@? 22:46 Error Semantic error ESE0083: Native and abstract methods cannot have a body. */
/* @@? 26:18 Error Syntax error ESY0116: A native method cannot be async. */
/* @@? 26:20 Error Semantic error ESE0018: Native and ambient methods require an explicit return type. */
/* @@? 27:20 Error Syntax error ESY0118: Abstract method cannot be async. */
/* @@? 27:20 Error Semantic error ESE0019: Abstract method 'f5' requires an abstract class or interface. */
/* @@? 35:5 Error Syntax error ESY0034: Only one static block is allowed in one namespace or class. */
/* @@? 38:10 Error Syntax error ESY0115: Duplicate modifier 'abstract'. */
/* @@? 41:11 Error Syntax error ESY0221: Method '$_get' must have exactly one required parameter. */
/* @@? 41:11 Error Syntax error ESY0220: Method '$_get' cannot be async. */
/* @@? 41:20 Error Semantic error ESE0001: Return type of async function must be 'Promise'. */
/* @@? 45:11 Error Syntax error ESY0220: Method '$_set' cannot be async. */
/* @@? 45:11 Error Syntax error ESY0222: Method '$_set' must have exactly two required parameters. */
/* @@? 45:16 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 47:11 Error Syntax error ESY0220: Method '$_iterator' cannot be async. */
/* @@? 47:11 Error Syntax error ESY0223: Method '$_iterator' cannot have parameters. */
/* @@? 47:31 Error Semantic error ESE0001: Return type of async function must be 'Promise'. */
/* @@? 52:1 Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@? 58:1 Error Syntax error ESY0104: The 'declare' keyword is not supported, and ambient declarations are only allowed in '.d.ets' files. */
/* @@? 58:16 Error Syntax error ESY0203: At the top level, 'native' applies only to functions. */
/* @@? 58:22 Error Semantic error ESE0018: Native and ambient methods require an explicit return type. */
/* @@? 58:24 Error Syntax error ESY0228: Unexpected token, expected '('. */
/* @@? 58:25 Error Syntax error ESY0112: Unexpected token, expected an identifier. */
/* @@? 58:25 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 58:25 Error Syntax error ESY0229: Unexpected token, expected ',' or ')'. */
/* @@? 58:25 Error Syntax error ESY0227: Unexpected token '}'. */
/* @@? 61:5 Error Syntax error ESY0040: Illegal start of CLASS expression. */
/* @@? 62:9 Error Syntax error ESY0030: Local class or interface declaration members can not have access modifies. */
/* @@? 65:5 Error Syntax error ESY0040: Illegal start of INTERFACE expression. */
/* @@? 66:9 Error Syntax error ESY0030: Local class or interface declaration members can not have access modifies. */
/* @@? 66:18 Error Syntax error ESY0032: Private interface methods must have body. */
/* @@? 67:9 Error Syntax error ESY0224: Identifier expected, got 'static'. */
/* @@? 67:16 Error Syntax error ESY0228: Unexpected token, expected ','. */
/* @@? 67:16 Error Syntax error ESY0122: Identifier expected. */
/* @@? 67:16 Error Syntax error ESY0224: Identifier expected, got 'static'. */
/* @@? 72:5 Error Syntax error ESY0224: Identifier expected, got 'class'. */
/* @@? 72:13 Error Syntax error ESY0119: Interface fields must have type annotation. */
/* @@? 72:14 Error Syntax error ESY0138: Invalid Type. */
/* @@? 78:8 Error Syntax error ESY0038: Label must be followed by a loop statement. */
/* @@? 78:8 Error Semantic error ESE0144: Type name 'number' used in the wrong context */
/* @@? 79:1 Error Syntax error ESY0227: Unexpected token '}'. */
