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


interface Marker {}
class Token implements Marker {}
interface MarkEntry<T extends Marker> { read(value: T): int }
interface ObjectEntry<T extends Object> { read(value: T): int }
class Parent {
    read(value: Object): int { return 11; }
}
class MarkChild extends Parent implements MarkEntry<Token> {
    override read(value: Token): int { return 22; }
}
class /* @@ conflict */ObjectChild extends Parent implements ObjectEntry<Token> {
    override read(value: Token): int { return 33; }
}
function throughParent(value: Parent, argument: Token): int { return value.read(argument); }
function throughMarker(value: MarkEntry<Token>, argument: Token): int { return value.read(argument); }
function throughObject(value: ObjectEntry<Token>, argument: Token): int { return value.read(argument); }
function main(): void {
    const argument = new Token();
    const marker = new MarkChild();
    arktest.assertEQ(marker.read(argument), 22);
    arktest.assertEQ(throughParent(marker, argument), 11);
    arktest.assertEQ(throughMarker(marker, argument), 11);
    const objectChild = new ObjectChild();
    arktest.assertEQ(objectChild.read(argument), 33);
    arktest.assertEQ(throughParent(objectChild, argument), 33);
    arktest.assertEQ(throughObject(objectChild, argument), 33);
}

// Runtime assertions are retained in the core multi-module fixture.
/* @@@ conflict Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'Parent'. */
