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

import { Type } from "arkruntime";

function checkPrivateRepresentation(): void {
    const key = new BigInt("8589934591");
    const map = new Map<bigint, string>();
    map.set(key, "original");
    arktest.assertEQ(Type.from<BigInt>().getInstanceField("bytes"), undefined);
    arktest.assertEQ(Type.from<BigInt>().getInstanceFields().length, 0);
    const alias = new BigInt(key);
    arktest.assertTrue(key === 8589934591n);
    arktest.assertTrue(alias === 8589934591n);
    arktest.assertEQ(map.get(8589934591n), "original");
}

function checkDeepCopyValue(): void {
    arktest.assertEQ(deepcopy(8589934591n), 8589934591n);

    const values: FixedArray<Object> = [new BigInt("-18446744073709551617")];
    const copied = deepcopy(values)!;
    arktest.assertTrue(copied !== values);
    arktest.assertTrue(copied[0] instanceof BigInt);
    arktest.assertEQ(copied[0].toString(), "-18446744073709551617");
}

function checkDigitsAndHashing(): void {
    const digits: ValueArray<int> = [-1, 1];
    const key = new BigInt(digits, 1);
    const map = new Map<bigint, string>();
    map.set(key, "original");
    digits[0] = 0;
    digits[1] = 0;
    arktest.assertTrue(key === 8589934591n);
    arktest.assertEQ(map.get(8589934591n), "original");

    const fixed: FixedArray<int> = [-1, 1, 0];
    const padded = new BigInt(fixed, 1);
    fixed[0] = 0;
    arktest.assertTrue(key === padded);
    arktest.assertEQ(map.get(padded), "original");

    const zero = new BigInt([0, 0] as ValueArray<int>, -1);
    arktest.assertTrue(zero === 0n);
    arktest.assertTrue(new BigInt([1] as ValueArray<int>, 0) === 0n);
    arktest.assertTrue(new BigInt([1] as ValueArray<int>, -5) === -1n);
    map.set(zero, "zero");
    arktest.assertEQ(map.get(-0n), "zero");
}

function checkShiftsAndConversion(): void {
    const huge = 18_446_744_073_709_551_616n;
    arktest.assertTrue((8n >> huge) === 0n);
    arktest.assertTrue((-8n >> huge) === -1n);
    arktest.assertTrue((8n << -huge) === 0n);
    arktest.assertTrue((-4294967297n >> 32n) === -2n);
    arktest.assertTrue((4294967295n << 31n) === 9223372034707292160n);

    const tooBig: double = (1n << 2048n).doubleValue();
    arktest.assertEQ(tooBig, Double.POSITIVE_INFINITY);
    const negativeTooBig = -(1n << 2048n);
    arktest.assertEQ(negativeTooBig.doubleValue(), Double.NEGATIVE_INFINITY);
    arktest.assertEQ(9007199254740993n.doubleValue(), 9007199254740992.0);
    arktest.assertEQ(9007199254740995n.doubleValue(), 9007199254740996.0);
    const maxFinite = new BigInt(Double.MAX_VALUE);
    arktest.assertEQ(maxFinite.doubleValue(), Double.MAX_VALUE);
    arktest.assertEQ((maxFinite + (1n << 970n)).doubleValue(), Double.POSITIVE_INFINITY);
}

function checkParsing(): void {
    for (const bad of ["1e", "1e+", "1e-", "0b1e2", "1__0"]) {
        arktest.expectThrow(() => { new BigInt(bad); }, (error: Error) => error.message.includes("is invalid"));
    }
    arktest.expectThrow(() => { new BigInt("1e4294967296"); },
        (error: Error) => error.message.includes("too many digits"));
    arktest.assertTrue(new BigInt(" 1_000.0e-2 ") === 10n);
    arktest.assertTrue(new BigInt("1.23E+2") === 123n);
    arktest.assertTrue(new BigInt("0e-99999999999999999999") === 0n);
    arktest.assertEQ(new BigInt("0xff_ff").toString(3), "10022220020");
    arktest.assertTrue(new BigInt("0x-ff") === -255n);
    arktest.assertTrue(new BigInt("0X-ff") === -255n);
    arktest.assertTrue(new BigInt("0b+101") === 5n);
    arktest.assertTrue(new BigInt("0o+77") === 63n);
    arktest.expectThrow(() => { new BigInt("-0xff"); });
    const n = (1n << 97n) + (1n << 63n) + 123n;
    arktest.assertEQ(n.toString(2), "1" + "0".repeat(33) + "1" + "0".repeat(56) + "1111011");
    arktest.assertEQ(n.toString(4), "2000000000000000020000000000000000000000000001323");
    const negative = -n;
    arktest.assertEQ(negative.toString(8), "-200000000001000000000000000000173");
    arktest.assertEQ(n.toString(16), "200000000800000000000007b");
    arktest.assertEQ(n.toString(32), "4000000800000000003r");
    arktest.assertEQ((1n << 65536n).toString(2), "1" + "0".repeat(65536));
}

