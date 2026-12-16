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
interface Narrow<T extends B> { read(value: T): A }
interface Wide<T extends A> { read(value: T): A }
class Implementation<T extends B> implements Narrow<T>, Wide<T> {
    read(value: T): A { return value; }
}

function narrow(x: Narrow<B>, v: B): A { return x.read(v); }
function wide(x: Wide<B>, v: B): A { return x.read(v); }
function main() {
    const reader = new Implementation<B>();
    const value = new B();
    arktest.assertTrue(narrow(reader, value) === value);
    arktest.assertTrue(wide(reader, value) === value);
}
