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

class GenericParent<T> { read(value: T): T { return value; } }
interface OrdinaryEntry { read(value: int): int }
class GenericChild extends GenericParent<int> implements OrdinaryEntry {}
function ordinary(value: OrdinaryEntry): int { return value.read(17); }

class OrdinaryParent { read(value: int): int { return value + 1; } }
interface GenericEntry<T> { read(value: T): T }
class OrdinaryChild extends OrdinaryParent implements GenericEntry<int> {}
function generic(value: GenericEntry<int>): int { return value.read(17); }

class LaterChild extends LaterParent implements GenericEntry<int> {}
class LaterParent { read(value: int) { return value + 2; } }

class TupleParent<T> { read(value: [T]): T { return value[0]; } }
interface TupleEntry { read(value: [int]): int }
class TupleChild extends TupleParent<int> implements TupleEntry {}
function tuple(value: TupleEntry): int { return value.read([19]); }

interface MethodEntry<T> { select<U>(value: T, other: U): U }
class MethodParent { select<V>(value: int, other: V): V { return other; } }
class MethodChild extends MethodParent implements MethodEntry<int> {}
function method(value: MethodEntry<int>): string { return value.select(1, "method"); }

interface Mark {}
class Token implements Mark {}
interface ObjectEntry<T extends Object> { read(value: T): int }
interface MarkerDefault<T extends Mark> extends ObjectEntry<T> { read(value: T): int { return 23; } }
class DefaultChild implements MarkerDefault<Token>, ObjectEntry<Token> {}
function marker(value: MarkerDefault<Token>): int { return value.read(new Token()); }
function objectEntry(value: ObjectEntry<Token>): int { return value.read(new Token()); }

function main() {
    arktest.assertEQ(ordinary(new GenericChild()), 17);
    arktest.assertEQ(generic(new OrdinaryChild()), 18);
    arktest.assertEQ(generic(new LaterChild()), 19);
    arktest.assertEQ(tuple(new TupleChild()), 19);
    arktest.assertEQ(method(new MethodChild()), "method");
    arktest.assertEQ(marker(new DefaultChild()), 23);
    arktest.assertEQ(objectEntry(new DefaultChild()), 23);
}
