/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { RuntimeProfiler } from "arkui.incremental.runtime"
import type { ComponentNode } from "../components/component"
import { Constraints } from "./constraints"
import { ComponentType } from "../components/types"
import type { ImageCoreNode } from "../components/image"
import { SizePolicy } from "./policy"
import {
    alignX,
    alignY,
    getHeightForConstraints,
    getWidthForConstraints,
    setNodePosition,
    setNodeSize
} from "./utils"
import { ChildOutOfBoundsViolation, LayoutViolation, LayoutRect, BOUNDS_TOLERANCE, describeNode, describeOverflow } from "./layoutViolation"

export interface Layout {
    /**
     * Implementations must record the offer via node.recordLastConstraints before
     * returning — measureChild's change detection on the next pass relies on it.
     */
    measure(node: ComponentNode, constraints: Constraints): void
    layout(node: ComponentNode, x: number, y: number): void
    /** Debug-only: report layout violations among [node]'s direct children. */
    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void
}

/** @internal */
export class BoxLayout implements Layout {
    _rtl: boolean = false

    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()

        const width = getWidthForConstraints(node, constraints)
        const height = getHeightForConstraints(node, constraints)
        const children = node.components
        if (children.length > 0) {
            this.measureChildren(node, constraints, children, width, height)
        } else {
            setNodeSize(node, width, height)
        }

        // Record current constraints for next comparison
        node.recordLastConstraints(constraints)
    }

    protected measureChild(child: ComponentNode, constraints: Constraints): void {
        // Constraints fully determine the measure outcome (bounds plus the resolved
        // closest bounded ancestor bound), so a value-identical offer needs no re-measure.
        // The dispatched measure() records the offer itself (Layout contract).
        // Reference equality implies value equality: Constraints is immutable and its
        // combinators reuse the instance for value-identical results.
        if (!constraints.similarTo(child.lastConstraints)) {
            child.layout.measure(child, constraints)
        } else if (child.geometryDirty) {
            // geometryDirty is true for both real geometry changes and scroll-only repositioning.
            // Skip measurement for scroll-only dirty (scrollDirty set but no explicit DirtyGeometry).
            if (!child.scrollDirty || child.hasGeometrySizeChange) {
                child.layout.measure(child, constraints)
            }
        }
    }

    protected measureChildren(node: ComponentNode, constraints: Constraints, children: readonly ComponentNode[], width: number, height: number): void {
        const style = node.style
        const paddingX = style.padding.amountByX
        const paddingY = style.padding.amountByY
        const widthWrapped = style.widthPolicy === SizePolicy.Wrapped
        const heightWrapped = style.heightPolicy === SizePolicy.Wrapped
        let childConstraints = Constraints.someThatFitsWithOffset(constraints, paddingX, paddingY)

        if (!widthWrapped) {
            childConstraints = childConstraints.withFixedWidth(width - paddingX)
        }
        if (!heightWrapped) {
            childConstraints = childConstraints.withFixedHeight(height - paddingY)
        }

        for (const child of children) {
            if (child.style.visible) {
                this.measureChild(child, childConstraints)
                if (widthWrapped) {
                    width = Math.max(width, child.boxWidth + paddingX)
                }
                if (heightWrapped) {
                    height = Math.max(height, child.boxHeight + paddingY)
                }
            }
        }
        setNodeSize(node, width, height)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()
        setNodePosition(node, x, y)
        if (node.geometryDirty) {
            const children = node.components
            if (children.length > 0) {
                const padding = node.style.padding
                this.layoutChildren(node, children,
                    padding.start,
                    padding.top,
                    node.boxWidth - padding.amountByX,
                    node.boxHeight - padding.amountByY)
            }
        }
    }

    protected layoutChild(child: ComponentNode, x: number, y: number, width?: number, height?: number): void {
        const style = child.style
        const realWidth = width === undefined ? 0.0 : alignX(style.horizontalAlignment, width, child.boxWidth, this._rtl)
        const realHeight = (height === undefined ? 0.0 : alignY(style.verticalAlignment, height, child.boxHeight))
        child.layout.layout(child, x + realWidth, y + realHeight)
    }

    protected layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        for (const child of children) {
            if (child.style.visible) {
                this.layoutChild(child, x, y, width, height)
            }
        }
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        const padding = node.style.padding
        const leftBound = padding.start - BOUNDS_TOLERANCE
        const topBound = padding.top - BOUNDS_TOLERANCE
        const rightBound = node.boxWidth - padding.end + BOUNDS_TOLERANCE
        const bottomBound = node.boxHeight - padding.bottom + BOUNDS_TOLERANCE

        for (const child of node.components) {
            if (!child.style.visible) continue
            const overflowLeft = leftBound - child.localX
            const overflowTop = topBound - child.localY
            const overflowRight = child.localX + child.boxWidth - rightBound
            const overflowBottom = child.localY + child.boxHeight - bottomBound
            if (overflowLeft > 0 || overflowTop > 0 || overflowRight > 0 || overflowBottom > 0) {
                const clipped = node.style.clippable
                const summary = `child ${describeNode(child)} does not fit into parent ${describeNode(node)}` +
                    ` content box ${Math.round(rightBound - padding.start + BOUNDS_TOLERANCE)}x` +
                    `${Math.round(bottomBound - padding.top + BOUNDS_TOLERANCE)}` +
                    `${describeOverflow(overflowLeft.toFloat(), overflowTop.toFloat(), overflowRight.toFloat(), overflowBottom.toFloat())}` +
                    (clipped ? " (content hidden)" : "")
                out.push(new ChildOutOfBoundsViolation(child.id, summary,
                    new LayoutRect(child.globalX, child.globalY, child.boxWidth, child.boxHeight)))
            }
        }
    }
}

