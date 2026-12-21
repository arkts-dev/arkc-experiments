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

module typed_closure_construction

type Reader<T> = () => T;

function nested<T>(value: T): Reader<Reader<T>> {
    return (): Reader<T> => (): T => value;
}

function counter(initial: int): Reader<int> {
    let count = initial;
    const read: Reader<int> = (): int => {
        count += 1;
        return count;
    };
    count = 10;
    return read;
}

class Base {
    text: string = "base";
    read(): string { return this.text; }
}

class Child extends Base {
    override read(): string { return "child"; }
    base(): Reader<string> { return super.read; }
}

let receiverRuns = 0;
function receiver(value: Child): Child {
    receiverRuns += 1;
    return value;
}

function bound(value: Child): Reader<string> {
    return receiver(value).read;
}

function main(): void {
    const read = counter(3);
    arktest.assertEQ(read(), 11);
    arktest.assertEQ(read(), 12);
    arktest.assertEQ(nested<string>("outer")()(), "outer");

    const child = new Child();
    const ordinary = bound(child);
    const base = child.base();
    arktest.assertEQ(receiverRuns, 1);
    child.text = "updated";
    arktest.assertEQ(ordinary(), "child");
    arktest.assertEQ(base(), "updated");
    arktest.assertEQ(receiverRuns, 1);
}
