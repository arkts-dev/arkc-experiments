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

interface Tagged<K, V> {}
class TextTag implements Tagged<string, TextTag> {}
class IntTag implements Tagged<int, IntTag> {}
class BoundCell<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
class Applied<T> {
    take<U extends T>(value: U): U { return value; }
    choose<U extends T, V extends U>(first: U, second: V): V { return second; }
    boxed<U extends T, V extends BoundCell<U>>(value: V): U { return value.value; }
    defaulted<U extends T = T>(value?: U): U | undefined { return value; }
    recursive<U extends Tagged<T, U>>(value: U): U { return value; }
}
class Inherited extends Applied<string> {}
interface GenericSource<T> { take<U extends T>(value: U): U; }
class ConcreteSource implements GenericSource<string> {
    take<U extends string>(value: U): U { return value; }
}
function throughProtocol(value: GenericSource<string>): string { return value.take("interface"); }
class KeyedBounds<K, V> {
    take<U extends K>(value: U): U { return value; }
}
function throughUnion(value: KeyedBounds<string, int> | KeyedBounds<string, string>): string {
    return value.take<string>("union");
}
function main() {
    const text = new Applied<string>();
    const integer = new Applied<int>();
    arktest.assertEQ(text.take<string>("explicit"), "explicit");
    arktest.assertEQ(text.take("inferred"), "inferred");
    arktest.assertEQ(integer.take<int>(17), 17);
    arktest.assertEQ(integer.take(23), 23);
    arktest.assertEQ(text.take<string>("again"), "again");
    arktest.assertEQ(text.choose<string, string>("first", "second"), "second");
    arktest.assertEQ(text.choose("first", "second"), "second");
    arktest.assertEQ(text.boxed<string, BoundCell<string>>(new BoundCell<string>("boxed")), "boxed");
    arktest.assertEQ(text.boxed(new BoundCell<string>("inferred box")), "inferred box");
    arktest.assertEQ(text.defaulted(), undefined);
    arktest.assertEQ(integer.defaulted(), undefined);
    arktest.assertEQ(text.defaulted("present"), "present");
    const textTag = new TextTag();
    const intTag = new IntTag();
    arktest.assertEQ(text.recursive<TextTag>(textTag), textTag);
    arktest.assertEQ(text.recursive(textTag), textTag);
    arktest.assertEQ(integer.recursive<IntTag>(intTag), intTag);
    arktest.assertEQ(integer.recursive(intTag), intTag);
    arktest.assertEQ(new Inherited().take<string>("inherited"), "inherited");
    arktest.assertEQ(throughProtocol(new ConcreteSource()), "interface");
    arktest.assertEQ(throughUnion(new KeyedBounds<string, int>()), "union");
    arktest.assertEQ(throughUnion(new KeyedBounds<string, string>()), "union");
}
