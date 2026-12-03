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

type Row = FixedArray<string | undefined>;
type Matrix = FixedArray<Row | undefined>;
class MatrixStore {
    value: Matrix;
    constructor(value: Matrix) { this.value = value; }
    copy(value: Matrix): Matrix { this.value = value; return value; }
}
function preserve<T extends Matrix>(value: T): T { return value; }
function throughObject(value: Object): Matrix { return value as Matrix; }
function hiddenNull(): Object | null { return null; }
function main(): void {
    // Erasing nullable generic slots to Object must not turn source null into
    // a value of non-null Object during checks or constant folding.
    arktest.assertFalse(hiddenNull() instanceof Object);
    let first: Row = ["first", "second"];
    let matrix: Matrix = [first];
    let store = new MatrixStore(matrix);
    let result = throughObject(preserve(store.copy(matrix)));
    arktest.assertEQ(result[0]![1], "second");
    result[0]![0] = "changed";
    arktest.assertEQ(store.value[0]![0], "changed");
    // Allocate only the outer dimension of a two-dimensional representation.
    let allocated = new FixedArray<Row | undefined>(2);
    allocated[0] = first;
    allocated[1] = ["third"];
    let row = allocated[1] as Row;
    arktest.assertEQ(row[0], "third");
}
