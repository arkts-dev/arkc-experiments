/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

class A {
    private base: int;

    constructor(base: int) {
        this.base = base;
    }

    add(value?: int): int {
        return this.base + (value ?? 0);
    }

    lambda = (value: int = 2): int => this.base * value;

    static multiply(value: int, factor: int = 3): int {
        return value * factor;
    }
}

interface Summable {
    sum(...values: int[]): int;
}

class Sum implements Summable {
    sum(...values: int[]): int {
        let result = 0;
        for (const value of values) {
            result += value;
        }
        return result;
    }
}

function twice(value: int): int {
    return value * 2;
}

function checkOptionalCall(a: A): void {
    const add = a.add;
    arktest.assertEQ(a.add(), 4);
    arktest.assertEQ(add(3), 7);
    arktest.assertEQ((add as Function).unsafeCall(undefined) as int, 4);
}

function checkDefaultCalls(a: A): void {
    const lambda = a.lambda;
    const multiply = A.multiply;
    arktest.assertEQ(lambda(), 8);
    arktest.assertEQ(a.lambda(3), 12);
    arktest.assertEQ(A.multiply(4), 12);
    arktest.assertEQ(multiply(4, 2), 8);
}

function checkRestCalls(summable: Summable): void {
    const sum = summable.sum;
    arktest.assertEQ(summable.sum(), 0);
    arktest.assertEQ(sum(2, 3, 5), 10);
    arktest.assertEQ((sum as Function).unsafeCall(2, 3, 5) as int, 10);
}

function main(): void {
    const a = new A(4);
    checkOptionalCall(a);
    checkDefaultCalls(a);
    checkRestCalls(new Sum());

    const f: Function = twice;
    const alias = f;
    arktest.assertEQ(alias.unsafeCall(7) as int, 14);
    arktest.assertEQ(((() => 19) as Function).unsafeCall() as int, 19);
}
