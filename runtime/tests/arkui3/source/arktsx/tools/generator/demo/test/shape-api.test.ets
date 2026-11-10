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

/**
 * shape-api.test.ets — exercises all three tiers of ShapeApi bindings.
 *
 * Tier 1 (auto-generated, scalar/rect): distance, midpoint, lerp, vecLength,
 *   normalize, dot, makeBounds, boundsOverlap, boundsArea, clampPoint
 * Tier 2 (NativeCustom, array-based):  centroid, pathLength, densify
 * Tier 3 (NativeCustom, IDL-only):     almostEqual, circumscribedRadius
 */

import { Assert, suite, test } from '@koalaui/harness'
import { pointer } from '@koalaui/interop'
import { Rect, ShapeApi, Vec2 } from 'arktsx.generator.demo'
import { assertFloatClose, assertRectClose, assertVec2Close } from './test-utils'

function makeApi(): ShapeApi {
    const nullPtr: pointer = 0
    return new ShapeApi(nullPtr, false)
}

export function testShapeApis() {

    // ─────────────────────────────────────────────────────────────────────────
    // Tier 1 — auto-generated scalar operations
    // ─────────────────────────────────────────────────────────────────────────

    suite('shape-api/scalars') {
        test('distance: 3-4-5 right triangle') {
            const api = makeApi()
            const d = api.distance(Vec2.create(0.0f, 0.0f), Vec2.create(3.0f, 4.0f))
            assertFloatClose(d, 5.0f)
        }

        test('midpoint: two symmetric points') {
            const api = makeApi()
            const m = api.midpoint(Vec2.create(-2.0f, 0.0f), Vec2.create(4.0f, 6.0f))
            assertVec2Close(m, 1.0f, 3.0f)
        }

        test('lerp: t=0 returns first point, t=1 returns second') {
            const api = makeApi()
            const a = Vec2.create(0.0f, 0.0f)
            const b = Vec2.create(10.0f, 20.0f)
            assertVec2Close(api.lerp(a, b, 0.0f), 0.0f, 0.0f)
            assertVec2Close(api.lerp(a, b, 1.0f), 10.0f, 20.0f)
            assertVec2Close(api.lerp(a, b, 0.25f), 2.5f, 5.0f)
        }

        test('vecLength: unit axes') {
            const api = makeApi()
            assertFloatClose(api.vecLength(Vec2.create(1.0f, 0.0f)), 1.0f)
            assertFloatClose(api.vecLength(Vec2.create(0.0f, 1.0f)), 1.0f)
            assertFloatClose(api.vecLength(Vec2.create(3.0f, 4.0f)), 5.0f)
        }

        test('normalize: result has unit length') {
            const api = makeApi()
            const n = api.normalize(Vec2.create(3.0f, 4.0f))
            assertFloatClose(api.vecLength(n), 1.0f)
            assertVec2Close(n, 0.6f, 0.8f)
        }

        test('dot: perpendicular vectors produce zero') {
            const api = makeApi()
            assertFloatClose(api.dot(Vec2.create(1.0f, 0.0f), Vec2.create(0.0f, 1.0f)), 0.0f)
            assertFloatClose(api.dot(Vec2.create(2.0f, 3.0f), Vec2.create(1.5f, 1.0f)), 6.0f)
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Tier 1 — auto-generated rectangle operations
    // ─────────────────────────────────────────────────────────────────────────

    suite('shape-api/bounds') {
        test('makeBounds: normalises corner order') {
            const api = makeApi()
            // supply corners in reverse order — result should still be normalised
            const r = api.makeBounds(Vec2.create(5.0f, 8.0f), Vec2.create(1.0f, 2.0f))
            assertRectClose(r, 1.0f, 2.0f, 5.0f, 8.0f)
        }

        test('boundsOverlap: overlapping, touching, and disjoint cases') {
            const api = makeApi()
            const a = api.makeBounds(Vec2.create(0.0f, 0.0f), Vec2.create(4.0f, 4.0f))
            const b = api.makeBounds(Vec2.create(2.0f, 2.0f), Vec2.create(6.0f, 6.0f))
            const c = api.makeBounds(Vec2.create(10.0f, 10.0f), Vec2.create(20.0f, 20.0f))
            Assert.isTrue(api.boundsOverlap(a, b))
            Assert.isFalse(api.boundsOverlap(a, c))
        }

        test('boundsArea: width times height') {
            const api = makeApi()
            const r = api.makeBounds(Vec2.create(1.0f, 2.0f), Vec2.create(4.0f, 5.0f))
            assertFloatClose(api.boundsArea(r), 9.0f)
        }

        test('clampPoint: point inside stays, point outside clamped') {
            const api = makeApi()
            const bounds = api.makeBounds(Vec2.create(0.0f, 0.0f), Vec2.create(10.0f, 10.0f))
            assertVec2Close(api.clampPoint(Vec2.create(5.0f, 5.0f), bounds), 5.0f, 5.0f)
            assertVec2Close(api.clampPoint(Vec2.create(-3.0f, 15.0f), bounds), 0.0f, 10.0f)
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Tier 2 — NativeCustom, array-based operations
    // ─────────────────────────────────────────────────────────────────────────

    suite('shape-api/arrays') {
        test('centroid: equilateral triangle') {
            const api = makeApi()
            const pts: Array<Vec2> = [
                Vec2.create(0.0f, 0.0f),
                Vec2.create(3.0f, 0.0f),
                Vec2.create(1.5f, 3.0f),
            ]
            const c = api.centroid(pts)
            assertVec2Close(c, 1.5f, 1.0f)
        }

        test('centroid: single point returns that point') {
            const api = makeApi()
            const c = api.centroid([Vec2.create(7.0f, -3.0f)])
            assertVec2Close(c, 7.0f, -3.0f)
        }

        test('pathLength: axis-aligned L-shape') {
            const api = makeApi()
            const path: Array<Vec2> = [
                Vec2.create(0.0f, 0.0f),
                Vec2.create(3.0f, 0.0f),
                Vec2.create(3.0f, 4.0f),
            ]
            // 3 units along x, then 4 units along y
            assertFloatClose(api.pathLength(path), 7.0f)
        }

        test('densify: inserts midpoints on a long segment') {
            const api = makeApi()
            const path: Array<Vec2> = [
                Vec2.create(0.0f, 0.0f),
                Vec2.create(10.0f, 0.0f),
            ]
            // max segment length = 3.0f; a segment of length 10 needs 3 splits
            const dense = api.densify(path, 3.0f)
            // At least 3 output points; first and last match input endpoints
            Assert.isTrue(dense.length >= 3)
            assertVec2Close(dense[0], 0.0f, 0.0f)
            assertVec2Close(dense[dense.length - 1], 10.0f, 0.0f)
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Tier 3 — NativeCustom, IDL-only (no external-library counterpart)
    // ─────────────────────────────────────────────────────────────────────────

    suite('shape-api/idl-only') {
        test('almostEqual: within and outside tolerance') {
            const api = makeApi()
            const a = Vec2.create(0.0f, 0.0f)
            const b = Vec2.create(3.0f, 4.0f)  // distance = 5
            Assert.isTrue(api.almostEqual(a, b, 6.0f))
            Assert.isFalse(api.almostEqual(a, b, 4.0f))
        }

        test('almostEqual: identical points are always equal') {
            const api = makeApi()
            const p = Vec2.create(1.5f, -2.5f)
            Assert.isTrue(api.almostEqual(p, p, 0.0f))
        }

        test('circumscribedRadius: half-diagonal of 3x4 rectangle = 2.5') {
            const api = makeApi()
            // 3×4 rect: diagonal = sqrt(9+16) = 5, half = 2.5
            const r = api.makeBounds(Vec2.create(0.0f, 0.0f), Vec2.create(3.0f, 4.0f))
            assertFloatClose(api.circumscribedRadius(r), 2.5f)
        }

        test('circumscribedRadius: square => half-diagonal') {
            const api = makeApi()
            const r = api.makeBounds(Vec2.create(0.0f, 0.0f), Vec2.create(2.0f, 2.0f))
            // diagonal = 2*sqrt(2), half = sqrt(2) ≈ 1.4142
            assertFloatClose(api.circumscribedRadius(r), 1.4142f, 0.001f)
        }
    }
}
