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
/* @@? 18:30 Error Semantic error ESE0083: A native or abstract method cannot have a body. */
/* @@? 19:21 Error Semantic error ESE0173: Access static member 'f' through class 'A'. */
/* @@? 22:12 Error Syntax error ESY0120: An access modifier must precede all other field or method modifiers. */
/* @@? 22:36 Error Semantic error ESE0047: An abstract method cannot be 'private', 'override', 'static', 'final' or 'native'. */
/* @@? 22:46 Error Semantic error ESE0083: A native or abstract method cannot have a body. */
/* @@? 26:18 Error Syntax error ESY0116: A function or method cannot be both 'async' and 'native'. */
/* @@? 26:20 Error Semantic error ESE0018: This declaration requires an explicit return type. */
/* @@? 27:20 Error Syntax error ESY0118: An abstract method cannot be 'async'. */
/* @@? 27:20 Error Semantic error ESE0019: Abstract method 'f5' requires an abstract class or interface. */
/* @@? 35:5 Error Syntax error ESY0034: A namespace or class can have only one static block. */
/* @@? 38:10 Error Syntax error ESY0115: Duplicate modifier 'abstract'. */
/* @@? 41:11 Error Syntax error ESY0221: Method '$_get' must have exactly one required parameter. */
/* @@? 41:11 Error Syntax error ESY0220: Method '$_get' cannot be 'async'. */
/* @@? 41:20 Error Semantic error ESE0001: An async function must return a 'Promise'. */
/* @@? 45:11 Error Syntax error ESY0220: Method '$_set' cannot be 'async'. */
/* @@? 45:11 Error Syntax error ESY0222: Method '$_set' must have exactly two required parameters. */
/* @@? 45:16 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 47:11 Error Syntax error ESY0220: Method '$_iterator' cannot be 'async'. */
/* @@? 47:11 Error Syntax error ESY0223: Method '$_iterator' cannot have parameters. */
/* @@? 47:31 Error Semantic error ESE0001: An async function must return a 'Promise'. */
/* @@? 52:1 Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
/* @@? 58:1 Error Syntax error ESY0104: ArkTS does not support 'declare'. Put ambient declarations in a '.d.ets' file. */
/* @@? 58:9 Error Syntax error ESY0203: At the top level, 'native' applies only to functions, getters and setters. */
/* @@? 62:9 Error Syntax error ESY0030: Access modifiers are not allowed on local classes, local interfaces or their members. */
/* @@? 61:5 Error Syntax error ESY0040: Class declarations are not allowed here. */
/* @@? 65:5 Error Syntax error ESY0040: Interface declarations are not allowed here. */
/* @@? 66:9 Error Syntax error ESY0030: Access modifiers are not allowed on local classes, local interfaces or their members. */
/* @@? 66:18 Error Syntax error ESY0032: A private interface method requires a body. */
/* @@? 67:9 Error Syntax error ESY0224: Expected an identifier, got 'static'. */
/* @@? 67:16 Error Syntax error ESY0122: Expected a member name. */
/* @@? 72:5 Error Syntax error ESY0224: Expected an identifier, got 'class'. */
/* @@? 72:13 Error Syntax error ESY0119: An interface field requires a type annotation. */
/* @@? 72:14 Error Syntax error ESY0138: Expected a type. */
/* @@? 78:8 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 78:8 Error Semantic error ESE134683: 'number' names a type and cannot be used as a value. */
/* @@? 79:1 Error Syntax error ESY0227: Unexpected token '}'. */
