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

// Caller declarations retain the actual implementation hierarchy and headers.
// Their bodies were compiled using contract-view, not the current contracts.
import { Base, Derived, A, B1, B2, D2, E4, E6, F6, K4, R11, R12 } from "@proxy/interfaces";

export class AImpl implements A {
    constructor();
    foo(x: Base): double;
    foo(x: number): double;
}
export class AImplChild extends AImpl {
    constructor();
    foo(x: Object): double;
}
export class EImpl implements E4, E6 {
    constructor();
    foo(x: Object): double;
    foo(x: char): double;
}
export class KImpl implements K4 {
    constructor();
    a: Int;
    c: Int;
    foo(a: Int): Int;
    foo(a: Base): Int;
}

export class B1Impl implements B1 {
    constructor();
    foo(x: Base): double;
}

export class B2Impl extends B1Impl implements B2 {
    constructor();
    foo(x: Base): double;
}

export class DImpl implements D2 {
    constructor();
    goo(x: Derived): Derived;
}

export class FImpl implements F6 {
    constructor();
    i: Int;
    goo(x: Derived): Derived;
}

export class RImpl1 implements R11 {
    constructor();
    a?: Int;
    b?: Number;
}

export class RImpl2 implements R12 {
    constructor();
    a?: Int;
    b?: Number;
}
