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

module array_shadowing;

type List<T> = std.core.Array<T>;

class Trap {
    create<T>(size: int, value: T): int[] {
        return [99];
    }
}

function fill(Array: Trap): void {
    let a: int[] = new int[2](7);
    arktest.assertEQ(a.length, 2);
    arktest.assertEQ(a[0], 7);
    arktest.assertEQ(a[1], 7);
    arktest.assertEQ(Array.create<int>(2, 7)[0], 99);
    let nested = (): int => new int[2](8)[1];
    arktest.assertEQ(nested(), 8);
}

function indexed(Array: int, std: int): void {
    let a = new int[3]((i: int): int => i + Array + std);
    arktest.assertEQ(a[2], 9);
}

function typed<Array, ReadonlyArray>(x: Array, y: ReadonlyArray): int {
    let pairs: [Array, ReadonlyArray][] = [[x, y]];
    let a: int[][] = [[pairs.length, 5]];
    let b: readonly int[] = a[0];
    let c: std.core.ReadonlyArray<int> = b;
    return c[0] + c[1];
}

function first(a: readonly std.core.Array<int>, b: readonly List<int>): int {
    return a[0] + b[0];
}

function main(): void {
    fill(new Trap());
    indexed(2, 5);
    arktest.assertEQ(typed(0, "test"), 6);
    arktest.assertEQ(first([1], [2]), 3);
}
