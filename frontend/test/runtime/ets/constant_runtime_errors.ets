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

function main(): void {
    arktest.expectThrow(() => { let n: int = 1 / 0 }, e => e instanceof ArithmeticError)
    arktest.expectThrow(() => { let n: long = 12345678910 / 0 }, e => e instanceof ArithmeticError)
    arktest.expectThrow(() => { let n: int = 1 % 0 }, e => e instanceof ArithmeticError)
    arktest.expectThrow(() => { let n: long = 12345678910 % 0 }, e => e instanceof ArithmeticError)
    arktest.expectThrow(() => { let n = 1n / 0n }, e => e.message.includes("BigInt: division by zero"))
    arktest.assertEQ(1.0 / 0.0, Double.POSITIVE_INFINITY)

    arktest.expectThrow(() => { new int[-1](0) }, e => e instanceof NegativeArraySizeError)
    arktest.expectThrow(() => { new int[-1]((i: int) => i) }, e => e instanceof NegativeArraySizeError)
    arktest.expectThrow(() => { new FixedArray<int>(-1, 0) }, e => e instanceof NegativeArraySizeError)
    arktest.expectThrow(() => { Array.create<int>(-1, 0) }, e => e instanceof NegativeArraySizeError)
    arktest.expectThrow(() => { let x = [1, 2][2] }, e => e instanceof RangeError)
    let fixed: FixedArray<int> = [1, 2]
    arktest.expectThrow(() => { let x = fixed[-1] }, e => e instanceof ArrayIndexOutOfBoundsError)
}
