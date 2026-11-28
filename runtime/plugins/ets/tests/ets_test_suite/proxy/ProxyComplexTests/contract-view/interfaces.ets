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

// Checking view for implementations compiled before these interface members:
// A1.foo(char), E1.foo(double), E4.foo(char), and K1<T>.foo(T).
// The runtime loads the complete contracts module. This view is never emitted.
export class Base {
    public value: double = 0
    constructor(v: double = 0) { this.value = v }
}

export class Derived extends Base {
    constructor(v: double = 0) { super(v) }
}

export interface A1 {
}

export interface A2 {
    foo(x: number): double
}

export interface A extends A1, A2 {
    foo(x: Derived): double { return 1.0 }
}

export interface E1 {
    foo(x: Derived): double { return 111.111 }
}

export interface E2 extends E1 {
    foo(x: Base): double
}

export interface E3 extends E2, E5 {
    foo(x: Base): double { return 333.111 } // overrides E1.foo, implements E2.foo
}

export interface E4 extends E3 {
    foo(x: int): double { return 444.111 }
}

export interface E5 extends E2 {
    foo(x: Base): double { return 555.111 } // overrides E1.foo, implements E2.foo
}

export interface E6 extends E5 {
    foo(x: Base): double
}

export interface K1<T> {
    a: Int
    c: T
}

export interface K2 extends K1<Int> {
    c: Int
    foo(a: Int): Int { return 1 }
}

export interface K3<T> {
    foo(a: T): Int { return 2 }
}

export interface K4 extends K2, K3<Base> {}
