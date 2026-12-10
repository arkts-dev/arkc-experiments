/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

import { LinkerClassNotFoundError, Type, getBootLinker } from "arkruntime";

function cname(name: string) { return "runtime_linker." + name }

class Other {
    static getCallerOfItself() {
        return Type.current();
    }
}

class A { }
class B extends A { }
interface I { }

let LoadTarget_init = false;
class LoadTarget {
    private static s = (() => { LoadTarget_init = true; return 1; })();
}

let InitializeTarget_init = false;
class InitializeTarget {
    private static s = (() => { InitializeTarget_init = true; return 1; })();
}

let CreateInstanceTarget_init = false;
class CreateInstanceTarget {
    static s = (() => { CreateInstanceTarget_init = true; return 1; })();
}

let HasNoDefaultConstructor_init = false;
class HasNoDefaultConstructor {
    private static s = (() => { HasNoDefaultConstructor_init = true; return 1; })();
    constructor(x: int) { this.x = x }
    x: int
}

class Test {
    static testRoots() {
        let obj = new Object();
        let objCls = Type.of(obj);
        let clsCls = Type.of(objCls);
        arktest.assertEQ(Type.of(clsCls), clsCls);
        arktest.assertEQ(objCls.getSuper(), undefined, "std.core.Object must have no super class");
        arktest.assertEQ(clsCls.getSuper(), objCls, "arkruntime.Type must extend std.core.Object");
    }

    static testClassProps() {
        const objcls = Type.of(new Object());
        const acls = Type.of(new A());
        const bcls = Type.of(new B());
        arktest.assertEQ(objcls.getName(), "std.core.Object");
        arktest.assertEQ(objcls.getSuper(), undefined);
        arktest.assertEQ(acls.getName(), cname("A"));
        arktest.assertEQ(acls.getSuper(), objcls);
        arktest.assertEQ(bcls.getName(), cname("B"));
        arktest.assertEQ(bcls.getSuper(), acls);
    }

    static testCaller() {
        let caller = Type.ofCaller();
        arktest.assertNE(caller, undefined);
        arktest.assertEQ(caller!.getName(), cname("Test"));
        arktest.assertNE(Other.getCallerOfItself(), caller);
    }

    static testRuntimeLinkerProperties() {
        // Check all booted Class refer to the same RuntimeLinker
        let objectLinker = Type.of(new Object()).getLinker();
        arktest.assertNE(objectLinker, undefined);
        arktest.assertEQ(objectLinker, getBootLinker());
        let doubleLinker = Type.of(new Double(1.0)).getLinker();
        arktest.assertEQ(objectLinker, doubleLinker);
        // Check idempotence
        let objectLinker2 = Type.of(new Object()).getLinker();
        arktest.assertEQ(objectLinker, objectLinker2);
    }

    static testLoadClass() {
        let linker = Type.ofCaller()!.getLinker();
        let clsName = cname("LoadTarget");

        arktest.assertFalse(LoadTarget_init, "LoadTarget class must be lazily initialized");
        let cls = linker.loadClass(clsName, false);
        arktest.assertEQ(cls.getName(), clsName);
        arktest.assertFalse(LoadTarget_init, "LoadTarget class must be loaded without initialization");

        let cls2 = linker.loadClass(clsName, true);
        arktest.assertTrue(LoadTarget_init, "already loaded LoadTarget class must be initialized");
        arktest.assertEQ(cls2, cls);

        arktest.expectThrow(() => { linker.loadClass(cname("does.not.exist"), false) },
            (e) => e instanceof LinkerClassNotFoundError
        );
    }

    static testInitialize() {
        let linker = Type.ofCaller()!.getLinker();
        let clsName = cname("InitializeTarget");

        arktest.assertFalse(InitializeTarget_init, "InitializeTarget class must be lazily initialized");
        let cls = linker.loadClass(clsName, false);
        arktest.assertFalse(InitializeTarget_init, "InitializeTarget class must be loaded without initialization");
        cls.initialize();
        arktest.assertTrue(InitializeTarget_init, "InitializeTarget class must be initialized explicitly");
    }

    static testCreateInstance() {
        let linker = Type.ofCaller()!.getLinker();

        let acls = Type.of(new A());
        arktest.assertEQ(Type.of(acls.createInstance()), acls);

        arktest.assertFalse(CreateInstanceTarget_init, "CreateInstanceTarget class must be lazily initialized");
        linker.loadClass(cname("CreateInstanceTarget"), false).createInstance();
        arktest.assertTrue(CreateInstanceTarget_init, "CreateInstanceTarget class must be initialized after first instantiation");

        arktest.expectThrow(() => { linker.loadClass(cname("I"), false).createInstance() },
            (e) => e instanceof Error
        );
        arktest.assertFalse(HasNoDefaultConstructor_init);
        arktest.expectThrow(() => { linker.loadClass(cname("HasNoDefaultConstructor"), false).createInstance() },
            (e) => e instanceof Error
        );
        arktest.assertFalse(HasNoDefaultConstructor_init);
    }

    static test() {
        Test.testClassProps();
        Test.testRoots();
        Test.testCaller();
        Test.testRuntimeLinkerProperties();
        Test.testLoadClass();
        Test.testInitialize();
        Test.testCreateInstance();
    }
}

function main() {
    Test.test();
}
