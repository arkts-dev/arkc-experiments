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
import { memo } from 'arkui.incremental.runtime.annotations'
import { RuntimeProfiler } from 'arkui.incremental.runtime'
import {
    Constraints,
    Layout,
    LayoutViolation,
    SizePolicy,
    getHeightForConstraints,
    getWidthForConstraints,
    setNodePosition,
    setNodeSize,
} from '../../layout'
import {
    ComponentNode,
    UseLayout,
} from '../component'

/**
 * Applies a layout that sizes the node
 * and offsets its child through the given functions
 * instead of the measured box.
 * @param getX - horizontal offset of the child, from the child width
 * @param getY - vertical offset of the child, from the child height
 * @param getWidth - node size on the horizontal axis, from the measured width
 * @param getHeight - node size on the vertical axis, from the measured height
 */
@memo
export function UseAnimatedLayout(getX: (width: number) => number, getY: (height: number) => number, getWidth: (width: number) => number, getHeight: (height: number) => number): void {
    UseLayout(new AnimatedLayout(getX, getY, getWidth, getHeight))
}

/**
 * Sizes the node and places its child by the functions a transition supplies.
 */
class AnimatedLayout implements Layout {
    private readonly getX: (width: number) => number
    private readonly getY: (height: number) => number
    private readonly getWidth: (width: number) => number
    private readonly getHeight: (height: number) => number

    /**
     * Creates a layout over the given geometry functions.
     * @param getX - horizontal offset of the child, from the child width
     * @param getY - vertical offset of the child, from the child height
     * @param getWidth - size of the node on the horizontal axis, from the measured width
     * @param getHeight - size of the node on the vertical axis, from the measured height
     */
    constructor(getX: (width: number) => number, getY: (height: number) => number, getWidth: (width: number) => number, getHeight: (height: number) => number) {
        this.getX = getX
        this.getY = getY
        this.getWidth = getWidth
        this.getHeight = getHeight
    }

    /**
     * Measures the visible children,
     * then sizes the node through the given functions.
     */
    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()

        let width = getWidthForConstraints(node, constraints)
        let height = getHeightForConstraints(node, constraints)
        const children = node.components
        if (children.length > 0) {
            const widthWrapped = node.style.widthPolicy === SizePolicy.Wrapped
            const heightWrapped = node.style.heightPolicy === SizePolicy.Wrapped
            const padding = node.style.padding
            const childConstraints = constraints.withBounds(widthWrapped ? Infinity : width, heightWrapped ? Infinity : height, padding)
            for (const child of children) {
                if (child.style.visible) {
                    child.layout.measure(child, childConstraints)
                    if (widthWrapped) {
                        width = Math.max(width, child.boxWidth + padding.amountByX)
                    }
                    if (heightWrapped) {
                        height = Math.max(height, child.boxHeight + padding.amountByY)
                    }
                }
            }
        }
        node.recordLastConstraints(constraints)
        setNodeSize(node, this.getWidth(width), this.getHeight(height))
    }

    /**
     * Places the node at the given point
     * and offsets its child by the given functions,
     * on top of the node's padding.
     */
    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()
        setNodePosition(node, x, y)
        if (node.geometryDirty) {
            const padding = node.style.padding
            for (const child of node.components) {
                if (child.geometryDirty) {
                    child.layout.layout(child,
                        padding.start + this.getX(child.boxWidth),
                        padding.top + this.getY(child.boxHeight))
                }
            }
        }
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        // Absolute positioning: out-of-bounds and overlap are by design.
    }
}
