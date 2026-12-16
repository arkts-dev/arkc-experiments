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

/**
 * Shared layout enums for A2UI components
 * These enums are used by both Row and Column components
 */

import {
    ComponentNode,
    Layout,
    BoxLayout,
    Constraints,
    Indents,
    SizePolicy,
    setNodeSize,
    setNodePosition,
} from "arktsx.ui"

/** Main axis alignment options */
export enum A2UIJustify {
    Center,
    End,
    SpaceAround,
    SpaceBetween,
    SpaceEvenly,
    Start,
    Stretch
}

/** Cross axis alignment options */
export enum A2UIAlign {
    Start,
    Center,
    End,
    Stretch
}

/** Layout direction */
export enum A2UIDirection {
    Horizontal, // Row: main axis is horizontal
    Vertical    // Column: main axis is vertical
}

/** Standalone enum parsing functions */
export function parseJustify(value: string): A2UIJustify | undefined {
    switch (value.toLowerCase()) {
        case "center": return A2UIJustify.Center
        case "end": return A2UIJustify.End
        case "spacearound": return A2UIJustify.SpaceAround
        case "spacebetween": return A2UIJustify.SpaceBetween
        case "spaceevenly": return A2UIJustify.SpaceEvenly
        case "start": return A2UIJustify.Start
        case "stretch": return A2UIJustify.Stretch
        default: return undefined
    }
}

export function parseAlign(value: string): A2UIAlign | undefined {
    switch (value.toLowerCase()) {
        case "start": return A2UIAlign.Start
        case "top": return A2UIAlign.Start     // spec alias for cross-axis top alignment
        case "center": return A2UIAlign.Center
        case "end": return A2UIAlign.End
        case "bottom": return A2UIAlign.End    // spec alias for cross-axis bottom alignment
        case "stretch": return A2UIAlign.Stretch
        default: return undefined
    }
}


/**
 * WeightedFlowLayout distributes ALL available content space on main axis proportionally to flowWeight.
 * If flowWeight is missing or <= 0, it is treated as 1.
 *
 * Behavior:
 * - For A2UIJustify == Stretch: Distributes all available space proportionally to flowWeight
 * - For A2UIJustify != Stretch: Measures children with any size they need, then arranges whitespaces according to A2UIJustify
 */
export class WeightedFlowLayout extends BoxLayout {
    readonly direction: A2UIDirection
    readonly justify: A2UIJustify
    readonly align: A2UIAlign
    readonly gap: number

    constructor(
        direction: A2UIDirection,
        justify: A2UIJustify,
        align: A2UIAlign,
        gap: number = 0
    ) {
        super()
        this.direction = direction
        this.justify = justify
        this.align = align
        this.gap = gap
    }

    /**
     * Measure phase: calculate container and child sizes
     */
    protected override measureChildren(node: ComponentNode, constraints: Constraints, children: readonly ComponentNode[], width: number, height: number): void {
        const padding = node.style.padding
        const isRow = this.direction === A2UIDirection.Horizontal

        const mainWrapped = isRow
            ? node.style.widthPolicy === SizePolicy.Wrapped
            : node.style.heightPolicy === SizePolicy.Wrapped
        const crossWrapped = isRow
            ? node.style.heightPolicy === SizePolicy.Wrapped
            : node.style.widthPolicy === SizePolicy.Wrapped

        // Calculate total available space for distribution
        const containerMainSize = mainWrapped
            ? (isRow ? constraints.maxWidth : constraints.maxHeight)
            : (isRow ? width : height)

        // Calculate distributable space (container - padding - gaps)
        const mainPadding = isRow ? padding.amountByX : padding.amountByY
        const visibleChildren = children.filter(c => c.style.visible)
        const totalGapSpace = visibleChildren.length > 1 ? this.gap * (visibleChildren.length - 1) : 0.0
        const distributableSpace = containerMainSize - mainPadding - totalGapSpace

        let outerWidth = node.style.widthPolicy === SizePolicy.Wrapped ? constraints.maxWidth : width
        let outerHeight = node.style.heightPolicy === SizePolicy.Wrapped ? constraints.maxHeight : height

        // Preserve the incoming min constraints (e.g. a fixed-height offer from a
        // Stretch parent). `Constraints.bounds(width, height)` resets min to 0, which
        // drops the parent's fixed-size offer and makes a Wrapped child wrap to its
        // content instead of filling (measureNonStretch sizes to Math.max(content, min)).
        let nextConstraints = Constraints.bounds(constraints.minWidth, outerWidth, constraints.minHeight, outerHeight, constraints)

        if (this.justify === A2UIJustify.Stretch && distributableSpace > 0 && isFinite(distributableSpace) && visibleChildren.length > 0) {
            // Stretch mode: Distribute all available space proportionally to flowWeight
            this.measureStretch(node, nextConstraints, padding, isRow, distributableSpace, visibleChildren, mainWrapped, crossWrapped, width, height)
        } else {
            // Non-stretch mode: Measure children with any size they need
            this.measureNonStretch(
                node, nextConstraints,
                padding,
                isRow,
                visibleChildren,
                crossWrapped,
                mainWrapped,
                width, height
            )
        }
    }

