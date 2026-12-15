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

class Tuple2 {}
enum E { V = 7 }

function choose(x: [int]): int { return 1; }
function choose(x: [int, int]): int { return 2; }
function read(x: [int] | [string, int]): int | string { return x[0]; }

function store(x: [int] | [int, int], value: int): int {
    x[0] = value;
    return x[0];
}

function storePair(x: [int, string] | [int, int]): void { x[0] = 9; }

function castToShorter(input: Object): void {
    try {
        input as [int];
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

function main(): void {
    const one: [int] = [1];
    const pair: [int, int] = [1, 2];
    const mixed: [string, int] = ["a", 3];
    const [head] = pair;
    arktest.assertEQ(head, 1);
    castToShorter(pair);
    const array: int[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];
    arktest.assertEQ(array.length, 16);
    arktest.assertEQ(choose(pair), 2);
    arktest.assertEQ(choose([1, 2]), 2);
    arktest.assertFalse((pair as Object) instanceof Tuple2);
    arktest.assertEQ(read(one), 1);
    arktest.assertEQ(read(mixed), "a");
    arktest.assertEQ(store(one, 5), 5);
    arktest.assertEQ(one[0], 5);
    arktest.assertEQ(store(pair, 6), 6);
    arktest.assertEQ(pair[0], 6);
    storePair(pair);
    arktest.assertEQ(pair[0], 9);

    const asNumber: [int, int, int] = [...pair, E.V];
    const asObject: [int, int, Object] = [...pair, E.V];
    arktest.assertEQ(asNumber[2], 7);
    arktest.assertTrue(asObject[2] instanceof E);
}
