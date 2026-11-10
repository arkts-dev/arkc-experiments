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
import { assert } from 'debug'
import { clamp, similar } from '../utils'
import type { ComponentNode } from "../components/component"
import { HorizontalAlignment, VerticalAlignment } from './alignment'
import { Constraints } from "./constraints"
import { describeNode, debugNodeContext } from "./layoutViolation"
import { SizePolicy } from "./policy"
import { SemanticsDirtyTracker } from "../accessibility/semanticsDirty"

export function alignX(halign: HorizontalAlignment, boxWidth: number, childWidth: number, rtl: boolean): number {
    if (boxWidth !== childWidth) {
        switch (halign) {
            case HorizontalAlignment.Left:
                return 0
            case HorizontalAlignment.Center:
                return (boxWidth - childWidth) / 2
            case HorizontalAlignment.Right:
                return boxWidth - childWidth
            case HorizontalAlignment.Start:
                return rtl ? boxWidth - childWidth : 0
            case HorizontalAlignment.End:
                return !rtl ? boxWidth - childWidth : 0
        }
    }
    return 0
}

export function alignY(valign: VerticalAlignment, boxHeight: number, childHeight: number): number {
    if (boxHeight !== childHeight) {
        switch (valign) {
            case VerticalAlignment.Top:
                return 0
            case VerticalAlignment.Center:
                return (boxHeight - childHeight) / 2
            case VerticalAlignment.Bottom:
                return boxHeight - childHeight
        }
    }
    return 0
}

/**
 * Resizes a node to the suggested size.
 * @param node - node to resize
 * @param width - suggested width
 * @param height - suggested height
 * @returns `true` if size changed
 * @internal
 */
export function setNodeSizeAsIs(node: ComponentNode, width: number, height: number): boolean {
    // Message built inside the thunk: these run per node per pass, and an
    // eager template literal would tax every debug-build call even when the
    // assert passes
    assert(() => {
        if (!isFinite(width) || !isFinite(height)) {
            throw new Error(`node ${describeNode(node)} is measured with invalid size ` +
                `${width}x${height}\n${debugNodeContext(node)}`)
        }
        return true
    })
    // Negative finite suggestions are legitimate under over-constrained
    // layouts (padding/borders larger than the offered box — e.g. dense
    // schedule lists). Clamping to 0 keeps the node well-formed; the
    // overflow itself is already reported as a non-fatal [LAYOUT_ERROR]
    // violation by layoutValidation. Without the clamp a throw from here
    // propagates out of eventLoop and kills the whole renderer.
    if (width < 0) width = 0
    if (height < 0) height = 0
    const sizeChanged = !similar(node.boxWidth, width) || !similar(node.boxHeight, height)
    if (sizeChanged) {
        node.boxWidth = node.marginWidth = width.toFloat()
        node.boxHeight = node.marginHeight = height.toFloat()
        SemanticsDirtyTracker.current().markDirty()
        node.markGeometryDirty() // TODO try to get rid of it

        // for (const child of node.components) { // TODO check
        //    child.style.markGeometryDirty()
        // }
    }
    return sizeChanged
}

/**
 * Resizes a node with clamping the wrapped size.
 * @param node - node to resize
 * @param width - suggested width
 * @param height - suggested height
 * @returns `true` if size changed
 * @internal
 */
export function setNodeSize(node: ComponentNode, width: number, height: number): boolean {
    const style = node.style
    return setNodeSizeAsIs(
        node,
        style.widthPolicy === SizePolicy.Wrapped ? clamp(width, style.minWidth, style.maxWidth) : width,
        style.heightPolicy === SizePolicy.Wrapped ? clamp(height, style.minHeight, style.maxHeight) : height)
}

export function setNodePosition(node: ComponentNode, x: number, y: number): boolean {
    assert(() => {
        if (!isFinite(x) || !isFinite(y)) {
            throw new Error(`node ${describeNode(node)} is positioned at invalid point ` +
                `${x},${y}\n${debugNodeContext(node)}`)
        }
        return true
    })
    const positionChanged = !similar(node.localX, x) || !similar(node.localY, y)
    if (positionChanged) {
        node.setLocalPosition(x.toFloat(), y.toFloat())
        SemanticsDirtyTracker.current().markDirty()
    }
    return positionChanged
}

export function getWidthForConstraints(node: ComponentNode, constraints: Constraints): number {
    // If size policy is not Wrapped set max possible size
    const style = node.style
    switch (style.widthPolicy) {
        case SizePolicy.Fixed:
            return style.width
        case SizePolicy.Stretched:
            let width = clamp(constraints.maxWidth, style.minWidth, style.maxWidth)
            if (width === Infinity) {
                // resolved bound of the closest bounded constraints ancestor (offsets
                // already subtracted at construction); Infinity = measured inside [Wrapped]
                width = constraints.closestParentMaxWidth
                if (width === Infinity) return 0
                width = Math.max(0, width)
            }
            const percent = style.widthPercent
            return isFinite(percent) ? width * percent / 100 : width
        case SizePolicy.Wrapped:
        default:
            // return horizontal paddings as a minimal width
            return style.padding.amountByX
    }
}

export function getHeightForConstraints(node: ComponentNode, constraints: Constraints): number {
    // If size policy is not Wrapped set max possible size

    const style = node.style
    switch (style.heightPolicy) {
        case SizePolicy.Fixed:
            return style.height
        case SizePolicy.Stretched:
            let height = clamp(constraints.maxHeight, style.minHeight, style.maxHeight)
            if (height === Infinity) {
                height = constraints.closestParentMaxHeight
                if (height === Infinity) return 0; // [Stretched] component is measured inside [Wrapped]
                height = Math.max(0, height)
            }
            const percent = style.heightPercent
            return isFinite(percent) ? height * percent / 100 : height
        case SizePolicy.Wrapped:
        default:
            // return vertical paddings as a minimal height
            return style.padding.amountByY
    }
}

const EPSILON = 0.0001

export function nearEqual(a: number, b: number, epsilon: number = EPSILON): boolean {
    return similar(a, b, epsilon)
}

export function nearZero(a: number, epsilon: number = EPSILON): boolean {
    return similar(a, 0, epsilon)
}

export function nearEqualOrLess(a: number, b: number, epsilon: number = EPSILON): boolean {
    return similar(a, b, epsilon) ? true : a < b
}

export function nearEqualOrGreater(a: number, b: number, epsilon: number = EPSILON): boolean {
    return similar(a, b, epsilon) ? true : a > b
}

export function stronglyLess(a: number, b: number, epsilon: number = EPSILON): boolean {
    return similar(a, b, epsilon) ? false : a < b
}

export function stronglyGreater(a: number, b: number, epsilon: number = EPSILON): boolean {
    return similar(a, b, epsilon) ? false : a > b
}
