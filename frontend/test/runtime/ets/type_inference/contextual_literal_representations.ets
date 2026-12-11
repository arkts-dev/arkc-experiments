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

class Item { value: double = 0.0; }

function includesInt(values: Array<int | double>): void {
    arktest.assertTrue(values[0] instanceof Int);
    arktest.assertTrue(values[1] instanceof Double);
}

function row(): double[] { return [1, 1.0]; }
function checkRows(rows: double[][]): void {
    arktest.assertTrue(rows[0][0] instanceof Double);
    arktest.assertTrue(rows[1][0] instanceof Double);
}
function throughTuple(pair: [double, int]): void {
    arktest.assertTrue(pair[0] instanceof Double);
    arktest.assertTrue(pair[1] instanceof Int);
}
function throughItem(item: Item): void { arktest.assertEQ(item.value, 1.0); }
function fromLambda(factory: (value: string) => Item): Item { return factory("x"); }

function sumInt(left: int, right: int): long { return left + right; }
const foldedIntSum: long = 2147483647 + 1;

function main(): void {
    arktest.assertEQ(foldedIntSum, -2147483648 as long);
    arktest.assertEQ(foldedIntSum, sumInt(2147483647, 1));
    let flat = [1, 1.0];
    let nested = [[1], [1.0]];
    includesInt(flat);
    includesInt([1, 1.0]);
    arktest.assertTrue(nested[0][0] instanceof Int);
    arktest.assertTrue(nested[1][0] instanceof Double);

    let longValues = [9007199254740993, 1.0];
    const first = longValues[0];
    arktest.assertTrue(first instanceof Long);
    if (first instanceof Long) { arktest.assertEQ(first, 9007199254740993); }

    let typed: double[][] = [[1], [1.0]];
    checkRows(typed);
    checkRows([[1], [1.0]]);
    typed = [[1], row()];
    checkRows(typed);
    throughTuple([1, 2]);
    throughItem({ value: 1 });
    arktest.assertEQ(fromLambda(s => ({ value: s.length })).value, 1.0);
}
