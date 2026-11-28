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

interface Generic<T extends Object> { read(value: T): int; }
class Reader implements Generic<string> {
    read(value: string): int { return value.length; }
}

class A {}
class B extends A {}
interface Input<T extends A> { read(value: T): int; }
interface Specialized extends Input<B> {
    read(value: B): int { return 11; }
}
class Implementation implements Specialized { read(value: B): int { return 22; } }
class Child extends Implementation { read(value: B): int { return 33; } }

function checkMethods(type: Class, parameter: Class): void {
    const methods = type.getInstanceMethods();
    arktest.assertEQ(methods.length, 1);
    arktest.assertEQ(methods[0].getName(), "read");
    arktest.assertEQ(methods[0].getParameterTypes().length, 1);
    arktest.assertEQ(methods[0].getParameterTypes()[0], parameter);
    arktest.assertTrue(type.getInstanceMethod("read")!.equals(methods[0]));
}
function generic(value: Generic<string>): int { return value.read("value"); }
function input(value: Input<B>): int { return value.read(new B()); }
function main(): void {
    checkMethods(Class.from<Reader>(), Class.from<string>());
    arktest.assertEQ(Class.from<Reader>().getInstanceMethod("read", [Class.from<Object>()]), undefined);
    arktest.assertEQ(generic(new Reader()), 5);
    const rootMethod = Class.from<Generic<string>>().getInstanceMethod("read")!;
    arktest.assertEQ(rootMethod.invoke(new Reader(), ["value"]) as int, 5);
    checkMethods(Class.from<Specialized>(), Class.from<B>());
    checkMethods(Class.from<Implementation>(), Class.from<B>());
    arktest.assertEQ(Class.from<Specialized>().getInstanceMethod("read", [Class.from<A>()]), undefined);
    arktest.assertEQ(input(new Implementation()), 22);
    arktest.assertEQ(input(new Child()), 33);
    const inputMethod = Class.from<Input<B>>().getInstanceMethod("read")!;
    arktest.assertEQ(inputMethod.invoke(new Child(), [new B()]) as int, 33);
}