    /**
     * Measure children in Stretch mode - distribute all available space proportionally
     */
    private measureStretch(
        node: ComponentNode,
        constraints: Constraints,
        padding: Indents,
        isRow: boolean,
        distributableSpace: number,
        visibleChildren: ComponentNode[],
        mainWrapped: boolean,
        crossWrapped: boolean,
        width: number,
        height: number,
    ): void {
        let crossSize = isRow ? padding.amountByY : padding.amountByX

        // Calculate total flowWeight (treating missing or <= 0 as 1)
        let totalFlowWeight = 0.0
        for (const child of visibleChildren) {
            const flowWeight = child.style.flowWeight
            totalFlowWeight += flowWeight > 0.001 ? flowWeight : 1.0
        }

        // Measure each child with allocated space
        for (const child of visibleChildren) {
            const flowWeight = child.style.flowWeight
            const effectiveWeight = flowWeight > 0 ? flowWeight : 1.0
            const allocatedSpace = (distributableSpace * effectiveWeight) / totalFlowWeight

            const baseConstraints = Constraints.someThatFitsWithOffset(constraints, padding.amountByX, padding.amountByY)
            const crossMax = isRow ? baseConstraints.maxHeight : baseConstraints.maxWidth
            let childConstraints = isRow ? baseConstraints.withFixedWidth(allocatedSpace) : baseConstraints.withFixedHeight(allocatedSpace)
            if (this.align === A2UIAlign.Stretch && isFinite(crossMax)) {
                childConstraints = isRow ? childConstraints.withFixedHeight(crossMax) : childConstraints.withFixedWidth(crossMax)
            }
            this.measureChild(child, childConstraints)

            const childCrossSize = isRow ? child.boxHeight : child.boxWidth
            crossSize = Math.max(crossSize, childCrossSize + (isRow ? padding.amountByY : padding.amountByX))
        }

        // Determine container cross size
        const containerCrossSize = crossWrapped
            ? (isRow ? constraints.clampHeight(crossSize) : constraints.clampWidth(crossSize))
            : (isRow ? height : width)

        // Set final container size
        const containerMainSize = mainWrapped
            ? (isRow ? constraints.maxWidth : constraints.maxHeight)
            : (isRow ? width : height)

        if (isRow) {
            setNodeSize(node, containerMainSize, containerCrossSize)
        } else {
            setNodeSize(node, containerCrossSize, containerMainSize)
        }
    }

