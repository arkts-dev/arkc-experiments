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

import { AbcLinker, Linker, Type, getBootLinker, loadLibrary, loadLibraryWithPermissionCheck, reflect } from "arkruntime";

namespace unsafe {

export native function leakString(): string

export native function leakClass(): Type

export native function leakLinker(): Linker

export native function leakClassArray(): FixedArray<Type>

export native function leakByteArray(): ValueArray<byte>

export native function allocateWithUndefinedType(): Object

}

function testClass() {
    arktest.expectThrow(() => { Type.from<string>().isSubtypeOf(unsafe.leakClass()) },
        (e: Throwable): boolean => e instanceof NullPointerError)
}

class MockHandler implements reflect.InvocationHandler {
    override get(proxy: reflect.Proxy, method: reflect.InstanceMethod): Any {
        return undefined
    }

    override set(proxy: reflect.Proxy, method: reflect.InstanceMethod, value: Any): void {
    }

    override invoke(proxy: reflect.Proxy, method: reflect.InstanceMethod, args: FixedArray<Any>): Any {
        return undefined
    }
}

function testProxy() {
    const handler = new MockHandler()
    arktest.expectThrow(() => { reflect.Proxy.create(unsafe.leakLinker(), [], handler) },
        (e: Throwable): boolean => e instanceof NullPointerError)
    arktest.expectThrow(() => { reflect.Proxy.create(getBootLinker(), unsafe.leakClassArray(), handler) },
        (e: Throwable): boolean => e instanceof NullPointerError)
}

function testReflect() {
    arktest.expectThrow(() => { unsafe.allocateWithUndefinedType() },
        (e: Throwable): boolean => e instanceof NullPointerError)
}

function testRuntimeLinker() {
    const linker = new AbcLinker(undefined, [])

    arktest.expectThrow(() => { loadLibrary(unsafe.leakString()) },
        (e: Throwable): boolean => e instanceof NullPointerError)
    arktest.expectThrow(() => { loadLibraryWithPermissionCheck("test", unsafe.leakString()) },
        (e: Throwable): boolean => e instanceof NullPointerError)
    arktest.expectThrow(() => { loadLibraryWithPermissionCheck(unsafe.leakString(), "test") },
        (e: Throwable): boolean => e instanceof NullPointerError)

    arktest.expectThrow(() => { getBootLinker().findLoadedClass(unsafe.leakString()) },
        (e: Throwable): boolean => e instanceof NullPointerError)
}

function main(): int {
    loadLibrary("unsafe_lib")

    let ts = new arktest.ArkTestsuite("Reflection API null safety test")

    ts.addTest("arkruntime.Type", testClass)
    ts.addTest("arkruntime.reflect.Proxy", testProxy)
    ts.addTest("arkruntime.reflect", testReflect)
    ts.addTest("arkruntime.Linker", testRuntimeLinker)

    return ts.run();
}
