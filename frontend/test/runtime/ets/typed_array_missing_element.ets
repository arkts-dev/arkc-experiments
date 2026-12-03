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

function expectMissing(read: () => void): void {
    arktest.expectThrow(read, (error: Error) => error instanceof NullPointerError);
}

function main(): void {
    const ints: FixedArray<int | undefined> = [17, undefined];
    const doubles: FixedArray<number | undefined> = [1.5, undefined];
    const bigs: FixedArray<bigint | undefined> = [3n, undefined];
    expectMissing(() => { new Int32Array(ints); });
    expectMissing(() => { new Uint8ClampedArray(doubles); });
    expectMissing(() => { new Float64Array(doubles); });
    expectMissing(() => { new BigInt64Array(bigs); });
    expectMissing(() => { new BigUint64Array(bigs); });

    const integers = new Int32Array(2);
    expectMissing(() => { integers.set(ints, 0); });
    const floats = new Float64Array(2);
    expectMissing(() => { floats.set(doubles); });
    const unsigned = new BigUint64Array(2);
    expectMissing(() => { unsigned.set(bigs); });
    // @SuppressWarnings("W369037")
    const dense = bigs as FixedArray<bigint>;
    expectMissing(() => { BigUint64Array.from(dense); });
    expectMissing(() => { BigInt64Array.of(...dense); });

    ints[1] = -4;
    doubles[1] = 2.75;
    bigs[1] = 9n;
    integers.set(ints, 0);
    floats.set(doubles);
    arktest.assertEQ(integers[1], -4);
    arktest.assertEQ(floats[1], 2.75);
    arktest.assertEQ(BigUint64Array.from(dense)[1], 9n);
}
