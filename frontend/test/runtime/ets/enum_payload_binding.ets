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

enum Code { A=7, B=9 }
enum Alias { A=7 }
enum Label { A='aaa' }
function readCaptured(): int {
    let value = Code.A;
    const read = (): int => value;
    value = Code.B;
    return read();
}

let trace = 0;
class Holder {
    get value(): Code { trace = 10 * trace + 1; return Code.B; }
}
function next(): int { trace = 10 * trace + 2; return 100; }
function sum(value: int, after: int): int { return value + after; }
function defaults(value: int = new Holder().value, after: int = next()): int { return sum(value, after); }
function numeric<T extends Code>(value: T): double { return value; }
function choose(value: Code): string { return 'enum'; }
function choose(value: int): string { return 'int'; }
function same<T>(left: T, right: T): boolean { return left === right; }
class Slot<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function main(): void {
    arktest.assertEQ(defaults(), 109);
    arktest.assertEQ(trace, 12);
    arktest.assertEQ(sum(new Holder().value, next()), 109);
    arktest.assertEQ(trace, 1212);
    arktest.assertEQ(numeric<Code>(Code.A), 7.0);
    arktest.assertEQ(readCaptured(), 9);
    const nums = new FixedArray<int>(Code.B, 41);
    arktest.assertEQ(nums[Code.A], 41);
    arktest.assertEQ(Code[Code.A], "A");
    arktest.assertEQ(choose(Code.A), "enum");
    arktest.assertFalse(same<Object>(Code.A, Alias.A));
    arktest.assertFalse(same<Any>(Label.A, "aaa"));
    const erased: Any = new Slot<string>("wrong type");
    let caught = false;
    try {
        sum((erased as Slot<Code>).value, next());
    } catch (error) {
        caught = error instanceof ClassCastError;
    }
    arktest.assertTrue(caught);
    arktest.assertEQ(trace, 1212);
}
