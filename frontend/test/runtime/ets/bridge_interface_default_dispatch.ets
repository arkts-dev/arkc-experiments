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

class A {}
class B extends A {}
class OtherInput extends A {}
interface Input<T extends A> { read(value: T): int; }
interface Specialized extends Input<B> {
    read(value: B): int { return 11; }
}
interface Other<T extends A> { read(value: T): int { return 55; } }
class Plain implements Specialized {}
class Combined extends Plain implements Other<OtherInput> {}
class Reader implements Specialized {
    read(value: B): int { return 22; }
}
class Child extends Reader {
    read(value: B): int { return 33; }
}
interface Refined extends Specialized {
    read(value: B): int { return 44; }
}
class RefinedReader implements Refined {}
class RefinedOverride implements Refined {
    read(value: B): int { return 66; }
}
interface Pending extends Specialized { read(value: B): int; }
abstract class AbstractReader implements Pending { abstract read(value: B): int; }
class ConcreteReader extends AbstractReader { read(value: B): int { return 77; } }
abstract class AbstractOverride implements Specialized { abstract read(value: B): int; }
class ConcreteOverride extends AbstractOverride { read(value: B): int { return 88; } }
class Parent<T extends A> { read(value: T): int { return 99; } }
class InheritedReader extends Parent<B> implements Specialized {}
function input(value: Input<B>): int { return value.read(new B()); }
function specialized(value: Specialized): int { return value.read(new B()); }
function other(value: Other<OtherInput>): int { return value.read(new OtherInput()); }
function main() {
    arktest.assertEQ(input(new InheritedReader()), 99);
    arktest.assertEQ(specialized(new InheritedReader()), 99);
    arktest.assertEQ(input(new Plain()), 11);
    arktest.assertEQ(specialized(new Plain()), 11);
    arktest.assertEQ(input(new Combined()), 11);
    arktest.assertEQ(specialized(new Combined()), 11);
    arktest.assertEQ(other(new Combined()), 55);
    arktest.assertEQ(input(new Reader()), 22);
    arktest.assertEQ(specialized(new Reader()), 22);
    arktest.assertEQ(input(new Child()), 33);
    arktest.assertEQ(specialized(new Child()), 33);
    arktest.assertEQ(input(new RefinedReader()), 44);
    arktest.assertEQ(specialized(new RefinedReader()), 44);
    arktest.assertEQ(input(new RefinedOverride()), 66);
    arktest.assertEQ(specialized(new RefinedOverride()), 66);
    arktest.assertEQ(input(new ConcreteReader()), 77);
    arktest.assertEQ(specialized(new ConcreteReader()), 77);
    arktest.assertEQ(input(new ConcreteOverride()), 88);
    arktest.assertEQ(specialized(new ConcreteOverride()), 88);
}
