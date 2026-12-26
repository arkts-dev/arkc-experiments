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

import { reflect } from "arkruntime";

export interface MyInterface2 {
    foo(value: int): int
    foo(value: object): double
}

export function testMyInterface(proxy: reflect.Proxy): void {
    const proxyObj = proxy as MyInterface2
    // The target implements foo(Derived), but the proxy must forward this
    // distinct foo(Object) entry to the handler with MyInterface2 as owner.
    const errorcheck = (e: Throwable) => {
        return (e instanceof TypeError)
            && e.message === "Object type [myinterface.MyInterfaceImpl] is not compatible with method owner type [myinterface2.MyInterface2]"
    }
    arktest.expectThrow(() => { proxyObj.foo(new Object()) }, errorcheck)
}
