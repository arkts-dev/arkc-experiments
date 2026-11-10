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

import { Assert } from "@koalaui/harness"
import { Mat33 } from "arktsx.graphics"
import { mapBoxThroughTransform } from "arktsx.ui/render/damage"

function assertClose(actual: float, expected: float, what: string): void {
    Assert.isTrue(Math.abs(actual - expected) < 0.05f,
        `${what}: expected ${expected}, got ${actual}`)
}

/**
 * A damaged node's region must be the box the drawer actually paints, mapped
 * through the same affine transform the drawer concatenates.
 *
 * Regression: the region applied only the scale terms (a11/a22) of each
 * ancestor's matrix, about that ancestor's centre — which reproduces the
 * renderer only while every transform is a pure scale. Compose a translate into
 * it and the region comes out scaled by a SMALLER factor than the content, so it
 * under-covers: the recording clip then cuts the drawing, and a figure loses
 * everything past a horizontal boundary (seen on a slide in fullscreen, where
 * the design-space scaling is engaged; at scale 1 the two agree and nothing
 * shows).
 */
export function testDamageRegionTransform(): void {
    console.log("[DamageRegionTest] damage region transform")

    // The real case: a 1200x408 figure canvas at (40,181) in the fullscreen
    // layout, under the slide's 1.5x design-space scale about the slide centre
    // (640,360). Both the box and the resulting region are the numbers the deck's
    // damage log reported, to the tenth.
    const left: float = 40f
    const top: float = 181f
    const right: float = 1240f
    const bottom: float = 589f
    const originX: float = 640f
    const originY: float = 360f
    const scaleOnly = new Mat33([
        1.5f, 0f, 0f,
        0f, 1.5f, 0f,
        0f, 0f, 1f
    ])
    const scaled = mapBoxThroughTransform(left, top, right, bottom, scaleOnly, originX, originY)
    assertClose(scaled.left, -260f, "uniform scale: left")
    assertClose(scaled.top, 91.5f, "uniform scale: top")
    assertClose(scaled.width, 1800f, "uniform scale: width")
    assertClose(scaled.height, 612f, "uniform scale: height")

    // A pure scale is the one case the old scale-only mapping got right. What it
    // could not express is a translate composed into the transform: the matrix
    // the renderer applies is s·p + t, and the region has to honour t. The old
    // implementation ignored a13/a23 entirely and returned 220-30 too far left —
    // a region narrower than the painted box, which is what clipped the figure.
    const translateX: float = 30f
    const translateY: float = 20f
    const composed = new Mat33([
        1.5f, 0f, translateX,
        0f, 1.5f, translateY,
        0f, 0f, 1f
    ])
    const moved = mapBoxThroughTransform(left, top, right, bottom, composed, originX, originY)
    assertClose(moved.left, -260f + translateX, "translated scale: left")
    assertClose(moved.top, 91.5f + translateY, "translated scale: top")
    assertClose(moved.width, 1800f, "translated scale: width")
    assertClose(moved.height, 612f, "translated scale: height")

    // Rotating a tall box by 90 degrees swaps its extents — the mapped bounds are
    // the corners' bounding box, not the transformed width/height.
    const quarterTurn = new Mat33([
        0f, -1f, 0f,
        1f, 0f, 0f,
        0f, 0f, 1f
    ])
    const turned = mapBoxThroughTransform(0f, 0f, 100f, 10f, quarterTurn, 0f, 0f)
    assertClose(turned.width, 10f, "quarter turn: width")
    assertClose(turned.height, 100f, "quarter turn: height")
}
