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
import { pointer } from '@koalaui/interop'
import {
    BoundingBox,
    Color,
    Color4f,
    Easing,
    LogLevel,
    Rect,
    ShowcaseApi,
    Transform2D,
    Vec2,
    Vec3,
    Vec4,
} from 'arktsx.generator.demo'
import { OutF32 } from 'arktsx.utils'
import {
    assertDoubleClose,
    assertFloatClose,
    assertRectClose,
    assertVec2Close,
    assertVec3Close,
    assertVec4Close,
} from './test-utils'

function makeApi(): ShowcaseApi {
    const nullPtr: pointer = 0
    return new ShowcaseApi(nullPtr, false)
}

export function testShowcaseConsumerApis() {
    suite('demo/consumer-api/vector') {
        test('vector and transform methods return expected values') {
            const api = makeApi()

            const echoed = api.echoVec2(Vec2.create(1.5f, -2.25f))
            assertVec2Close(echoed, 1.5f, -2.25f)

            const sum = api.addVec2(Vec2.create(1.25f, -2.0f), Vec2.create(3.75f, 4.5f))
            assertVec2Close(sum, 5.0f, 2.5f)

            const transformed = api.transformPoint(
                Transform2D.create(2, 3, 4, 5, 6, 7),
                Vec2.create(1, 2)
            )
            assertVec2Close(transformed, 16, 20)

            const lerped = api.lerp(Vec2.create(-4, 2), Vec2.create(6, 10), 0.25f)
            assertVec2Close(lerped, -1.5f, 4)

            const homogeneous = api.vec3ToHomogeneous(Vec3.create(9, 8, 7), 1)
            assertVec4Close(homogeneous, 9, 8, 7, 1)

            const projected = api.vec4ToVec3(Vec4.create(3, 4, 5, 99))
            assertVec3Close(projected, 3, 4, 5)
        }
    }

    suite('demo/consumer-api/rect') {
        test('rect, scalar, and boolean methods return expected values') {
            const api = makeApi()
            const rect = Rect.create(-1.5f, 2.5f, 10.0f, 12.5f)
            const left = new OutF32()
            const top = new OutF32()
            const right = new OutF32()
            const bottom = new OutF32()

            api.unpackRect(rect, left, top, right, bottom)
            assertFloatClose(left.get(), -1.5f)
            assertFloatClose(top.get(), 2.5f)
            assertFloatClose(right.get(), 10.0f)
            assertFloatClose(bottom.get(), 12.5f)

            const clamped = api.clampRect(
                Rect.create(-5, 4, 18, 40),
                Rect.create(0, 2, 12, 20)
            )
            assertRectClose(clamped, 0, 4, 12, 20)

            Assert.isTrue(api.rectContains(Rect.create(0, 0, 20, 20), Rect.create(1, 2, 3, 4)))
            Assert.isFalse(api.rectContains(Rect.create(0, 0, 5, 5), Rect.create(-1, 0, 3, 4)))

            const irect = api.makeIRect(-2, 3, 8, 15)
            Assert.equal(irect.left, -2)
            Assert.equal(irect.top, 3)
            Assert.equal(irect.right, 8)
            Assert.equal(irect.bottom, 15)

            const rectFromInts = api.irectToRect(irect)
            assertRectClose(rectFromInts, -2, 3, 8, 15)
        }
    }

    suite('demo/consumer-api/structured') {
        test('structured return values preserve expected layout') {
            const api = makeApi()

            const ts = api.getTimestamp()
            Assert.equal(ts.sec, 1700000000)
            Assert.equal(ts.nsec, 123456789)

            const vecColor = api.colorToVec4(Color.create(0x7f402010))
            assertFloatClose(vecColor.r, 64.0f / 255.0f)
            assertFloatClose(vecColor.g, 32.0f / 255.0f)
            assertFloatClose(vecColor.b, 16.0f / 255.0f)
            assertFloatClose(vecColor.a, 127.0f / 255.0f)

            const gpu = api.getGpuHandle()
            Assert.equal(gpu.handle, 0x1234)
            Assert.equal(gpu.generation, 1)

            const ev = api.getLogEvent()
            Assert.equal(ev.ts, 123456789)
            Assert.equal(ev.level, LogLevel.WARN)
            Assert.equal(ev.code, 1001)
            Assert.isFalse(ev.fatal)
            api.submitLogEvent(ev)

            const keyframe = api.getKeyframe(5)
            assertDoubleClose(keyframe.time, 0.5)
            assertFloatClose(keyframe.value, 5)
            Assert.equal(keyframe.easing, Easing.STEP_END)

            const box = BoundingBox.create(Vec3.create(-1, -2, -3), Vec3.create(4, 5, 6))
            const echoedBox = api.echoNested(box)
            assertVec3Close(echoedBox.min, -1, -2, -3)
            assertVec3Close(echoedBox.max, 4, 5, 6)
        }
    }

    suite('demo/consumer-api/optional') {
        test('optional DataClass return returns undefined or value') {
            const api = makeApi()
            Assert.isUndefined(api.optionalColor(false))

            const color = api.optionalColor(true)
            Assert.isDefined(color)
            assertFloatClose(color!.r, 0.25f)
            assertFloatClose(color!.g, 0.5f)
            assertFloatClose(color!.b, 0.75f)
            assertFloatClose(color!.a, 1.0f)
        }

        test('optional primitive return uses boolean presence channel') {
            const api = makeApi()

            Assert.isUndefined(api.optionalCount(false, 10))
            Assert.equal(api.optionalCount(true, 10), 17)
            Assert.equal(api.optionalCount(true, -3), 4)
        }

        test('optional DataClass input round-trips defined and undefined') {
            const api = makeApi()
            Assert.isUndefined(api.echoOptionalColor(undefined))

            const src = Color4f.create(0.1f, 0.2f, 0.3f, 0.4f)
            const echoed = api.echoOptionalColor(src)
            Assert.isDefined(echoed)
            assertFloatClose(echoed!.r, 0.1f)
            assertFloatClose(echoed!.g, 0.2f)
            assertFloatClose(echoed!.b, 0.3f)
            assertFloatClose(echoed!.a, 0.4f)
        }
    }
}
