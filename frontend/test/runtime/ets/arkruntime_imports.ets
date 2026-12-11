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

import { Type as RuntimeType, BootLinker, Coroutine, coroutine, Linker, getBootLinker, reflect } from "arkruntime";
import { CoroutineExtras as __es2panda_internal__arkruntime_import_alias_Box } from "arkruntime/debug";
import { memory } from "arkruntime/unsafe";

class Type {
    static from<T>(): int { return 73; }
    value: int = 42;
}

function main(): void {
    arktest.assertEQ(Type.from<string>(), 73);
    const value = new Type();
    const type = RuntimeType.from<Type>();
    arktest.assertTrue(type === RuntimeType.of(value));
    arktest.assertTrue(RuntimeType.from<RuntimeType>() === RuntimeType.of(type));
    const fields = reflect.getInstanceFieldsRecursive(type);
    arktest.assertEQ(fields[0].getValue(value), 42);
    const boot: Linker = getBootLinker();
    arktest.assertTrue(boot === BootLinker.instance);
    arktest.assertTrue(boot.loadClass("arkruntime.Type") === RuntimeType.from<RuntimeType>());
    arktest.assertTrue(RuntimeType.of(coroutine) === RuntimeType.from<Coroutine>());
    arktest.assertTrue(__es2panda_internal__arkruntime_import_alias_Box.isMainWorker());
    let captured = "before";
    const read = (): string => captured;
    captured = "after";
    arktest.assertEQ(read(), "after");
    // Moving the API must not relax its existing boot-context restriction.
    arktest.expectThrow(() => { memory.getStringSizeInBytes("abc"); },
        (e) => e instanceof IllegalStateError);
}
