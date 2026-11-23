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

class GenericMethodSlot<T> {
    get(value: T): T { return value; }
    choose<U>(value: T, witness: U): T { return value; }
    defaulted<U = String>(value: T): T { return value; }
    consume(value: T): void { effects = effects * 10 + 3; }
}
class ConcreteMethodSlot {
    get(value: Int): Int { return value; }
    choose<U>(value: Int, witness: U): Int { return value; }
    defaulted<U = String>(value: Int): Int { return value; }
    consume(value: Int): void { effects = effects * 10 + 3; }
}
let effects = 0;
function receiver(value: GenericMethodSlot<Int> | ConcreteMethodSlot): GenericMethodSlot<Int> | ConcreteMethodSlot {
    effects = effects * 10 + 1;
    return value;
}
function input(): Int { effects = effects * 10 + 2; return 7; }
function read(value: GenericMethodSlot<Int> | ConcreteMethodSlot): Int { return receiver(value).get(input()); }
function inferred(value: GenericMethodSlot<Int> | ConcreteMethodSlot): Int { return value.choose(8, "inferred"); }
function explicit(value: GenericMethodSlot<Int> | ConcreteMethodSlot): Int { return value.choose<String>(9, "explicit"); }
function consume(value: GenericMethodSlot<Int> | ConcreteMethodSlot): void { receiver(value).consume(input()); }
function main(): void {
    let generic = new GenericMethodSlot<Int>();
    let concrete = new ConcreteMethodSlot();
    arktest.assertEQ(read(generic), 7);
    arktest.assertEQ(effects, 12);
    effects = 0;
    arktest.assertEQ(read(concrete), 7);
    arktest.assertEQ(effects, 12);
    arktest.assertEQ(inferred(generic), 8);
    arktest.assertEQ(inferred(concrete), 8);
    arktest.assertEQ(explicit(generic), 9);
    arktest.assertEQ(explicit(concrete), 9);
    arktest.assertEQ(genericDefault(generic), 10);
    arktest.assertEQ(genericDefault(concrete), 10);
    effects = 0;
    consume(generic);
    arktest.assertEQ(effects, 123);
    effects = 0;
    consume(concrete);
    arktest.assertEQ(effects, 123);
}

function genericDefault(value: GenericMethodSlot<Int> | ConcreteMethodSlot): Int { return value.defaulted(10); }
