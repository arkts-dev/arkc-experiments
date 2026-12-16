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
import { RuntimeProfiler } from "arkui.incremental.runtime"
import { UseLayout, type ComponentNode } from "../components/component"
import { Constraints } from "./constraints"
import {
    getHeightForConstraints,
    getWidthForConstraints,
    setNodePosition,
    setNodeSize,
} from "./utils"
import { Layout } from "./layout"
import { SizePolicy } from "./policy"
import { LayoutViolation } from "./layoutViolation"

function measure(node: ComponentNode, constraints: Constraints): Placeable {
    node.layout.measure(node, constraints)
    return node
}

/**
 * [ChildMeasurable] provides info about measurable child.
 */
export interface MeasurableChild {
    /**
     * Width of the component after measure.
     */
    readonly width: float
    /**
     * Height of the component after measure.
     */
    readonly height: float
}

/**
 * [Measurable] provides info about measurable component such as list of children, constraints, size policy.
 * Based on this data user can set the resulting size of the measurable component.
 */
export interface Measurable {
    /**
     * List of children as array of [ChildMeasurable].
     */
    readonly children: ReadonlyArray<MeasurableChild>
    /**
     * Width size policy.
     */
    readonly widthPolicy: SizePolicy
    /**
     * Height size policy.
     */
    readonly heightPolicy: SizePolicy
    /**
     * Preliminary component width calculated by default.
     */
    readonly preliminaryWidth: float
    /**
     * Preliminary component height calculated by default.
     */
    readonly preliminaryHeight: float
    /**
     * Specifies component's location within container.
     * @param width Specified component width.
     * @param height Specified component height.
     */
    setSize(width: float, height: float): void
}

/**
 * [Placeable] provides info about component size and allows to specify component's location within container.
 */
export interface Placeable {
    /**
     * Measured width of the placeable.
     */
    readonly width: float
    /**
     * Measured height of the placeable.
     */
    readonly height: float
    /**
     * Specifies component's location within container.
     * @param x Coordinate by x-axis.
     * @param y Coordinate by y-axis.
     */
    place(x: float, y: float): void
}

class EasyLayout implements Layout {
    private measureFunc: (width: float, height: float, measurable: Measurable) => void
    private placeFunc: (width: float, height: float, placeable: ReadonlyArray<Placeable>) => void
    constructor(
        measure?: (width: float, height: float, measurable: Measurable) => void,
        place?: (width: float, height: float, placeable: ReadonlyArray<Placeable>) => void
    ) {
        this.measureFunc = measure ?? (() => {}) // no custom measure
        this.placeFunc = place ?? (() => {}) // no custom layout
    }

    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()
        const padding = node.style.padding
        const components = node.components
        let width = getWidthForConstraints(node, constraints)
        let height = getHeightForConstraints(node, constraints)
        const widthWrapped = node.style.widthPolicy === SizePolicy.Wrapped
        const heightWrapped = node.style.heightPolicy === SizePolicy.Wrapped

        for (let i = 0; i < components.length; i++) {
            const it = components[i]
            const placeable = measure(it, constraints)
            width = widthWrapped ? Math.max(width, placeable.width + padding.amountByX) : width
            height = heightWrapped ? Math.max(height, placeable.height + padding.amountByY) : height
        }

        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)

        this.measureFunc(constraints.maxWidth.toFloat(), constraints.maxHeight.toFloat(), node)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()
        setNodePosition(node, x, y)
        const padding = node.style.padding
        this.placeFunc(
            (node.boxWidth - padding.amountByX).toFloat(),
            (node.boxHeight - padding.amountByY).toFloat(),
            node.components
        )
        const components = node.components
        for (let i = 0; i < components.length; i++) {
            const placeable = components[i]
            placeable.layout.layout(placeable, placeable.x + padding.start, placeable.y + padding.top)
        }
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        // Easy layouts place children by user callback; no generic invariants to check.
    }
}

export interface LayoutFns {
    /**
     * Arrow function for measuring.
     * @param width Constraint width.
     * @param height Constraint height.
     * @param measurable Component as [Measurable], @see Measurable
     */
    // @SuppressWarnings("optional-interface-property")
    measure?: (width: float, height: float, measurable: Measurable) => void,
    /**
     * Arrow function for layout.
     * @param width Constraint width.
     * @param height Constraint height.
     * @param placeable List of placeable items, @see Placeable
     */
    // @SuppressWarnings("optional-interface-property")
    place?: (width: float, height: float, placeable: ReadonlyArray<Placeable>) => void
}

/**
 * Allows to create custom layout.
 * @param value 2 arrow function to create custom measure and custom layout.
 */
@memo
export function layout(value: LayoutFns): void {
    UseLayout(new EasyLayout(value.measure, value.place))
}
