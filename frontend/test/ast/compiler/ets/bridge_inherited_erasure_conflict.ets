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
class Parent<T extends A> {
    read(value: B): string { return "B"; }
    read(value: T): string { return this.consume(value); }
    consume(value: T): string { return "T"; }
}
interface Entry { read(value: B): string; }
class Reader extends Parent<Other> implements Entry {
    consume(value: Other): string { return "Other"; }
}
function throughInterface(value: Entry): string { return value.read(new B()); }
function main(): void {
    const reader = new Reader();
    arktest.assertEQ(reader.read(new B()), "B");
    arktest.assertEQ(throughInterface(reader), "B");
}

/* @@? 25:7 Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'Parent<Other>'. */
