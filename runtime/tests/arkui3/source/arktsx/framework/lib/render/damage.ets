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

import { Mat33, Rectangle } from "arktsx.graphics"
import { ComponentNode } from "../components/component"

/**
 * Application-wide accumulator of dirty (damage) regions for partial redraw.
 * ComponentNode records itself at every site that makes it dirty
 * (markGeometryDirty/markFxDirty/markScrollDirty and the internal style/
 * layout invalidation paths). Each View drains the regions belonging to its
 * own window root, so no per-frame tree walk looking for dirty nodes is
 * needed.
 *
 * Regions are stored as node references and converted to bounds at drain
 * time (inside drawPhase, after layout) — the post-layout bounds are the
 * positions the replay must paint. Disposed nodes remove themselves in
 * ComponentNode.dispose().
 */
export class DamageTracker {
    private static instance: DamageTracker | undefined = undefined

    static current(): DamageTracker {
        if (DamageTracker.instance === undefined) {
            DamageTracker.instance = new DamageTracker()
        }
        return DamageTracker.instance!
    }

    private queuedNodes: Set<ComponentNode> = new Set<ComponentNode>()

    hasRegionsFor(root: ComponentNode): boolean {
        for (const node of this.queuedNodes) {
            if (belongsToRoot(node, root)) return true
        }
        return false
    }

    add(node: ComponentNode): void {
        this.queuedNodes.add(node)
    }

    remove(node: ComponentNode): void {
        this.queuedNodes.delete(node)
    }

    /**
     * Drain the queued nodes belonging to the window rooted at `root` as their
     * global bounds. Nodes of other windows stay queued for their own drain.
     */
    takeRegions(root: ComponentNode): Rectangle[] {
        const regions: Rectangle[] = []
        // One drain maps many damaged nodes through the same ancestors; compose
        // each ancestor's matrix at most once for the whole drain (transform()
        // reallocates a mat44 + mat33 per call).
        const matrixCache = new Map<ComponentNode, Mat33 | undefined>()
        // One scratch per drain, reused by every ancestor mapping below.
        const scratch: float[] = [0f, 0f, 0f, 0f]
        for (const node of this.queuedNodes) {
            if (belongsToRoot(node, root)) {
                regions.push(transformedRegion(node, matrixCache, scratch))
                this.queuedNodes.delete(node)
            }
        }
        return regions
    }

    /**
     * Drop the queued nodes of `root` without converting them to regions —
     * used by frames that fully redraw this window (the full pass covers
     * them). Other windows' nodes are left queued.
     */
    clearRegions(root: ComponentNode): void {
        for (const node of this.queuedNodes) {
            if (belongsToRoot(node, root)) this.queuedNodes.delete(node)
        }
    }
}

/**
 * Bounds of an axis-aligned box after the affine
 * `T(origin)·M·T(−origin)` — the transform a drawer concatenates before it
 * paints a node's subtree.
 *
 * Applying only the scale terms (`a11`/`a22`) reproduces the renderer only while
 * every transform is a pure scale about its own centre. Compose a translate with
 * a scale — design-space scaling, a zoomed surface — and the two drift apart: the
 * region comes out scaled by a smaller factor than the content is actually
 * painted at, under-covers it, and everything past the boundary is clipped.
 */
export function mapBoxThroughTransform(
    left: float,
    top: float,
    right: float,
    bottom: float,
    matrix: Mat33,
    originX: float,
    originY: float
): Rectangle {
    const bounds: float[] = [0f, 0f, 0f, 0f]
    mapBoxThroughTransformInto(bounds, left, top, right, bottom, matrix, originX, originY)
    return Rectangle.makeXYWH(bounds[0], bounds[1], bounds[2], bounds[3])
}

/**
 * The allocation-free core of [mapBoxThroughTransform]: writes `left, top, width,
 * height` into `out`, which the caller may reuse across a whole drain. The drain
 * runs this once per ancestor per damaged node per frame, and an animating figure
 * damages every one of its nodes.
 *
 * `out` must hold at least four elements: it is written by index and never
 * resized. Exported so the geometry can be tested directly; nothing outside this
 * file and its test should need it.
 */
export function mapBoxThroughTransformInto(
    out: float[],
    left: float,
    top: float,
    right: float,
    bottom: float,
    matrix: Mat33,
    originX: float,
    originY: float
): void {
    // All four corners, derived inline rather than stored: a rotated transform
    // swaps the box's extents, so the mapped width/height are not the transformed
    // width/height.
    let minX = Infinity.toFloat()
    let minY = Infinity.toFloat()
    let maxX = -Infinity.toFloat()
    let maxY = -Infinity.toFloat()
    for (let c = 0; c < 4; c++) {
        const cornerX = c === 0 || c === 3 ? left : right
        const cornerY = c < 2 ? top : bottom
        const px = cornerX - originX
        const py = cornerY - originY
        const nx = (matrix.a11 * px + matrix.a12 * py + matrix.a13 + originX).toFloat()
        const ny = (matrix.a21 * px + matrix.a22 * py + matrix.a23 + originY).toFloat()
        if (nx < minX) minX = nx
        if (nx > maxX) maxX = nx
        if (ny < minY) minY = ny
        if (ny > maxY) maxY = ny
    }
    out[0] = minX
    out[1] = minY
    out[2] = maxX - minX
    out[3] = maxY - minY
}

function belongsToRoot(node: ComponentNode, root: ComponentNode): boolean {
    let current: ComponentNode | undefined = node
    while (current != undefined) {
        if (current === root) return true
        current = current.parentComponent
    }
    return false
}

/**
 * Window-space bounds of `node`, mapped through its own visual transform and
 * every ancestor's, so a partial redraw repaints the region the transformed
 * content actually occupies (scaled content paints beyond its layout bounds).
 * The transform is applied through the same affine T(origin)·M·T(−origin) the
 * drawer concatenates — not just its scale terms — so the region and the paint
 * cannot disagree about where the content is. `matrixCache` carries composed
 * ancestor matrices across the whole drain so shared ancestors compose once,
 * not once per damaged descendant.
 */
function transformedRegion(
    node: ComponentNode,
    matrixCache: Map<ComponentNode, Mat33 | undefined>,
    scratch: float[]
): Rectangle {
    let left = node.globalX
    let top = node.globalY
    let right = node.globalX + node.boxWidth
    let bottom = node.globalY + node.boxHeight
    let current: ComponentNode | undefined = node
    while (current !== undefined) {
        // has() distinguishes "not yet drained" from "drained, no transform".
        if (!matrixCache.has(current)) {
            matrixCache.set(current, current.transform()?.matrix33)
        }
        const matrix = matrixCache.get(current)
        if (matrix !== undefined) {
            mapBoxThroughTransformInto(scratch, left, top, right, bottom, matrix!,
                current.globalX, current.globalY)
            left = scratch[0]
            top = scratch[1]
            right = scratch[0] + scratch[2]
            bottom = scratch[1] + scratch[3]
        }
        current = current.parentComponent
    }
    return Rectangle.makeXYWH(left, top, right - left, bottom - top)
}
