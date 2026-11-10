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

import { Assert, suite, test } from '@koalaui/harness'
import {
    S_AllBool,
    S_AllI32,
    S_AllI64,
    S_AllF32,
    S_AllF64,
    S_AllPointer,
    S_MixedNarrow,
    S_MixedWide,
    S_MixedF32I32,
    S_Mixed8Wide,
    S_TwoFields,
    S_SingleField,
} from 'arktsx.generator.demo'
import {
    assertFloatClose,
    assertDoubleClose,
    assertPointerNotZero,
} from './test-utils'

export function testDataClassPrimitives() {
    suite('demo/DataClass/primitives') {
        test('bool fields: constructor + setters + with') {
            const v = S_AllBool.create(true, false, true, false)
            Assert.isTrue(v.f0)
            Assert.isFalse(v.f1)
            Assert.isTrue(v.f2)
            Assert.isFalse(v.f3)

            v.f1 = true
            v.f3 = true
            Assert.isTrue(v.f1)
            Assert.isTrue(v.f3)

            const toggled = v.withF0(false).withF2(false)
            Assert.isFalse(toggled.f0)
            Assert.isFalse(toggled.f2)
            Assert.isTrue(v.f0)
            Assert.isTrue(v.f2)
        }

        test('i32 edge values') {
            const v = S_AllI32.create(-2147483648, -1, 0, 2147483647)
            Assert.equal(v.f0, -2147483648)
            Assert.equal(v.f1, -1)
            Assert.equal(v.f2, 0)
            Assert.equal(v.f3, 2147483647)

            v.f2 = 123456789
            Assert.equal(v.f2, 123456789)
        }

        test('i64 and uint64 edge-like values') {
            const v = S_AllI64.create(-1, 0, 9223372036854775807, 42)
            Assert.equal(v.f0, -1)
            Assert.equal(v.f1, 0)
            Assert.equal(v.f2, 9223372036854775807)
            Assert.equal(v.f3, 42)

            v.f0 = -1234567890123
            v.f3 = 999999999999
            Assert.equal(v.f0, -1234567890123)
            Assert.equal(v.f3, 999999999999)
        }

        test('f32/f64 nominal and fractional values') {
            const f32v = S_AllF32.create(-1.5f, 0, 3.14159f, 1000.25f)
            assertFloatClose(f32v.f0, -1.5f)
            assertFloatClose(f32v.f2, 3.14159f)

            f32v.f1 = 2.75f
            assertFloatClose(f32v.f1, 2.75f)

            const f64v = S_AllF64.create(-1.5f, 0, 3.1415926535f, 1.0e9f)
            assertDoubleClose(f64v.f0, -1.5)
            assertDoubleClose(f64v.f2, 3.1415926535, 0.000001)
            Assert.equal(f64v.f3, 1.0e9)
        }

        test('pointer-like fields retain values and expose interop pointer') {
            const p = S_AllPointer.create(1, 2, 3, 4)
            Assert.equal(p.native_a, 1)
            Assert.equal(p.native_d, 4)
            p.native_c = 999
            Assert.equal(p.native_c, 999)
            assertPointerNotZero(p.toInterop())
        }

        test('mixed narrow and wide numeric layouts') {
            const n = S_MixedNarrow.create(7, 255, -120, 6553, 123456)
            Assert.equal(n.byte_val, 7)
            Assert.equal(n.short_val, 255)
            Assert.equal(n.int_val, -120)
            Assert.equal(n.ushort_val, 6553)
            Assert.equal(n.uint_val, 123456)

            const w = S_MixedWide.create(11, 12, 13, 14)
            Assert.equal(w.i32_a, 11)
            Assert.equal(w.i64_a, 12)
            Assert.equal(w.i32_b, 13)
            Assert.equal(w.i64_b, 14)
        }

        test('mixed float/int and packed 8-wide shape') {
            const m = S_MixedF32I32.create(1, 2, 3.5f, 4, -0.25f)
            assertFloatClose(m.f_a, 1)
            Assert.equal(m.i_a, 2)
            assertFloatClose(m.f_b, 3.5f)
            Assert.equal(m.i_b, 4)
            assertFloatClose(m.f_c, -0.25f)

            const w8 = S_Mixed8Wide.create(1, 2, 3, 4, 5, 6, 0x7FFFFFFF)
            Assert.equal(w8.b0, 1)
            Assert.equal(w8.b5, 6)
            Assert.equal(w8.wide, 0x7FFFFFFF)
        }

        test('single/two-field structs baseline behavior') {
            const s = S_SingleField.create(123)
            Assert.equal(s.value, 123)
            s.value = -456
            Assert.equal(s.value, -456)

            const t = S_TwoFields.create(7, 8)
            Assert.equal(t.small, 7)
            Assert.equal(t.big, 8)
            const t2 = t.withBig(99)
            Assert.equal(t2.big, 99)
            Assert.equal(t.big, 8)
        }
    }
}
