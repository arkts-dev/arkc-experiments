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

module conditional_checked_sequence;

let order = 0;

function record(digit: int, value: int): int {
    order = order * 10 + digit;
    return value;
}

class Value {
    amount: int;

    constructor(amount: int) {
        this.amount = amount;
    }
}

function test(fail: boolean): Value {
    record(1, 0);
    if (fail) {
        throw new Error("condition");
    }
    return new Value(7);
}

function fromConditional(fail: boolean): int {
    let value: Value | null = null;
    let absent: null = null;
    try {
        return (value = test(fail)) !== null
            ? record(2, value.amount)
            : absent?.missing();
    } catch (error) {
        return record(3, -1);
    } finally {
        record(4, 0);
    }
}

function selectedClosure(input: int): () => int {
    return test(false) !== null ? (): int => {
        const local = input + 1;
        return record(5, local);
    } : (): int => record(9, -1);
}

class Result {
    amount: int = 0;
}

function fromObject(): int {
    const result: Result = { amount: test(false) !== null ? record(6, 23) : record(9, -1) };
    return result.amount;
}

function main(): void {
    arktest.assertEQ(fromConditional(false), 7);
    arktest.assertEQ(order, 124);
    order = 0;
    arktest.assertEQ(fromConditional(true), -1);
    arktest.assertEQ(order, 134);
    order = 0;
    const callback = selectedClosure(8);
    arktest.assertEQ(order, 1);
    arktest.assertEQ(callback(), 9);
    arktest.assertEQ(order, 15);
    order = 0;
    arktest.assertEQ(fromObject(), 23);
    arktest.assertEQ(order, 16);
}
