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

interface Entry { read<T, U extends T>(value: U): U }
class Parent {
    read<A, B extends A>(value: B): B { return value; }
}
class Child extends Parent implements Entry {}
class Local implements Entry {
    read<A, B extends A>(value: B): B { return value; }
}
function read(value: Entry): string { return value.read<Object, string>("bound"); }

interface Restricted { read<T extends string>(value: T): T }
class General implements Restricted {
    read<A>(value: A): A { return value; }
}
function restricted(value: Restricted): string { return value.read<string>("broader"); }

function main() {
    arktest.assertEQ(read(new Child()), "bound");
    arktest.assertEQ(read(new Local()), "bound");
    arktest.assertEQ(restricted(new General()), "broader");
}
