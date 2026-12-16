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

import { LinkerMethodConflictError } from "arkruntime";

import * as LocalContracts from "@entry/contracts";
import * as LocalImplementation from "@entry/implementation";
import * as LocalSubclass from "@entry/subclass";
import * as LocalSubclass2 from "@entry/subclass2";

import * as Contracts from "@dep/contracts";
import * as Implementation from "@dep/implementation";

namespace test1 {
    class A1 { }

    interface I1 {
        m(x: A1): string { return "I1" }
    }

    interface I2 extends I1 {
        m(x: Object): string { return "I2" }
    }

    class C implements I2 { }

    class D extends C {
        m(x: Object): string { return "D" }
    }

    export function run(): void {
        const d = new D();
        arktest.assertEQ(d.m(new A1()), "D");
        arktest.assertEQ(d.m(new Object()), "D");
        arktest.assertEQ((d as I1).m(new A1()), "I1");
        arktest.assertEQ((d as I2).m(new A1()), "D");
    }
}

namespace test2 {
    class A1 { }

    interface I1 {
        m(x: A1): string
    }

    interface I2 extends I1 {
        m(x: A1): string { return "I2" }
    }

    interface I3 {
        m(x: A1): string { return "I3" }
    }

    class A implements I2 {
        m(x: A1): string { return "A" }
    }

    class B extends A { }

    class C extends B implements I3 { }

    export function run(): void {
        const c = new C();
        arktest.assertEQ(c.m(new A1()), "A");
        arktest.assertEQ((c as I1).m(new A1()), "A");
        arktest.assertEQ((c as I2).m(new A1()), "A");
        arktest.assertEQ((c as I3).m(new A1()), "A");
    }
}

namespace test3 {
    interface I1 {
        m(): string { return "I1" }
    }

    interface I2 {
        m(): string { return "I2" }
    }

    class A implements I1 { }

    class B extends A {
        m(): string { return "B" }
    }

    class C extends B implements I2 { }

    export function run(): void {
        const c = new C();
        arktest.assertEQ(c.m(), "B");
        arktest.assertEQ((c as I1).m(), "B");
        arktest.assertEQ((c as I2).m(), "B");
    }
}

namespace test4 {

    export function run(): void {
        const e = new LocalSubclass2.test4.E();
        arktest.assertEQ(e.m(), "E");
        arktest.assertEQ((e as LocalContracts.test4.I1).m(), "E");
        arktest.assertEQ((e as LocalContracts.test4.I2).m(), "E");
        arktest.assertEQ((e as LocalContracts.test4.I3).m(), "E");
    }
}

namespace test5 {

    export function run(): void {
        const d = new LocalSubclass.test5.D();
        arktest.assertEQ(d.m(new LocalContracts.test5.A1()), "D");
        arktest.assertEQ((d as LocalContracts.test5.I1).m(new LocalContracts.test5.A1()), "I3");
        arktest.assertEQ((d as LocalContracts.test5.I2).m(new LocalContracts.test5.A1()), "D");
        arktest.assertEQ((d as LocalContracts.test5.I3).m(new LocalContracts.test5.A1()), "I3");
    }
}

export namespace test6 {
    export function run(): void {
        const c = new Implementation.test6.C();
        arktest.expectThrow(() => { (c as Contracts.test6.I1).m(); }, (e) => e instanceof LinkerMethodConflictError);
        arktest.assertEQ((c as Contracts.test6.I2).m(), "I2");
        arktest.assertEQ((c as Contracts.test6.I3).m(), "I4");
        arktest.assertEQ((c as Contracts.test6.I4).m(), "I4");
    }
}

test1.run();
test2.run();
test3.run();
test4.run();
test5.run();
test6.run();