    /**
     * Measure children in non-Stretch mode - first measure non-stretched children,
     * then distribute available space equally among stretched children
     */
    private measureNonStretch(
        node: ComponentNode,
        constraints: Constraints,
        padding: Indents,
        isRow: boolean,
        visibleChildren: ComponentNode[],
        crossWrapped: boolean,
        mainWrapped: boolean,
        width: number,
        height: number,
    ): void {
        let mainSize = isRow ? padding.amountByX : padding.amountByY
        let crossSize = isRow ? padding.amountByY : padding.amountByX

        // Separate children into non-stretched and stretched groups
        const nonStretchedChildren: ComponentNode[] = []
        const percentBasedChildren: ComponentNode[] = []
        const stretchedChildren: ComponentNode[] = []

        for (const child of visibleChildren) {
            const childMainPolicy = isRow ? child.style.widthPolicy : child.style.heightPolicy
            const childMainPercent = isRow ? child.style.widthPercent : child.style.heightPercent
            if (childMainPercent > 0 && isFinite(childMainPercent)) {
                percentBasedChildren.push(child)
            } else if (childMainPolicy === SizePolicy.Stretched) {
                stretchedChildren.push(child)
            } else {
                nonStretchedChildren.push(child)
            }
        }

        // First pass: measure all non-stretched children
        let gapOffset = 0
        for (const child of nonStretchedChildren) {
            let mainOffset = mainSize + gapOffset
            let childConstraints = Constraints.someThatFitsWithOffset(
                constraints,
                isRow ? mainOffset : padding.amountByX,
                isRow ? padding.amountByY : mainOffset
            )
            if (this.align === A2UIAlign.Stretch) {
                const crossMax = isRow ? childConstraints.maxHeight : childConstraints.maxWidth
                if (isFinite(crossMax)) {
                    childConstraints = isRow ? childConstraints.withFixedHeight(crossMax) : childConstraints.withFixedWidth(crossMax)
                }
            }

            this.measureChild(child, childConstraints)

            const childMainSize = isRow ? child.boxWidth : child.boxHeight
            const childCrossSize = isRow ? child.boxHeight : child.boxWidth

            if (childCrossSize == NaN) { // always false
                // See the arktsx/a2ui-browser/resources/mcdonalds/mcdonalds_query_meals_4x3_01.json example
                console.log(`[DEBUG] TODO: I have no idea why, but removing these lines breaks the layout code, even if it is never called (╯°□°）╯︵ ┻━┻)`)
            }

            mainSize += childMainSize
            crossSize = Math.max(crossSize, childCrossSize + (isRow ? padding.amountByY : padding.amountByX))
            gapOffset = (gapOffset.toDouble() + this.gap).toInt()
        }

        // Compute available size for stretched children (accounting for all gaps)
        const containerMainMaxSize = isRow ? constraints.maxWidth : constraints.maxHeight
        const totalGaps = (visibleChildren.length - 1) * this.gap
        let availableSize = containerMainMaxSize - mainSize - totalGaps

        // Second pass: measure children with percent-based size, computing the size as a percent of available space
        if (percentBasedChildren.length > 0 && availableSize > 0) {
            let distributableSize = availableSize
            for (const child of percentBasedChildren) {
                const baseConstraints = Constraints.someThatFitsWithOffset(constraints, padding.amountByX, padding.amountByY)
                const crossMax = isRow ? baseConstraints.maxHeight : baseConstraints.maxWidth
                let childConstraints = isRow ? baseConstraints.withWidthBounds(0, distributableSize) : baseConstraints.withHeightBounds(0, distributableSize)
                if (this.align === A2UIAlign.Stretch && isFinite(crossMax)) {
                    childConstraints = isRow ? childConstraints.withFixedHeight(crossMax) : childConstraints.withFixedWidth(crossMax)
                }

                this.measureChild(child, childConstraints)

                const childMainSize = isRow ? child.boxWidth : child.boxHeight
                const childCrossSize = isRow ? child.boxHeight : child.boxWidth

                mainSize += childMainSize
                crossSize = Math.max(crossSize, childCrossSize + (isRow ? padding.amountByY : padding.amountByX))
                availableSize -= childMainSize
            }
        }

        // Third pass: measure stretched children with equally distributed space
        if (stretchedChildren.length > 0 && availableSize > 0) {
            const stretchedChildSize = availableSize / stretchedChildren.length

            for (const child of stretchedChildren) {
                const baseConstraints = Constraints.someThatFitsWithOffset(constraints, padding.amountByX, padding.amountByY)
                const crossMax = isRow ? baseConstraints.maxHeight : baseConstraints.maxWidth
                let childConstraints = isRow ? baseConstraints.withFixedWidth(stretchedChildSize) : baseConstraints.withFixedHeight(stretchedChildSize)
                if (this.align === A2UIAlign.Stretch && isFinite(crossMax)) {
                    childConstraints = isRow ? childConstraints.withFixedHeight(crossMax) : childConstraints.withFixedWidth(crossMax)
                }

                this.measureChild(child, childConstraints)

                const childMainSize = isRow ? child.boxWidth : child.boxHeight
                const childCrossSize = isRow ? child.boxHeight : child.boxWidth

                mainSize += childMainSize
                crossSize = Math.max(crossSize, childCrossSize + (isRow ? padding.amountByY : padding.amountByX))
            }
        }

        // Add all gaps between children
        if (visibleChildren.length > 1) {
            mainSize += totalGaps
        }

        // Determine container sizes
        const mainMin = isRow ? constraints.minWidth : constraints.minHeight
        const mainMax = isRow ? constraints.maxWidth : constraints.maxHeight
        const crossMin = isRow ? constraints.minHeight : constraints.minWidth
        const crossMax = isRow ? constraints.maxHeight : constraints.maxWidth

        // Wrapped containers report their content-driven size without an upper
        // clamp on purpose: streamed A2UI content may exceed the parent's max
        // constraint, and the surrounding scroll container is responsible for
        // making the overflow reachable. Clamping here would silently truncate
        // content that has nowhere else to go.
        const containerMainSize = mainWrapped
            ? Math.max(mainSize, mainMin)
            : (isRow ? width : height)

        const containerCrossSize = crossWrapped
            ? Math.max(crossSize, crossMin)
            : (isRow ? height : width)

        // Set final container size
        if (isRow) {
            setNodeSize(node, containerMainSize, containerCrossSize)
        } else {
            setNodeSize(node, containerCrossSize, containerMainSize)
        }
    }

