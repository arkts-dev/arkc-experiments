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

function main() {
    const numbers: number[] = [1, 2];
    const strings: string[] = ['a', 'b'];
    const rows = new Array<number[] | string[]>(numbers, strings);
    arktest.assertEQ(rows.length, 2);
    arktest.assertEQ(rows[0][1] + "", numbers[1] + "");
    arktest.assertEQ(rows[1][0] + "", "a");

    const numericMatrix: number[][] = [[1, 2], [3, 4]];
    const stringMatrix: string[][] = [['a', 'b'], ['c', 'd']];
    const matrices = new Array<number[][] | string[][]>(numericMatrix, stringMatrix);
    arktest.assertEQ(matrices.length, 2);
    arktest.assertEQ(matrices[0][1][0] + "", numericMatrix[1][0] + "");
    arktest.assertEQ(matrices[1][0][1] + "", "b");
}