function checkDivision(): void {
    const limb = 4294967295n;
    arktest.assertTrue((limb * limb) / limb === limb);
    const divisor = 1311768467463790320n;
    const product = (divisor * limb) + 10n;
    arktest.assertTrue(product / divisor === limb);
    arktest.assertTrue(product % divisor === 10n);
    arktest.assertTrue((-product) / divisor === -limb);
    arktest.assertTrue((-product) % divisor === -10n);
    arktest.assertTrue(product / (-divisor) === -limb);
    arktest.assertTrue(product % (-divisor) === 10n);
}

function checkTypedArrays(): void {
    const limbs: ValueArray<int> = [0, Int.MIN_VALUE, 1];
    const n = new BigInt(limbs, -1);
    limbs[1] = 0;
    // The Array overload of from() uses the native bulk conversion.
    const values: Array<bigint> = [n, -1n, 0n];
    const signed = BigInt64Array.from(values);
    arktest.assertTrue(signed[0] === -9223372036854775808n);
    arktest.assertTrue(signed[1] === -1n);
    arktest.assertTrue(signed[2] === 0n);
    const unsigned = BigUint64Array.from(values);
    arktest.assertTrue(unsigned[0] === 9223372036854775808n);
    arktest.assertTrue(unsigned[1] === 18446744073709551615n);
    arktest.assertTrue(unsigned[2] === 0n);
}

function checkUnsignedCallbacks(): void {
    const a = BigUint64Array.of(18446744073709551615n, 9223372036854775808n);
    const positive = (v: bigint, i: int, arr: BigUint64Array): boolean => v === arr[i];
    arktest.assertTrue(a.every(positive));
    arktest.assertTrue(a.some(positive));
    arktest.assertEQ(a.filter(positive).length, 2);
    arktest.assertEQ(a.find(positive), a[0]);
    arktest.assertEQ(a.findLast(positive), a[1]);
    arktest.assertEQ(a.findIndex(positive), 0);
    arktest.assertEQ(a.findLastIndex(positive), 1);
    a.forEach((v, i, arr) => { arktest.assertTrue(v === arr[i]); });
    arktest.assertEQ(a.map((v, i, arr) => v >> 1n)[0], 9223372036854775807n);
    const sum = (x: bigint, y: bigint, i: int, arr: BigUint64Array): bigint => x + y;
    const expected = 27670116110564327423n;
    arktest.assertEQ(a.reduce(sum), expected);
    arktest.assertEQ(a.reduce(sum, 0n), expected);
    arktest.assertEQ(a.reduceRight(sum), expected);
    arktest.assertEQ(a.reduceRight(sum, 0n), expected);
    arktest.assertEQ(a.values().next().value, a[0]);
    arktest.assertEQ(a.entries().next().value![1], a[0]);
    arktest.assertEQ(a.toLocaleString("en-US"), "18,446,744,073,709,551,615,9,223,372,036,854,775,808");
}

function main(): int {
    const suite = new arktest.ArkTestsuite("BigInt normalization");
    suite.addTest("Private representation and copy aliases", checkPrivateRepresentation);
    suite.addTest("Deep copy retains BigInt values", checkDeepCopyValue);
    suite.addTest("Unsigned callback values", checkUnsignedCallbacks);
    suite.addTest("Digit snapshots and VM hashing", checkDigitsAndHashing);
    suite.addTest("Shift counts and double conversion", checkShiftsAndConversion);
    suite.addTest("Exponent and radix parsing", checkParsing);
    suite.addTest("Unsigned quotient limbs and signed remainders", checkDivision);
    suite.addTest("Native typed-array wrapping", checkTypedArrays);
    return suite.run();
}
