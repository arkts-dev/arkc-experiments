/*---
Copyright (c) 2026 Huawei Device Co., Ltd.
Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
---*/

/*---
desc: >-
    An override can rename method type parameters while preserving their bounds.
---*/

class GenericBase {
    foo<T extends Object>(p: T): T { return p }
}
class GenericSub extends GenericBase {
    override foo<U extends Object>(p: U): U { return p }
}

class CovGenBase<out T> {
    get(): T { return "base" as T }
}
class CovGenSub<out T> extends CovGenBase<T> {
    override get(): T { return "sub" as T }
}

interface UnionRetBase {
    ret<T extends String, U extends Object>(): T | U
}
class UnionRetImpl implements UnionRetBase {
    ret<T extends String, U extends Object>(): T | U {
        return "ok" as T | U
    }
}

function main(): int {
    const suite = new arktest.ArkTestsuite("Override compatibility with generic constraints")

    suite.addTest("renamed parameter with matching bound", () => {
        let sub: GenericBase = new GenericSub()
        arktest.assertEQ(sub.foo<String>("hello"), "hello")
    })

    suite.addTest("override in covariant generic class hierarchy", () => {
        let b: CovGenBase<Object> = new CovGenSub<String>()
        arktest.assertEQ(b.get(), "sub")
    })

    suite.addTest("override with union return and matching constraints", () => {
        let b: UnionRetBase = new UnionRetImpl()
        let r: String | Object = b.ret<String, Object>()
        arktest.assertEQ(r.toString(), "ok")
    })

    suite.addTest("override dispatch through base reference works at runtime", () => {
        let base: GenericBase = new GenericSub()
        arktest.assertEQ(base.foo<String>("dispatched"), "dispatched")
        let derived: GenericSub = new GenericSub()
        arktest.assertEQ(derived.foo<Object>(new Object()) instanceof Object, true)
    })

    return suite.run()
}
