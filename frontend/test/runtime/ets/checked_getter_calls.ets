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

module checked_getter_calls

let events = "";
class Holder<T> {
    value: T;
    constructor(value: T) { this.value = value; }
    $_get(index: int): T { events += "b"; return this.value; }
}

class Child<T> extends Holder<T> {
    constructor(value: T) { super(value); }
    $_get(index: int): T { events += "v"; return this.value; }
    throughSuper(): T { return super[key()]; }
    throughClosure(): T {
        const read = (): T => super[key()];
        return read();
    }
}

get current<T>(this: Holder<T>): T { events += "g"; return this.value; }

function holder(): Holder<string> { events += "r"; return new Child<string>("value"); }
function key(): int { events += "k"; return 0; }
function readIndex(value: Holder<string>): string { return value[0]; }
function readExtension(value: Holder<string>): string { return value.current; }
function discardIndex(value: Holder<Int>): void { value[0]; }
function discardExtension(value: Holder<Int>): void { value.current; }
function nullable(value: Holder<string> | undefined): string | undefined { return value?.[key()]; }
function nullableExtension(value: Holder<string> | undefined): string | undefined { return value?.current; }

enum Color { Red, Blue }
class Indexed {
    value: int = 0;
    $_get(index: int): int { return this.value + index; }
    $_set(index: int, value: int): void { this.value = index + value; }
}

function store(xs: Indexed, value: int): void { xs[Color.Blue] = value; }
function load(xs: Indexed): int { return xs[Color.Blue]; }

function enumKey(): Color { events += "e"; return Color.Blue; }

function main(): void {
    arktest.assertEQ(holder()[key()], "value");
    arktest.assertEQ(holder().current, "value");
    arktest.assertEQ(new Child<string>("super").throughSuper(), "super");
    arktest.assertEQ(new Child<string>("closure").throughClosure(), "closure");
    arktest.assertEQ(Color[enumKey()], "Blue");
    arktest.assertEQ(events, "rkvrgkbkbe");
    arktest.assertEQ(nullable(undefined), undefined);
    arktest.assertEQ(nullableExtension(undefined), undefined);
    arktest.assertEQ(events, "rkvrgkbkbe");

    const good = new Holder<string>("value");
    arktest.assertEQ(readIndex(good), "value");
    arktest.assertEQ(readExtension(good), "value");
    arktest.assertEQ(nullable(good), "value");
    arktest.assertEQ(nullableExtension(good), "value");

    const xs = new Indexed();
    store(xs, 7);
    arktest.assertEQ(load(xs), 9);

    const erased = good as Holder<Int>;
    arktest.expectThrow(() => { discardIndex(erased); }, (error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { discardExtension(erased); }, (error) => error instanceof ClassCastError);
}
