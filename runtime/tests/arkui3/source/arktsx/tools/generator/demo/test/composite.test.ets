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
    Easing,
    SColor,
    S_AllEnum,
    S_AllF32,
    S_OptionalFields,
    S_WithEnum,
    S_ReadonlyMixed,
    S_MutableFields,
    S_Nested,
    S_DeepNested,
    S_ManyFields,
} from 'arktsx.generator.demo'
import { assertFloatClose } from './test-utils'

export function testDataClassComposite() {
    suite('demo/DataClass/composite') {
        test('enum fields roundtrip and with-method immutability') {
            const v = S_WithEnum.create(10, 20, SColor.GREEN, Easing.EASE_IN)
            Assert.equal(v.x, 10)
            Assert.equal(v.y, 20)
            Assert.equal(v.color, SColor.GREEN)
            Assert.equal(v.easing, Easing.EASE_IN)

            v.color = SColor.BLUE
            v.easing = Easing.STEP_END
            Assert.equal(v.color, SColor.BLUE)
            Assert.equal(v.easing, Easing.STEP_END)

            const changed = v.withX(11).withY(21)
            Assert.equal(changed.x, 11)
            Assert.equal(changed.y, 21)
            Assert.equal(v.x, 10)
            Assert.equal(v.y, 20)
        }

        test('all-enum layout values') {
            const all = S_AllEnum.create(SColor.RED, SColor.GREEN, SColor.BLUE, SColor.ALPHA)
            Assert.equal(all.f0, SColor.RED)
            Assert.equal(all.f1, SColor.GREEN)
            Assert.equal(all.f2, SColor.BLUE)
            Assert.equal(all.f3, SColor.ALPHA)
        }

        test('optional fields: undefined normalizes to zero sentinel') {
            const o = S_OptionalFields.create(7, undefined, undefined, undefined, undefined, undefined)
            Assert.equal(o.required, 7)
            Assert.equal(o.maybe_int, 0)
            assertFloatClose(o.maybe_float ?? 0, 0)
            Assert.equal(o.maybe_big, 0)
            Assert.isFalse(o.maybe_flag ?? true)
            Assert.equal(o.maybe_easing, Easing.LINEAR)

            o.maybe_int = 42
            o.maybe_float = 2.5f
            o.maybe_big = 999
            o.maybe_flag = true
            o.maybe_easing = Easing.EASE_OUT
            Assert.equal(o.maybe_int, 42)
            assertFloatClose(o.maybe_float ?? 0, 2.5f)
            Assert.equal(o.maybe_big, 999)
            Assert.isTrue(o.maybe_flag ?? false)
            Assert.equal(o.maybe_easing, Easing.EASE_OUT)

            o.maybe_int = undefined
            o.maybe_float = undefined
            o.maybe_big = undefined
            o.maybe_flag = undefined
            o.maybe_easing = undefined
            Assert.equal(o.maybe_int, 0)
            assertFloatClose(o.maybe_float ?? 0, 0)
            Assert.equal(o.maybe_big, 0)
            Assert.isFalse(o.maybe_flag ?? true)
            Assert.equal(o.maybe_easing, Easing.LINEAR)
        }

        test('readonly+mutable field split') {
            const r = S_ReadonlyMixed.create(1001, 3, 7, 0.5f)
            Assert.equal(r.fixed_id, 1001)
            Assert.equal(r.fixed_version, 3)
            Assert.equal(r.mutable_x, 7)
            assertFloatClose(r.mutable_weight, 0.5f)

            r.mutable_x = 9
            r.mutable_weight = 2.25f
            Assert.equal(r.mutable_x, 9)
            assertFloatClose(r.mutable_weight, 2.25f)
        }

        test('nested structs provide memory-backed views') {
            const inner = S_AllF32.create(1, 2, 3, 4)
            const n = S_Nested.create(77, inner)
            Assert.equal(n.id, 77)
            assertFloatClose(n.inner.f2, 3.0)

            // Getter returns a view into nested memory; mutating it updates parent.
            const view = n.inner
            view.f2 = 99.0f
            assertFloatClose(n.inner.f2, 99.0)

            const other = S_AllF32.create(10, 11, 12, 13)
            n.inner = other
            assertFloatClose(n.inner.f0, 10.0)
            assertFloatClose(n.inner.f3, 13.0)
        }

        test('deep nested structs keep nested ownership semantics') {
            const level1 = S_Nested.create(5, S_AllF32.create(6, 7, 8, 9))
            const deep = S_DeepNested.create(123, level1)
            Assert.equal(deep.tag, 123)
            Assert.equal(deep.child.id, 5)
            assertFloatClose(deep.child.inner.f1, 7)

            deep.child.id = 6
            Assert.equal(deep.child.id, 6)
        }

        test('many fields stress common and edge-ish values') {
            const many = S_ManyFields.create(
                0, 1, -1, 2, -2, 3, -3,
                4.5f, -4.5f, 99.25f, -99.25f, 1000, -1000, 0.125f,
                0, 1, -1, 2147483647, -2147483648, 42
            )
            assertFloatClose(many.f00, 0)
            assertFloatClose(many.f13, 0.125f)
            Assert.equal(many.i00, 0)
            Assert.equal(many.i03, 2147483647)
            Assert.equal(many.i04, -2147483648)
            Assert.equal(many.i05, 42)
        }

        test('mutable fields with with-method chaining') {
            const m = S_MutableFields.create(1, 2, 3, 4)
            const m2 = m.withX(10).withY(20).withZ(30).withWeight(40.5f)
            Assert.equal(m.x, 1)
            Assert.equal(m.y, 2)
            Assert.equal(m.z, 3)
            assertFloatClose(m.weight, 4)

            Assert.equal(m2.x, 10)
            Assert.equal(m2.y, 20)
            Assert.equal(m2.z, 30)
            assertFloatClose(m2.weight, 40.5f)
        }
    }
}
