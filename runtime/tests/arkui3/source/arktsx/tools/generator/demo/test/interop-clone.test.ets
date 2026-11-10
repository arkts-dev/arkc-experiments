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
    Vec2,
    Rect,
    Color4f,
    LogEvent,
    LogLevel,
    S_AllF32,
    S_Nested,
    S_OptionalFields,
} from 'arktsx.generator.demo'
import { assertFloatClose, assertPointerNotZero } from './test-utils'

export function testDataClassInteropClone() {
    suite('demo/DataClass/interop-clone') {
        test('toInterop returns stable non-zero pointer') {
            const v = Vec2.create(1.5f, -2.25f)
            const p1 = v.toInterop()
            const p2 = v.toInterop()
            assertPointerNotZero(p1)
            Assert.equal(p1, p2)
        }

        test('cloneTo copies all bytes for flat structs') {
            const src = Rect.create(1, 2, 3, 4)
            const dst = Rect.empty()

            src.cloneTo(dst.toInterop(), 0)

            assertFloatClose(dst.left, 1)
            assertFloatClose(dst.top, 2)
            assertFloatClose(dst.right, 3)
            assertFloatClose(dst.bottom, 4)
        }

        test('cloneTo copies all bytes for nested structs') {
            const src = S_Nested.create(9, S_AllF32.create(10, 11, 12, 13))
            const dst = S_Nested.empty()

            src.cloneTo(dst.toInterop(), 0)

            Assert.equal(dst.id, 9)
            assertFloatClose(dst.inner.f0, 10)
            assertFloatClose(dst.inner.f1, 11)
            assertFloatClose(dst.inner.f2, 12)
            assertFloatClose(dst.inner.f3, 13)
        }

        test('cloneTo works for optional-field structs') {
            const src = S_OptionalFields.create(5, 6, 7.5f, 8, true, Easing.STEP_END)
            const dst = S_OptionalFields.empty()

            src.cloneTo(dst.toInterop(), 0)

            Assert.equal(dst.required, 5)
            Assert.equal(dst.maybe_int, 6)
            assertFloatClose(dst.maybe_float ?? 0, 7.5f)
            Assert.equal(dst.maybe_big, 8)
            Assert.isTrue(dst.maybe_flag ?? false)
            Assert.equal(dst.maybe_easing, Easing.STEP_END)
        }

        test('non-trivial struct values survive create/get/set/clone flow') {
            const src = LogEvent.create(123456789, LogLevel.WARN, 404, true)
            const dst = LogEvent.empty()
            src.cloneTo(dst.toInterop(), 0)

            Assert.equal(dst.ts, 123456789)
            Assert.equal(dst.level, LogLevel.WARN)
            Assert.equal(dst.code, 404)
            Assert.isTrue(dst.fatal)

            const c = Color4f.create(0.1f, 0.2f, 0.3f, 0.4f)
            const c2 = c.withR(0.9f)
            assertFloatClose(c.r, 0.1f)
            assertFloatClose(c2.r, 0.9f)
            assertFloatClose(c2.g, 0.2f)
            assertFloatClose(c2.b, 0.3f)
            assertFloatClose(c2.a, 0.4f)
        }
    }
}