export class FreeLayout extends BoxLayout {
    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()

        setNodePosition(node, x, y)
        if (node.geometryDirty) {
            for (const child of node.components) {
                if (child.geometryDirty) {
                    const style = child.style
                    child.layout.layout(child, style.x, style.y)
                }
            }
        }
    }

    override debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        // Absolute positioning: out-of-bounds and overlap are by design.
    }
}

export class ImageLayout extends BoxLayout {
    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()
        if (!node.isKind(ComponentType.ImageCoreNode)) {
            throw new Error("ImageLayout can only be used on ImageCore")
        }

        const image =  node as ImageCoreNode
        let width = getWidthForConstraints(node, constraints)
        let height = getHeightForConstraints(node, constraints)

        // Theme minWidth must not cut the image: when the fit draws the whole
        // image inside the box, cap the measured width by the available space
        if (image.containsWholeImage && isFinite(constraints.maxWidth)) {
            width = Math.min(width, constraints.maxWidth)
        }
        if (image.containsWholeImage && isFinite(constraints.maxHeight)) {
            height = Math.min(height, constraints.maxHeight)
        }

        const painter = image.drawer.painter
        // @SuppressWarnings("implicit-truthiness")
        if (painter) {
            const widthWrapped = node.style.widthPolicy === SizePolicy.Wrapped
            const heightWrapped = node.style.heightPolicy === SizePolicy.Wrapped
            if (widthWrapped || heightWrapped) {
                const scale = image.imageScaleFactor
                if (widthWrapped && heightWrapped) {
                    width += (scale * painter.width)
                    height += (scale * painter.height)
                } else if (widthWrapped) {
                    width += image.keepAspectRatio && painter.height != 0
                        ? height * (painter.width / painter.height)
                        : (scale * painter.width)
                } else if (heightWrapped) {
                    height += image.keepAspectRatio && painter.width != 0
                        ? width * (painter.height / painter.width)
                        : (scale * painter.height)
                }
            }
        }

        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)
    }
}

export class LayerLayout implements Layout {
    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()
        node.recordLastConstraints(constraints)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        // Layer panes fill the window; their children are separate layout roots.
    }
}

/**
 * Shared layouts for common containers to lay out their components.
 */
export namespace Layouts {
    export const Box: BoxLayout = new BoxLayout()
    export const Layer: LayerLayout = new LayerLayout()
    export const Image: ImageLayout = new ImageLayout()
    export const Free: FreeLayout = new FreeLayout()
}
