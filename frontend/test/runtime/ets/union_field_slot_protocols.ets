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

// Generic T remains a reference slot; concrete Int is lowered to a primitive slot.
class GenericFieldSlot<T> { value: T; constructor(value: T) { this.value = value; } }
class ConcreteFieldSlot { value: Int = 2; }
class GenericAccessorSlot<T> {
    private stored: T;
    constructor(value: T) { this.stored = value; }
    get value(): T { return this.stored; }
    set value(next: T) { this.stored = next; }
}
class ConcreteWideSlot { value: Long = 20; }
class ConcreteBooleanSlot { value: Boolean = false; }
function readWide(value: GenericFieldSlot<Long> | ConcreteWideSlot): Long { return value.value; }
function readReadonly(value: Readonly<ConcreteFieldSlot> | Readonly<GenericFieldSlot<Int>>): Int {
    return value.value;
}
function readBoolean(value: GenericFieldSlot<Boolean> | ConcreteBooleanSlot): Boolean { return value.value; }
let effects = 0;
function receiver(value: GenericFieldSlot<Int> | ConcreteFieldSlot): GenericFieldSlot<Int> | ConcreteFieldSlot {
    effects = effects * 10 + 1;
    return value;
}
function input(): Int { effects = effects * 10 + 2; return 7; }
function read(value: GenericFieldSlot<Int> | ConcreteFieldSlot): Int { return value.value; }
function write(value: GenericFieldSlot<Int> | ConcreteFieldSlot): Int { return receiver(value).value = input(); }
function accessorRead(value: GenericAccessorSlot<Int> | ConcreteFieldSlot): Int { return value.value; }
function accessorWrite(value: GenericAccessorSlot<Int> | ConcreteFieldSlot, next: Int): Int { return value.value = next; }
function update(value: GenericFieldSlot<Int> | ConcreteFieldSlot): Int { return value.value++; }
function main(): void {
    arktest.assertEQ(readReadonly(new ConcreteFieldSlot()), 2);
    arktest.assertEQ(readReadonly(new GenericFieldSlot<Int>(3)), 3);
    arktest.assertEQ(readWide(new GenericFieldSlot<Long>(10)), 10);
    arktest.assertEQ(readWide(new ConcreteWideSlot()), 20);
    arktest.assertTrue(readBoolean(new GenericFieldSlot<Boolean>(true)));
    arktest.assertFalse(readBoolean(new ConcreteBooleanSlot()));
    let generic = new GenericFieldSlot<Int>(1);
    let concrete = new ConcreteFieldSlot();
    arktest.assertEQ(read(generic), 1);
    arktest.assertEQ(read(concrete), 2);
    arktest.assertEQ(write(generic), 7);
    arktest.assertEQ(effects, 12);
    arktest.assertEQ(generic.value, 7);
    effects = 0;
    arktest.assertEQ(write(concrete), 7);
    arktest.assertEQ(effects, 12);
    arktest.assertEQ(concrete.value, 7);
    let accessor = new GenericAccessorSlot<Int>(3);
    arktest.assertEQ(accessorRead(accessor), 3);
    arktest.assertEQ(accessorRead(concrete), 7);
    arktest.assertEQ(accessorWrite(accessor, 8), 8);
    arktest.assertEQ(accessorRead(accessor), 8);
    arktest.assertEQ(accessorWrite(concrete, 9), 9);
    arktest.assertEQ(concrete.value, 9);
    arktest.assertEQ(update(generic), 7);
    arktest.assertEQ(generic.value, 8);
    arktest.assertEQ(update(concrete), 9);
    arktest.assertEQ(concrete.value, 10);
}
