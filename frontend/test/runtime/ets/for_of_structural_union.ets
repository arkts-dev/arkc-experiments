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

class Cursor implements Iterator<string> {
    private value: string;
    private consumed = false;
    constructor(value: string) { this.value = value; }
    next(): IteratorResult<string> {
        if (this.consumed) { return new IteratorResult<string>(true, undefined); }
        this.consumed = true;
        return new IteratorResult<string>(false, this.value);
    }
}
class A { $_iterator(): Iterator<string> { return new Cursor("a"); } }
class B { $_iterator(): Iterator<string> { return new Cursor("bc"); } }
function count(values: A | B): int {
    let length = 0;
    for (let value of values) { length += value.length; }
    return length;
}
function nominal<T extends Array<int> | Array<string>>(values: T): string {
    let result = "";
    for (let value of values) { result += value.toString(); }
    return result;
}
class Numbers { $_iterator(): Iterator<int> { return [5].values(); } }

function join(values: A | Numbers | Array<string> | Array<int>): string {
    let result = "";
    for (const value of values) { result += value.toString(); }
    return result;
}

function total(values: A | ValueArray<int>): int {
    let result = 0;
    outer: for (const value of values) {
        try {
            if (value instanceof string) {
                result += value.length;
                continue outer;
            }
            result += value;
        } finally {
            result++;
        }
    }
    return result;
}

function main(): void {
    arktest.assertEQ(total(new A()), 2);
    const numbers: ValueArray<int> = [2, 3];
    arktest.assertEQ(total(numbers), 7);
    arktest.assertEQ(count(new A()), 1);
    arktest.assertEQ(count(new B()), 2);
    arktest.assertEQ(join(new A()), "a");
    arktest.assertEQ(join(new Numbers()), "5");
    arktest.assertEQ(join(new Array<string>("one", "two")), "onetwo");
    arktest.assertEQ(join(new Array<int>(1, 2)), "12");
    arktest.assertEQ(nominal<Array<int>>([1, 2]), "12");
    arktest.assertEQ(nominal<Array<string>>(["a", "bc"]), "abc");
}
