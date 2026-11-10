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
    Color4f,
    Easing,
    Rect,
    ShowcaseArrayApi,
    Transform2D,
    Vec2,
    Vec3,
} from 'arktsx.generator.demo'
import {
    assertDoubleClose,
    assertFloatClose,
    assertRectClose,
    assertVec2Close,
    assertVec3Close,
} from './test-utils'

function makeArrayApi(): ShowcaseArrayApi {
    const nullPtr: pointer = 0
    return new ShowcaseArrayApi(nullPtr, false)
}

export function testShowcaseArrayConsumerApis() {
    suite('demo/consumer-array-api') {
        test('sumVec2s aggregates all points') {
            const api = makeArrayApi()
            const sum = api.sumVec2s([Vec2.create(1, 2), Vec2.create(-2.5f, 3.5f), Vec2.create(4, -1)])
            assertVec2Close(sum, 2.5f, 4.5f)
        }

        test('makeGrid returns clamped rectangular grid') {
            const api = makeArrayApi()
            const grid = api.makeGrid(3, 2)
            Assert.equal(grid.length, 6)
            assertVec2Close(grid[0], 0, 0)
            assertVec2Close(grid[1], 1, 0)
            assertVec2Close(grid[2], 2, 0)
            assertVec2Close(grid[3], 0, 1)
            assertVec2Close(grid[4], 1, 1)
            assertVec2Close(grid[5], 2, 1)

            Assert.equal(api.makeGrid(-2, 4).length, 0)
            Assert.equal(api.makeGrid(4, -2).length, 0)
        }

        test('transformAll applies affine transform to each point') {
            const api = makeArrayApi()
            const t = Transform2D.create(2, 3, 4, 5, 6, 7)
            const out = api.transformAll(t, [Vec2.create(1, 2), Vec2.create(-1, 0.5)])

            Assert.equal(out.length, 2)
            assertVec2Close(out[0], 16, 20)
            assertVec2Close(out[1], 6, 6.5f)
        }

        test('packColors round-trips sequence<Color4f>') {
            const api = makeArrayApi()
            const src = [
                Color4f.create(0.1f, 0.2f, 0.3f, 0.4f),
                Color4f.create(1.0f, 0.5f, 0.25f, 0.0f),
            ]
            const out = api.packColors(src)

            Assert.equal(out.length, 2)
            assertFloatClose(out[0].r, 0.1f)
            assertFloatClose(out[0].g, 0.2f)
            assertFloatClose(out[0].b, 0.3f)
            assertFloatClose(out[0].a, 0.4f)
            assertFloatClose(out[1].r, 1.0f)
            assertFloatClose(out[1].g, 0.5f)
            assertFloatClose(out[1].b, 0.25f)
            assertFloatClose(out[1].a, 0.0f)
        }

        test('filterRects keeps only overlapping rects') {
            const api = makeArrayApi()
            const clip = Rect.create(0, 0, 10, 10)
            const out = api.filterRects([
                Rect.create(-5, -5, -1, -1),
                Rect.create(-1, -1, 2, 2),
                Rect.create(3, 3, 6, 6),
                Rect.create(11, 0, 12, 1),
            ], clip)

            Assert.equal(out.length, 2)
            assertRectClose(out[0], -1, -1, 2, 2)
            assertRectClose(out[1], 3, 3, 6, 6)
        }

        test('getMesh returns deterministic triangle vertices') {
            const api = makeArrayApi()
            const mesh = api.getMesh()
            Assert.equal(mesh.length, 3)

            assertVec3Close(mesh[0].position, 0, 0, 0)
            assertVec3Close(mesh[0].normal, 0, 0, 1)
            assertVec2Close(mesh[0].uv, 0, 0)

            assertVec3Close(mesh[1].position, 1, 0, 0)
            assertVec3Close(mesh[1].normal, 0, 0, 1)
            assertVec2Close(mesh[1].uv, 1, 0)

            assertVec3Close(mesh[2].position, 0, 1, 0)
            assertVec3Close(mesh[2].normal, 0, 0, 1)
            assertVec2Close(mesh[2].uv, 0, 1)
        }

        test('getKeyframes returns expected Float64-backed values') {
            const api = makeArrayApi()
            const keyframes = api.getKeyframes()
            Assert.equal(keyframes.length, 2)

            assertDoubleClose(keyframes[0].time, 0)
            assertFloatClose(keyframes[0].value, 0)
            Assert.equal(keyframes[0].easing, Easing.LINEAR)

            assertDoubleClose(keyframes[1].time, 1)
            assertFloatClose(keyframes[1].value, 1)
            Assert.equal(keyframes[1].easing, Easing.EASE_IN_OUT)
        }

        test('totalVolume aggregates all positive box volumes') {
            const api = makeArrayApi()
            const total = api.totalVolume([
                BoundingBox.create(Vec3.create(0, 0, 0), Vec3.create(1, 2, 3)),
                BoundingBox.create(Vec3.create(-1, -1, -1), Vec3.create(1, 1, 1)),
                BoundingBox.create(Vec3.create(2, 2, 2), Vec3.create(2, 8, 9)),
            ])
            assertFloatClose(total, 14)
        }

        test('mergeBoxes combines two lists element-wise') {
            const api = makeArrayApi()
            const out = api.mergeBoxes(
                [
                    BoundingBox.create(Vec3.create(0, 1, 2), Vec3.create(3, 4, 5)),
                    BoundingBox.create(Vec3.create(-4, -3, -2), Vec3.create(0, 1, 2)),
                ],
                [
                    BoundingBox.create(Vec3.create(-1, 2, 1), Vec3.create(4, 3, 6)),
                    BoundingBox.create(Vec3.create(-5, 0, -3), Vec3.create(-1, 2, 3)),
                    BoundingBox.create(Vec3.create(9, 9, 9), Vec3.create(10, 10, 10)),
                ]
            )

            Assert.equal(out.length, 2)
            assertVec3Close(out[0].min, -1, 1, 1)
            assertVec3Close(out[0].max, 4, 4, 6)
            assertVec3Close(out[1].min, -5, -3, -3)
            assertVec3Close(out[1].max, 0, 2, 3)
        }

        test('interpolatePath expands each segment by steps and preserves tail') {
            const api = makeArrayApi()
            const out = api.interpolatePath([
                Vec3.create(0, 0, 0),
                Vec3.create(4, 8, 12),
            ], 4)

            Assert.equal(out.length, 5)
            assertVec3Close(out[0], 0, 0, 0)
            assertVec3Close(out[1], 1, 2, 3)
            assertVec3Close(out[2], 2, 4, 6)
            assertVec3Close(out[3], 3, 6, 9)
            assertVec3Close(out[4], 4, 8, 12)

            const passthrough = api.interpolatePath([Vec3.create(7, 8, 9)], 0)
            Assert.equal(passthrough.length, 1)
            assertVec3Close(passthrough[0], 7, 8, 9)
        }
    }
}