    /**
     * Layout phase: position children based on A2UIJustify and A2UIAlign
     */
     protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        const padding = node.style.padding
        const isRow = this.direction === A2UIDirection.Horizontal

        const containerMainSize = isRow ? node.boxWidth : node.boxHeight
        const containerCrossSize = isRow ? node.boxHeight : node.boxWidth

        // Calculate content size
        let contentMainSize = 0.0
        const visibleChildren: ComponentNode[] = []

        for (const child of children) {
            if (!child.style.visible) continue
            visibleChildren.push(child)

            const childMainSize = isRow ? child.boxWidth : child.boxHeight
            contentMainSize += childMainSize
        }

        if (visibleChildren.length > 1) {
            contentMainSize += this.gap * (visibleChildren.length - 1)
        }

        // Calculate main axis offset based on A2UIJustify
        let mainOffset: number
        const availableSpace = containerMainSize - contentMainSize - (isRow ? padding.amountByX : padding.amountByY)
        const startPadding = isRow ? padding.start : padding.top

        switch (this.justify) {
            case A2UIJustify.Start:
                mainOffset = startPadding
                break
            case A2UIJustify.End:
                mainOffset = startPadding + availableSpace
                break
            case A2UIJustify.Center:
                mainOffset = startPadding + availableSpace / 2
                break
            case A2UIJustify.SpaceBetween:
                mainOffset = startPadding
                break
            case A2UIJustify.SpaceAround:
                mainOffset = startPadding + availableSpace / (2 * visibleChildren.length)
                break
            case A2UIJustify.SpaceEvenly:
                mainOffset = startPadding + availableSpace / (visibleChildren.length + 1)
                break
            case A2UIJustify.Stretch:
                mainOffset = startPadding
                break
        }

        // Calculate gap for space distribution
        let spaceGap = this.gap
        if (visibleChildren.length > 1) {
            // @SuppressWarnings("non-exhaustive-switch")
            switch (this.justify) {
                case A2UIJustify.SpaceBetween:
                    spaceGap += availableSpace / (visibleChildren.length - 1)
                    break
                case A2UIJustify.SpaceAround:
                    spaceGap += availableSpace / visibleChildren.length
                    break
                case A2UIJustify.SpaceEvenly:
                    spaceGap += availableSpace / (visibleChildren.length + 1)
                    break
            }
        }

        // Position children
        for (let i = 0; i < visibleChildren.length; i++) {
            const child = visibleChildren[i]
            const childMainSize = isRow ? child.boxWidth : child.boxHeight
            const childCrossSize = isRow ? child.boxHeight : child.boxWidth

            // Calculate cross axis position based on A2UIAlign
            let crossOffset: number
            const crossPadding = isRow ? padding.top : padding.start
            const availableCrossSpace = containerCrossSize - childCrossSize - (isRow ? padding.amountByY : padding.amountByX)

            switch (this.align) {
                case A2UIAlign.Start:
                    crossOffset = crossPadding
                    break
                case A2UIAlign.End:
                    crossOffset = crossPadding + (availableCrossSpace)
                    break
                case A2UIAlign.Center:
                    crossOffset = crossPadding + (availableCrossSpace / 2)
                    break
                case A2UIAlign.Stretch:
                    // Child was already sized to stretch during measure
                    crossOffset = crossPadding
                    break
            }

            // Layout child
            if (isRow) {
                child.layout.layout(child, mainOffset, crossOffset)
            } else {
                child.layout.layout(child, crossOffset, mainOffset)
            }

            // Move to next position
            mainOffset += childMainSize + spaceGap
        }
    }
}
