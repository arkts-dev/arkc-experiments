/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function ArrayIndexBounds(): void {
    let arr: Array<number> = [1, 2, 3]
    arktest.assertEQ(arr[1], 2)
    arktest.expectThrow(() => { arr.at(4) }, (e: Error) => e instanceof RangeError)
}

function TypedArrayIndexBounds(): void {
    let arrI8 = new Int8Array(10)
    arktest.assertNE(arrI8.at(9), undefined)
    arktest.assertEQ(arrI8.at(10), undefined)
    let arrI16 = new Int16Array(10)
    arktest.assertNE(arrI16.at(9), undefined)
    arktest.assertEQ(arrI16.at(10), undefined)
    let arrI32 = new Int32Array(10)
    arktest.assertNE(arrI32.at(9), undefined)
    arktest.assertEQ(arrI32.at(10), undefined)
    let arrBig64 = new BigInt64Array(10)
    arktest.assertNE(arrBig64.at(9), undefined)
    arktest.assertEQ(arrBig64.at(10), undefined)
    let arrF32 = new Float32Array(10)
    arktest.assertNE(arrF32.at(9), undefined)
    arktest.assertEQ(arrF32.at(10), undefined)
    let arrF64 = new Float64Array(10)
    arktest.assertNE(arrF64.at(9), undefined)
    arktest.assertEQ(arrF64.at(10), undefined)
}

function TypedUArrayIndexBounds(): void {
    let arrUC8 = new Uint8ClampedArray(10)
    arktest.assertNE(arrUC8.at(9), undefined)
    arktest.assertEQ(arrUC8.at(10), undefined)
    let arrU8 = new Uint8Array(10)
    arktest.assertNE(arrU8.at(9), undefined)
    arktest.assertEQ(arrU8.at(10), undefined)
    let arrU16 = new Uint16Array(10)
    arktest.assertNE(arrU16.at(9), undefined)
    arktest.assertEQ(arrU16.at(10), undefined)
    let arrU32 = new Uint32Array(10)
    arktest.assertNE(arrU32.at(9), undefined)
    arktest.assertEQ(arrU32.at(10), undefined)
    let arrUBig64 = new BigUint64Array(10)
    arktest.assertNE(arrUBig64.at(9), undefined)
    arktest.assertEQ(arrUBig64.at(10), undefined)
}

function main(): int {
    const suite = new arktest.ArkTestsuite("Array index bounds tests")
    suite.addTest('Index bounds for Array', ArrayIndexBounds);
    suite.addTest('Index bounds for TypedArray', TypedArrayIndexBounds);
    suite.addTest('Index bounds for TypedUArray', TypedUArrayIndexBounds);

    return suite.run()
}