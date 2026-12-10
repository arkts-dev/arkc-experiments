/**
 * Copyright (c) 2025 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the 'License');
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an 'AS IS' BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
import { Type } from "arkruntime";

class AnyTestClass {
    public isNull(obj: Any): void {
        arktest.assertEQ(obj, null);
    }

    public static isNull(obj: Any): void {
        arktest.assertEQ(obj, null);
    }

    public isRestNull(...args: Any[]): void {
        arktest.assertEQ(args[0], null);
    }

    public static isRestNull(...args: Any[]): void {
        arktest.assertEQ(args[0], null);
    }
}

function anyNullTest() {
    let ct = Type.from<AnyTestClass>();
    let obj = new AnyTestClass();
    for (const method of ct.getInstanceMethods()) {
        if (method.getName() == 'isNull') {
            method.invoke(obj, [null]);
        }

        if (method.getName() == 'isRestNull') {
            let args = [null];
            method.invoke(obj, [args]);
        }
    }
    for (const method of ct.getStaticMethods()) {
        if (method.getName() == 'isNull') {
            method.invoke([null]);
        }

        if (method.getName() == 'isRestNull') {
            let args = [null];
            method.invoke([args]);
        }
    }
}

class ObjectTestClass {
    public isNull(obj: Object): void {
        arktest.assertEQ(obj, null);
    }

    public static isNull(obj: Object): void {
        arktest.assertEQ(obj, null);
    }

    public isRestNull(...args: Object[]): void {
        console.log(args[0]);
    }

    public static isRestNull(...args: Object[]): void {
        console.log(args[0]);
    }
}

function objectNullTest() {
    let ct = Type.from<ObjectTestClass>();
    let obj = new ObjectTestClass();
    for (const method of ct.getInstanceMethods()) {
        if (method.getName() == 'isNull') {
            arktest.expectThrow(() => { method.invoke(obj, [null]) }, (e) => e instanceof TypeError);
        }

        if (method.getName() == 'isRestNull') {
            let args = [null];
            arktest.expectThrow(() => { method.invoke(obj, [args]) }, (e) => e instanceof ClassCastError)
        }
    }
    for (const method of ct.getStaticMethods()) {
        if (method.getName() == 'isNull') {
            arktest.expectThrow(() => { method.invoke([null]) }, (e) => e instanceof TypeError);
        }

        if (method.getName() == 'isRestNull') {
            let args = [null];
            arktest.expectThrow(() => { method.invoke([args]) }, (e) => e instanceof ClassCastError)
        }
    }
}

function main(): int {
    const suite = new arktest.ArkTestsuite('Method invoke');
    suite.addTest('Any for null', anyNullTest);
    suite.addTest('Object for null', objectNullTest);
    return suite.run();
}
