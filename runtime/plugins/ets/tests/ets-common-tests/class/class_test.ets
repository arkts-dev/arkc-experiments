/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Type } from "arkruntime";

const globalClassName = "class_test.ETSGLOBAL"

namespace Outer {
    export namespace Inner {
        export class C {}

        export function getNamespace(): Type {
            return Type.current()
        }
    }

    export function getNamespace(): Type {
        return Type.current()
    }
}

class Test {
    public testMethodsFromClass(): void {
        const currentClass = Type.current()
        arktest.assertNE(currentClass, undefined)
        arktest.assertEQ(currentClass.getName(), "class_test.Test")

        const callerClass = Type.ofCaller()
        arktest.assertNE(callerClass, undefined)
        arktest.assertEQ(callerClass!.getName(), globalClassName)
    }

    public testClassIsNamespace(): void {
        const innerNs = Outer.Inner.getNamespace()
        arktest.assertNE(innerNs, undefined)
        arktest.assertTrue(innerNs!.isNamespace())
        arktest.assertEQ(innerNs!.getName(), "class_test.Outer.Inner")

        const outerNs = Outer.getNamespace()
        arktest.assertNE(outerNs, undefined)
        arktest.assertTrue(outerNs!.isNamespace())
        arktest.assertEQ(outerNs!.getName(), "class_test.Outer")
    }

    private intArrayComponentType(): void {
        const ints: FixedArray<int> = [1, 2]
        const compCls = Type.of(ints).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<int>())
    }

    private longArrayComponentType(): void {
        const longs: FixedArray<long> = [1, 2]
        const compCls = Type.of(longs).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<long>())
    }

    private doubleArrayComponentType(): void {
        const doubles: FixedArray<double> = [1.0, 2.0]
        const compCls = Type.of(doubles).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<double>())
    }

    private floatArrayComponentType(): void {
        const floats: FixedArray<float> = [1.0, 2.0]
        const compCls = Type.of(floats).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<float>())
    }

    private byteArrayComponentType(): void {
        const bytes: FixedArray<byte> = [1, 2]
        const compCls = Type.of(bytes).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<byte>())
    }

    private shortArrayComponentType(): void {
        const shorts: FixedArray<short> = [1, 2]
        const compCls = Type.of(shorts).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<short>())
    }

    private charArrayComponentType(): void {
        const chars: FixedArray<char> = [c'A', c'B']
        const compCls = Type.of(chars).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<char>())
    }

    private booleanArrayComponentType(): void {
        const bools: FixedArray<boolean> = [true, false]
        const compCls = Type.of(bools).getFixedArrayComponentType()
        arktest.assertEQ(compCls, Type.from<boolean>())
    }

    public testClassGetFixedArrayComponentType(): void {
        const obj = new Object()
        const objCls = Type.of(obj)
        arktest.assertEQ(objCls.getFixedArrayComponentType(), undefined)

        this.intArrayComponentType()
        this.longArrayComponentType()
        this.doubleArrayComponentType()
        this.floatArrayComponentType()
        this.byteArrayComponentType()
        this.shortArrayComponentType()
        this.charArrayComponentType()

        const arrays: FixedArray<FixedArray<int>> = [[1], [2]]
        const arraysCompCls = Type.of(arrays).getFixedArrayComponentType()
        arktest.assertNE(arraysCompCls, undefined)
        arktest.assertNE(arraysCompCls!.getFixedArrayComponentType(), undefined)
        arktest.assertEQ(arraysCompCls!.getFixedArrayComponentType(), Type.from<int>())
    }
}

function main(): void {
    // For the test purposes these checks must be located in the entrypoint function
    const currentClass = Type.current()
    arktest.assertNE(currentClass, undefined)
    arktest.assertEQ(currentClass.getName(), globalClassName)

    // `main` is entrypoint, hence it does not have managed callers
    const callerClass = Type.ofCaller()
    arktest.assertEQ(callerClass, undefined)

    const test = new Test()
    test.testMethodsFromClass()
    test.testClassIsNamespace()
    test.testClassGetFixedArrayComponentType()
}
