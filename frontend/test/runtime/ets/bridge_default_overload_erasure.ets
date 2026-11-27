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
interface Entry<T extends A> {
    read(value: B): string { return "B"; }
    read(value: T): string { return this.consume(value); }
    consume(value: T): string;
}
class Reader implements Entry<Other> {
    consume(value: Other): string { return "Other"; }
}

// Declaration order and another interface in the hierarchy must not change
// which source default implements either applied method contract.
interface ReverseEntry<T extends A> {
    read(value: T): string { return this.consume(value); }
    read(value: B): string { return "reverse B"; }
    consume(value: T): string;
}
interface InheritedEntry extends ReverseEntry<Other> {}
class ReverseReader implements InheritedEntry {
    consume(value: Other): string { return "reverse Other"; }
}

function throughInterface(value: Entry<Other>): string { return value.read(new B()); }
function throughOther(value: Entry<Other>): string { return value.read(new Other()); }
function throughReverse(value: ReverseEntry<Other>): string { return value.read(new B()); }
function throughInherited(value: InheritedEntry): string { return value.read(new Other()); }
function main(): void {
    const reader = new Reader();
    arktest.assertEQ(reader.read(new B()), "B");
    arktest.assertEQ(throughInterface(reader), "B");
    arktest.assertEQ(reader.read(new Other()), "Other");
    arktest.assertEQ(throughOther(reader), "Other");
    const reverse = new ReverseReader();
    arktest.assertEQ(reverse.read(new B()), "reverse B");
    arktest.assertEQ(throughReverse(reverse), "reverse B");
    arktest.assertEQ(reverse.read(new Other()), "reverse Other");
    arktest.assertEQ(throughInherited(reverse), "reverse Other");
}
