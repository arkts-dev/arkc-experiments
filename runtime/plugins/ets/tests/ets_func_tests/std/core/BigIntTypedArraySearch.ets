/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License")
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

function checkSigned() {
    const a = new BigInt64Array(4)
    a[0] = 18446744073709551616n
    a[1] = -1n
    a[2] = -9223372036854775808n
    a[3] = 9223372036854775807n
    arktest.assertEQ(a[0], 0n)
    for (const value of [18446744073709551616n, -18446744073709551616n,
        18446744073709551615n, 9223372036854775808n, -9223372036854775809n]) {
        arktest.assertFalse(a.includes(value), value.toString())
        arktest.assertEQ(a.indexOf(value), -1, value.toString())
        arktest.assertEQ(a.lastIndexOf(value), -1, value.toString())
    }
    for (let i = 0; i < a.length; i++) {
        arktest.assertTrue(a.includes(a[i]))
        arktest.assertEQ(a.indexOf(a[i]), i)
        arktest.assertEQ(a.lastIndexOf(a[i]), i)
    }
    arktest.assertFalse(a.includes(4294967296 as long))
}

function checkUnsigned() {
    const a = new BigUint64Array(4)
    a[0] = 18446744073709551616n
    a[1] = -1n
    a[2] = 9223372036854775808n
    a[3] = 9223372036854775807n
    arktest.assertEQ(a[0], 0n)
    arktest.assertEQ(a[1], 18446744073709551615n)
    for (const value of [18446744073709551616n, -18446744073709551616n,
        -1n, -9223372036854775808n, 27670116110564327423n]) {
        arktest.assertFalse(a.includes(value), value.toString())
        arktest.assertEQ(a.indexOf(value), -1, value.toString())
        arktest.assertEQ(a.lastIndexOf(value), -1, value.toString())
    }
    for (let i = 0; i < a.length; i++) {
        arktest.assertTrue(a.includes(a[i]))
        arktest.assertEQ(a.indexOf(a[i]), i)
        arktest.assertEQ(a.lastIndexOf(a[i]), i)
    }
    arktest.assertFalse(a.includes(4294967296 as long))
    arktest.assertEQ(a.indexOf(-1), -1)
    arktest.assertEQ(a.lastIndexOf(-1), -1)
}

class ReportingDetachedBuffer extends ArrayBuffer {
    constructor() { super(8) }
    override get detached(): boolean { return true }
}

function checkBufferSubclass() {
    const buffer = new ReportingDetachedBuffer()
    const signed = new BigInt64Array(buffer)
    const unsigned = new BigUint64Array(buffer)
    arktest.assertTrue(signed.includes(0n))
    arktest.assertEQ(signed.indexOf(0n), 0)
    arktest.assertEQ(signed.lastIndexOf(0n), 0)
    arktest.assertTrue(unsigned.includes(0n))
    arktest.assertEQ(unsigned.indexOf(0n), 0)
    arktest.assertEQ(unsigned.lastIndexOf(0n), 0)
    // Out-of-range searches must also use the backing state, not the getter override.
    const tooLarge = 18446744073709551616n
    arktest.assertEQ(signed.indexOf(tooLarge), -1)
    arktest.assertEQ(signed.lastIndexOf(tooLarge), -1)
    arktest.assertEQ(unsigned.indexOf(tooLarge), -1)
    arktest.assertEQ(unsigned.lastIndexOf(tooLarge), -1)
}

function main(): int {
    const suite = new arktest.ArkTestsuite("BigInt typed array search")
    suite.addTest("signed", checkSigned)
    suite.addTest("unsigned", checkUnsigned)
    suite.addTest("buffer subclass", checkBufferSubclass)
    return suite.run()
}
