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

function install<P, V>(cache: FixedArray<Object | undefined>, value: V): (arg: P) => V {
    return (cache[0] ?? (cache[0] = (arg: P): V => value))! as (arg: P) => V;
}

class Item {
    value: int = 9;
}

class Property {
    stored: Object = new Object();
    writes: int = 0;
    get value(): Object { return this.stored; }
    set value(next: Object) {
        this.writes++;
        this.stored = next;
    }
}

function one(): int { return 1; }

function main(): void {
    const cache: FixedArray<Object | undefined> = [undefined];
    const read = install<int, string>(cache, "first");
    arktest.assertEQ(read(1), "first");
    arktest.assertEQ(install<int, string>(cache, "second")(2), "first");

    const objects: FixedArray<Object> = [new Object()];
    arktest.assertEQ((objects[0] = 41) + 1, 42);
    arktest.assertEQ((objects[0] = "abc").length, 3);
    arktest.assertFalse(objects[0] = false);
    arktest.assertEQ((objects[0] = new Item()).value, 9);

    const wide: FixedArray<long> = [0];
    arktest.assertEQ((wide[0] = one()) + (4294967296 as long), 4294967297 as long);
    const bytes: FixedArray<byte> = [0];
    arktest.assertEQ((bytes[0] = 127) + 1, 128);

    const array: Array<Object> = [new Object()];
    arktest.assertEQ((array[0] = 41) + 1, 42);
    arktest.assertEQ((array[0] = "abc").length, 3);

    const property = new Property();
    arktest.assertEQ((property.value = 41) + 1, 42);
    arktest.assertEQ((property.value = "abc").length, 3);
    arktest.assertEQ(property.writes, 2);
}
