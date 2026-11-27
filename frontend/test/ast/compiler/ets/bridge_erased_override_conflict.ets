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
class Other extends A {}
class Parent {
    read(value: B): string { return "B"; }
}
class Child<T extends A> extends Parent {
    read(value: T): string { return this.consume(value); }
    consume(value: T): string { return "T"; }
}
class Concrete extends Child<Other> {
    consume(value: Other): string { return "Other"; }
}
function throughParent(value: Parent): string { return value.read(new B()); }
function main(): void {
    arktest.assertEQ(throughParent(new Concrete()), "B");
}

/* @@? 23:9 Error Semantic error ESE293850: Method 'read' in 'Child<T>' conflicts with an inherited method at runtime. */
