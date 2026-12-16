/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

export class Base {
    public value: double = 0
    constructor(v: double = 0) { this.value = v }
}

export class Derived extends Base {
    constructor(v: double = 0) { super(v) }
}

export interface A1 {
    foo(x: char): double { return -1.1 }
}

export interface A2 {
    foo(x: number): double
}

export interface A extends A1, A2 {
    foo(x: Derived): double { return 1.0 }
}

export interface E1 {
    foo(x: Derived): double { return 111.111 }
    foo(x: double): double { return 111.222 }
}

export interface E2 extends E1 {
    foo(x: Base): double
}

export interface E3 extends E2, E5 {
    foo(x: Base): double { return 333.111 } // implements E2.foo
}

export interface E4 extends E3 {
    foo(x: int): double { return 444.111 }
    foo(x: char): double
}

export interface E5 extends E2 {
    foo(x: Base): double { return 555.111 } // implements E2.foo
}

export interface E6 extends E5 {
    foo(x: Base): double
}

export interface K1<T> {
    a: Int
    c: T
    foo(a: T): Int
}

export interface K2 extends K1<Int> {
    c: Int
    foo(a: Int): Int { return 1 }
}

export interface K3<T> {
    foo(a: T): Int { return 2 }
}

export interface K4 extends K2, K3<Base> {}

export interface B1 {
    foo(x: Base): double { return 1.1 }
}

export interface B2 {
    foo(x: Derived): double
}

export interface D1 {
    foo(x: Derived): double

    boo(x: Derived): double { return 27.1 }

    goo(x: Derived): Object { return new Base(1) }
}

export interface D2 extends D1 {
    foo(x: Base): double { return -511 }

    boo(x: Base, y: double): double { return y }

    goo(x: Derived): Base { return new Base(2) }
}

export interface F1 {
    i: Int
    foo(x: Derived): double
}

export interface F2 extends F1 {
    boo(x: Derived): double { return 27.1 }
}

export interface F3 extends F2 {
    goo(x: Derived): Object { return new Base(1) }
}

export interface F4 extends F3 {
    foo(x: Base): double { return -511 }
}

export interface F5 extends F4 {
    boo(x: Base, y: double): double { return y }
}

export interface F6 extends F5 {
    goo(x: Derived): Base { return new Base(2) }
}

export interface R1 {
    foo(): Int
    foo(a: Int): Int
    bar(): Int
}

export interface R2 extends R1 {
    foo(): Int { return 1 }
}

export interface R3 extends R1 {
    bar(): Int { return 2 }
}

export interface R4 extends R2 {
    foo(a: Int = 1): Int { return 3 }
}

export interface R5 extends R3 {
    buz(a: Int = 1): Int { return 4 }
}

export interface R6 {
    a?: Int
}

export interface R7<T> extends R6 {
    foo(a: T, b: Base): Int { return 5 }
}

export interface R8 extends R7<Double> {
    foo(a: Base): Double { return 6.0 }
}

export interface R9<T> extends R5, R8 {
    b?: Number
}

export interface R10 extends R4, R6, R9<Double> {
    bar(a: Int, b:Int = 10): Int { return 7 }
}

export interface R11 extends R10 {}

export interface R12 extends R10 {}
