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
import { Component, ComponentNode, UseLayout, UseStyle, UseComponentInfo } from "../components/component"
import { appendDefinedStyle, Style } from '../components/style'
import { ThemeStyle } from "../theme/theme"
import { isRTL } from "../i18n/context"
import { Alignment, VerticalAlignment, HorizontalAlignment, verticalAlignment, horizontalAlignment, makeAlignment } from "./alignment"
import { Constraints } from "./constraints"
import { BoxLayout, Layout } from "./layout"
import { ScrollAdapter, UseScrollAdapter } from "./scrollAdapter"
import { SizePolicy, Orientation } from "./policy"
import { alignX, alignY, setNodeSize } from "./utils"
import { ChildOverlapViolation, LayoutViolation, BOUNDS_TOLERANCE, describeNode } from "./layoutViolation"
import { StableLayer } from '../components/stableLayer'

//import { LazyScrollAdapter } from "./LazyScrollAdapter"

/**
 * Copies all defined FlowStyle properties from source to target, including base Style properties
 * via {@link appendDefinedStyle} and the additional FlowStyle-specific properties
 * (contentAlignment, contentGap, contentStretched, etc.).
 */
export function appendDefinedFlowStyle(target: OrientedFlowStyle, source: OrientedFlowStyle): void {
    appendDefinedStyle(target, source)
    if (source.contentAlignment !== undefined) target.contentAlignment = source.contentAlignment
    if (source.contentHorizontalAlignment !== undefined) target.contentHorizontalAlignment = source.contentHorizontalAlignment
    if (source.contentVerticalAlignment !== undefined) target.contentVerticalAlignment = source.contentVerticalAlignment
    if (source.contentGap !== undefined) target.contentGap = source.contentGap
    if (source.contentGapStretched !== undefined) target.contentGapStretched = source.contentGapStretched
    if (source.contentStretched !== undefined) target.contentStretched = source.contentStretched
    if (source.orientation !== undefined) target.orientation = source.orientation
    if (source.cacheable !== undefined) target.cacheable = source.cacheable
}

@memo
export function withOrientation(orientation: Orientation, style: OrientedFlowStyle): OrientedFlowStyle {
    if (style.orientation === orientation) return style
    const result: OrientedFlowStyle = {}
    appendDefinedFlowStyle(result, style)
    result.orientation = orientation // override existing orientation
    return result
}

/*
A container that places its children in a horizontal sequence.

[Row] wraps [Flow] with [Orientation.Horizontal]. Its counterpart is
[Column], which places children vertically. Both accept an
[OrientedFlowStyle] for configuring alignment, gaps, and sizing.

```ets
Row({ contentGap: 8, contentVerticalAlignment: VerticalAlignment.Center }) {
  Text("Left")
  Text("Center")
  Text("Right")
}
```

To make children fill available space equally, set
[SizePolicy.Stretched] on each child:

```ets
Row({ contentGap: 8 }) {
  Button({
    text: "Cancel", widthPolicy: SizePolicy.Stretched,
    buttonView: ButtonViewType.Outlined
  })
  Button({
    text: "OK", widthPolicy: SizePolicy.Stretched
  })
}
```

To split the space proportionally instead, give the stretched children
a [Style.flowWeight] (missing or non-positive weights count as 1):

```ets
Row({ contentGap: 8 }) {
  Button({ text: "Main", widthPolicy: SizePolicy.Stretched, flowWeight: 2 })
  Button({ text: "Side", widthPolicy: SizePolicy.Stretched, flowWeight: 1 })
}
```

Layout semantics: [Row] measures children at their intrinsic size.
Percentage [Style.widthSpec] ("25%") is **not** honored by [Row] /
[Column]. Free space is distributed in this priority order:
  1. Children with [widthPolicy] / [heightPolicy] = [SizePolicy.Stretched]
     expand to fill the available main-axis space, in proportion to their
     [Style.flowWeight] (equal shares when no child sets a weight).
  2. Otherwise, when [FlowStyle.contentGapStretched] is true, the gaps
     between children expand to fill the available space (children keep
     their intrinsic size).
  3. Otherwise, the gap stays at [FlowStyle.contentGap] and excess space
     remains at the end (subject to [contentHorizontalAlignment]).

See also: [Column], [Flow], [OrientedFlowStyle], [SizePolicy]
*/
@memo
export function Row(
    style: OrientedFlowStyle,
    @memo
    content: () => void
): void {
    Flow(withOrientation(Orientation.Horizontal, style), content)
}


/*
A container that places its children in a vertical sequence.

[Column] wraps [Flow] with [Orientation.Vertical]. Its counterpart is
[Row], which places children horizontally. Both accept an
[OrientedFlowStyle] for configuring alignment, gaps, and sizing.

```ets
Column({ contentGap: 12, contentHorizontalAlignment: HorizontalAlignment.Center }) {
  Text("Title", { fontSize: 24 })
  Text("Subtitle", { fontSize: 14, color: Color.Gray })
  Button({ text: "Got it", onClick: () => { dismiss() } })
}
```

Layout semantics: same as [Row] — children are measured at intrinsic
size, [Style.heightSpec] percentages are ignored, and free vertical
space is distributed via [SizePolicy.Stretched] on children (split by
[Style.flowWeight]) or [FlowStyle.contentGapStretched] on the column.
See [Row] for the full priority order.

See also: [Row], [Flow], [OrientedFlowStyle], [SizePolicy]
*/
@memo
export function Column(
    style: OrientedFlowStyle,
    @memo
    content: () => void
): void {
    Flow(withOrientation(Orientation.Vertical, style), content)
}

/**
 * A container that places its children sequentially.
 * @param style - options to modify the container's style
 * @param content - content of the container
 * @see Column
 * @see Row
 */
@memo
export function Flow(
    style: OrientedFlowStyle,
    @memo
    content: () => void
): void {
    if (style.cacheable == true) {
        StableLayer(ThemeStyle("Container"), () => {
            UseComponentInfo({ name: "Flow" })
            UseFlowLayout(style)
            content()
        })
    } else {
        Component(ThemeStyle("Container"), () => {
            UseComponentInfo({ name: "Flow" })
            UseFlowLayout(style)
            content()
        })
    }
}


/*
Style for [Row], [Column], and [Flow] containers. Extends [Style].

Use [contentAlignment] for combined axis positioning, or
[contentHorizontalAlignment] + [contentVerticalAlignment] for per-axis
control. Set [contentGap] for spacing between children.

See also: [OrientedFlowStyle], [Row], [Column]
*/
export interface FlowStyle extends Style {
    /** Combined horizontal+vertical alignment of all content within the container. */
    // @SuppressWarnings("optional-interface-property")
    contentAlignment?: Alignment
    /** Horizontal alignment of content. Overrides [contentAlignment]'s horizontal part. */
    // @SuppressWarnings("optional-interface-property")
    contentHorizontalAlignment?: HorizontalAlignment
    /** Vertical alignment of content. Overrides [contentAlignment]'s vertical part. */
    // @SuppressWarnings("optional-interface-property")
    contentVerticalAlignment?: VerticalAlignment
    /** Minimum gap between children in device-independent pixels.
        Horizontal for [Row], vertical for [Column]. Must be >= 0. */
    // @SuppressWarnings("optional-interface-property")
    contentGap?: number
    /** When true, gaps expand to fill available space.
        [SizePolicy.Stretched] children take priority over gap expansion. */
    // @SuppressWarnings("optional-interface-property")
    contentGapStretched?: boolean
    /** When true, wrapped children share the width/height of the widest/tallest child. */
    // @SuppressWarnings("optional-interface-property")
    contentStretched?: boolean
    /** When true, caches render resources from children into one to optimize draw calls
     * Attention: Experimental
    */
    // @SuppressWarnings("optional-interface-property")
    cacheable?: boolean
}

/*
Style for [Row] and [Column] containers. Extends [FlowStyle] with an
explicit orientation override.

Usually you don't set [orientation] directly — [Row] forces
[Orientation.Horizontal] and [Column] forces [Orientation.Vertical].
Use [Flow] directly if you need control over orientation.

See also: [FlowStyle], [Row], [Column], [Flow]
*/
export interface OrientedFlowStyle extends FlowStyle {
    /** Layout direction. [Row] forces [Orientation.Horizontal],
        [Column] forces [Orientation.Vertical]. */
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
}

/**
 * @param orientation - the orientation of child components flow
 * @param alignment - the alignment of whole content within this container
 * @param gap - the gap between components in device-independent pixels
 * @param gapStretched - specifies whether the gap can be automatically increased to fit the available space
 * @param scrollable - the scroll state that provides a scroll offset to lay out child components
 */
@memo
export function FlowLayout(orientation: Orientation,
                           alignment?: Alignment,
                           gap: number = 0,
                           gapStretched: boolean = false,
                           contentStretched: boolean = false,
                           adapter?: ScrollAdapter): Layout {
    const resolvedAlignment = alignment ?? (orientation === Orientation.Horizontal ? Alignment.StartCenter : Alignment.CenterTop)
    const layout = new FlowLayoutImpl(orientation, resolvedAlignment, gap, gapStretched, contentStretched, adapter)
    layout._rtl = isRTL()  // captured in @memo factory, re-runs when locale changes
    return layout
}

/**
 * @param orientation - orientation of children's placement
 * @param style - options to modify the container's style
 */
@memo
export function UseFlowLayout(style?: OrientedFlowStyle, adapter?: ScrollAdapter): void {
    const vertical = style?.orientation === Orientation.Vertical
    const orientation = vertical ? Orientation.Vertical : Orientation.Horizontal
    const halign = style?.contentHorizontalAlignment
    const valign = style?.contentVerticalAlignment
    const alignment = (valign === undefined && halign === undefined)
        ? style?.contentAlignment
        : makeAlignment(
            halign ?? (vertical ? HorizontalAlignment.Center : HorizontalAlignment.Start),
            valign ?? (vertical ? VerticalAlignment.Top : VerticalAlignment.Center))
    UseLayout(FlowLayout(orientation, alignment, style?.contentGap, style?.contentGapStretched, style?.contentStretched, adapter))
    // @SuppressWarnings("implicit-truthiness")
    if (adapter) {
        // @memo param: the guard does not narrow it for codegen; assert once.
        // @SuppressWarnings("redundant-non-null-assertion")
        const activeAdapter: ScrollAdapter = adapter!
        UseScrollAdapter(activeAdapter, orientation)
    }
    // @SuppressWarnings("implicit-truthiness")
    if (style) UseStyle(style)
}


/** A missing or non-positive flowWeight participates as an equal (weight 1) share. */
function effectiveFlowWeight(child: ComponentNode): number {
    const weight = child.style.flowWeight
    return weight > 0 ? weight : 1
}

/** @internal */
export class FlowLayoutImpl extends BoxLayout {
    readonly orientation: Orientation
    readonly alignment: Alignment
    readonly gap: number
    readonly gapStretched: boolean
    readonly contentStretched: boolean
    readonly adapter?: ScrollAdapter

    constructor(orientation: Orientation,
                alignment: Alignment,
                gap: number,
                gapStretched: boolean = false,
                contentStretched: boolean = false,
                adapter?: ScrollAdapter) {
        super()
        this.adapter = adapter
        this.contentStretched = contentStretched
        this.gapStretched = gapStretched
        this.gap = gap
        this.alignment = alignment
        this.orientation = orientation
        if (orientation != Orientation.Horizontal && orientation != Orientation.Vertical) throw new Error("unexpected orientation: " + orientation)
        if (!isFinite(gap) || (gap < 0)) throw new Error("unexpected gap: " + gap)
    }

    protected adjustGapCount(node: ComponentNode, gapCount: int): int {
        return gapCount
    }

    layout(node: ComponentNode, x: number, y: number): void {
        super.layout(node, x, y)
        this.adapter?.onLayout?.()
    }

    override debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        if (this.adapter != undefined) return // scrolled content lives out of the viewport by design
        super.debugDescribeChildViolations(node, out)

        const horizontal = this.orientation == Orientation.Horizontal
        const children = node.components
        for (let i = 0; i + 1 < children.length; i++) {
            const current = children[i]
            const next = children[i + 1]
            if (!current.style.visible || !next.style.visible) continue
            const currentEnd = horizontal ? current.localX + current.boxWidth : current.localY + current.boxHeight
            const nextStart = horizontal ? next.localX : next.localY
            if (nextStart < currentEnd - BOUNDS_TOLERANCE) {
                out.push(new ChildOverlapViolation(current.id, next.id,
                    `children ${current.id} and ${next.id} overlap in ${describeNode(node)}`))
            }
        }
    }

    protected override measureChildren(node: ComponentNode, constraints: Constraints, children: readonly ComponentNode[], width: number, height: number): void {
        const paddingX = node.style.padding.amountByX
        const paddingY = node.style.padding.amountByY
        const isRow = this.orientation === Orientation.Horizontal

        // Count visible children BEFORE measuring (needed for availableSize calculation)
        let visibleCount = 0
        for (const child of children) {
            if (child.style.visible) visibleCount++
        }
        let gapCount: int = visibleCount > 1 ? (visibleCount - 1).toInt() : 0
        gapCount = this.adjustGapCount(node, gapCount)

        // Calculate available size for children (container - padding - gaps on main axis)
        const widthWrapped = node.style.widthPolicy === SizePolicy.Wrapped
        const heightWrapped = node.style.heightPolicy === SizePolicy.Wrapped

        let availableWidth = (widthWrapped ? constraints.maxWidth : width) - paddingX;
        let availableHeight = (heightWrapped ? constraints.maxHeight : height) - paddingY;
        let availableMainSize = 0.0
        let availableCrossSize = 0.0
        if (isRow) {
            if (this.adapter != undefined) {
                availableWidth = Infinity
            } else {
                availableWidth -= gapCount.toDouble() * this.gap
            }
            availableMainSize = availableWidth
            availableCrossSize = availableHeight
        } else {
            if (this.adapter != undefined) {
                availableHeight = Infinity
            } else {
                availableHeight -= gapCount.toDouble() * this.gap
            }
            availableMainSize = availableHeight
            availableCrossSize = availableWidth
        }


        // Create child constraints with padding offset, cross axis bounded to the viewport
        const childConstraints = Constraints.someThatFitsWithOffset(constraints, paddingX, paddingY)
        const withCross = isRow ? childConstraints.withHeightBounds(0, availableCrossSize)
            : childConstraints.withWidthBounds(0, availableCrossSize)

        let mainContentSize = 0.0
        let crossContentSize = 0.0
        let totalFlowWeight = 0.0

        // First pass: measure non-stretched children
        for (const child of children) {
            if (!child.style.visible) continue

            // Skip stretched children for now
            const childMainPolicy = isRow ? child.style.widthPolicy : child.style.heightPolicy
            if (childMainPolicy === SizePolicy.Stretched) {
                totalFlowWeight += effectiveFlowWeight(child)
                continue
            }

            // availableMainSize shrinks per measured sibling
            const mainConstraints = isRow ? withCross.withWidthBounds(0, availableMainSize)
                : withCross.withHeightBounds(0, availableMainSize)
            this.measureChild(child, mainConstraints)

            const childMainSize = isRow ? child.boxWidth : child.boxHeight
            const childCrossSize = isRow ? child.boxHeight : child.boxWidth

            mainContentSize += childMainSize
            crossContentSize = Math.max(crossContentSize, childCrossSize)
            availableMainSize -= childMainSize
        }

        // Second pass: measure stretched children, splitting the remaining
        // space proportionally to flowWeight (equal shares by default)
        for (const child of children) {
            if (!child.style.visible) continue
            const childMainPolicy = isRow ? child.style.widthPolicy : child.style.heightPolicy
            if (childMainPolicy !== SizePolicy.Stretched) continue

            const stretchedSize = (availableMainSize * effectiveFlowWeight(child)) / totalFlowWeight
            const stretchedConstraints = isRow ? withCross.withWidthBounds(0, stretchedSize)
                : withCross.withHeightBounds(0, stretchedSize)
            this.measureChild(child, stretchedConstraints)

            const childMainSize = isRow ? child.boxWidth : child.boxHeight
            const childCrossSize = isRow ? child.boxHeight : child.boxWidth

            mainContentSize += childMainSize
            crossContentSize = Math.max(crossContentSize, childCrossSize)
        }

        // Add gaps to main content size
        mainContentSize += this.gap * gapCount

        // Add padding and calculate final container size
        let finalWidth: number
        let finalHeight: number

        if (isRow) {
            // Main axis = width
            if (widthWrapped) {
                // A Wrapped flow is intrinsically sized: its box reports the
                // measured content even when a bounded parent offered less.
                // Clamping down to maxWidth would make the box lie about the
                // content it draws (children still paint at their own sizes —
                // nothing clips unless the parent is clippable), and the
                // shrunken box then positions later siblings on top of the
                // drawn content. Only the parent's minimum expands a smaller
                // content; overflow itself is reported by layout validation.
                finalWidth = Math.max(mainContentSize + paddingX, constraints.minWidth)
            } else {
                finalWidth = width
            }

            // Cross axis = height
            if (heightWrapped) {
                finalHeight = Math.max(crossContentSize + paddingY, constraints.minHeight)
            } else {
                finalHeight = height
            }
        } else {
            // Main axis = height
            if (heightWrapped) {
                // Same intrinsic-size rule on the vertical main axis: never
                // clamp a Wrapped column's height below its content.
                finalHeight = Math.max(mainContentSize + paddingY, constraints.minHeight)
            } else {
                finalHeight = height
            }

            // Cross axis = width
            if (widthWrapped) {
                finalWidth = Math.max(crossContentSize + paddingX, constraints.minWidth)
            } else {
                finalWidth = width
            }
        }

        setNodeSize(node, finalWidth, finalHeight)

        // Update scroll adapter
        // @SuppressWarnings("implicit-truthiness")
        if (this.adapter) {
            const newViewSize = isRow ? (node.boxWidth - paddingX) : (node.boxHeight - paddingY)
            this.adapter!.contentSize = mainContentSize.toFloat()
            this.adapter!.viewSize = newViewSize.toFloat()
        }

        // TODO: contentStretched feature was removed (setNodeSize on children is invalid)
        // Need to reconsider how this feature should work.
        // Used in: contextMenu.ets, row.ets, column.ets, list.ets
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        let gapCount: int = -1
        let contentWidth: number = 0
        let contentHeight: number = 0
        for (const child of children) {
            if (child.style.visible) {
                switch (this.orientation) {
                    case Orientation.Horizontal:
                        if (child.boxWidth > 0) gapCount++
                        contentWidth += child.boxWidth
                        contentHeight = Math.max(contentHeight, child.boxHeight)
                        break
                    case Orientation.Vertical:
                        if (child.boxHeight > 0) gapCount++
                        contentWidth = Math.max(contentWidth, child.boxWidth)
                        contentHeight += child.boxHeight
                        break
                }
            }
        }
        let gap = this.gap
        if (gapCount > 0) {
            switch (this.orientation) {
                case Orientation.Horizontal:
                    contentWidth += gap * gapCount
                    if (this.gapStretched && width > contentWidth) {
                        gap += (width - contentWidth) / gapCount
                        contentWidth = width
                    }
                    break
                case Orientation.Vertical:
                    contentHeight += gap * gapCount
                    if (this.gapStretched && height > contentHeight) {
                        gap += (height - contentHeight) / gapCount
                        contentHeight = height
                    }
                    break
            }
        }
        this.layoutChildrenInContent(node, children, x + this.alignX(node, width, contentWidth), y + this.alignY(node, height, contentHeight), contentWidth, contentHeight, gap)
    }

    protected alignX(node: ComponentNode, availableWidth: number, contentWidth: number): number {
        // @SuppressWarnings("implicit-truthiness")
        if (this.adapter && this.orientation == Orientation.Horizontal) {
            let offset = -this.adapter!.getAdjustedOffset((contentWidth - availableWidth).toFloat(), true)
            /*
            // todo: temporary navigationRequest handling only for ScrollAdapter (LazyScrollAdapter handles the other way)
            if (!(this.adapter instanceof LazyScrollAdapter) && this.adapter.navigationRequest !== undefined) {
                let idx = this.adapter.navigationRequest?.index
                idx = Math.max(idx, 0)
                idx = Math.min(idx, node.components.length - 1)
                this.adapter.navigationRequest.index = idx
                const component = node.components[idx]
                if (component.style.visible) {
                    offset = node.components[0].localX
                    this.adapter.forceOffset(-offset, undefined, true)
                }
            }
            */
            return offset
        }
        return alignX(horizontalAlignment(this.alignment), availableWidth, contentWidth, this._rtl)
    }

    protected alignY(node: ComponentNode, availableHeight: number, contentHeight: number): number {

        // @SuppressWarnings("implicit-truthiness")
        if (this.adapter && this.orientation == Orientation.Vertical) {
            let offset = -this.adapter!.getAdjustedOffset((contentHeight - availableHeight).toFloat(), true)
            /*
            // todo: temporary navigationRequest handling only for ScrollAdapter (LazyScrollAdapter handles the other way)
            if (!(this.adapter instanceof LazyScrollAdapter) && this.adapter.navigationRequest !== undefined) {
                let idx = this.adapter.navigationRequest?.index
                idx = Math.max(idx, 0)
                idx = Math.min(idx, node.components.length - 1)
                this.adapter.navigationRequest.index = idx
                const component = node.components[idx]
                if (component.style.visible) {
                    offset = node.components[0].localY
                    this.adapter.forceOffset(-offset, undefined, true)
                }
            }
            */
            return offset
        }
        return alignY(verticalAlignment(this.alignment), availableHeight, contentHeight)
    }

    protected layoutChildrenInContent(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number, gap: number): void {
        const style = node.style
        // constant during the children placement loop — read once
        const nodeLocalX = node.localX
        const nodeLocalY = node.localY
        const nodeBoxWidth = node.boxWidth
        const nodeBoxHeight = node.boxHeight
        let stickPosition = this.orientation === Orientation.Horizontal
            ? style.padding.start
            : style.padding.top

        let topChildIndex = -1
        let bottomChildIndex = -1
        for (let index = 0; index < children.length; index++) {
            const child = children[index]
            const childStyle = child.style
            if (childStyle.visible) {
                switch (this.orientation) {
                    case Orientation.Horizontal: {
                        let childX = (childStyle.sticky && x < stickPosition) ? stickPosition : x
                        this.layoutChild(child, childX, y, undefined, height)
                        const startPoint = child.localX - nodeLocalX
                        if (topChildIndex < 0) {
                            if (startPoint + child.boxWidth > 0) {
                                topChildIndex = index
                            }
                        } else {
                            if (startPoint > nodeBoxWidth) {
                                bottomChildIndex = index
                            }
                        }

                        if (child.boxWidth > 0) {
                            x += child.boxWidth + gap
                        }
                        break
                    }
                    case Orientation.Vertical: {
                        let childY = (childStyle.sticky && y < stickPosition) ? stickPosition : y
                        this.layoutChild(child, x, childY, width, undefined)
                        const startPoint = child.localY - nodeLocalY
                        if (topChildIndex < 0) {
                            if (startPoint + child.boxHeight > 0) {
                                topChildIndex = index
                            }
                        } else {
                            if (startPoint > nodeBoxHeight) {
                                bottomChildIndex = index
                            }
                        }

                        if (child.boxHeight > 0) {
                            y += child.boxHeight + gap
                        }
                        break
                    }
                }
            }
        }
        // @SuppressWarnings("implicit-truthiness")
        if (this.adapter) {
            // todo: use both topChildIndex and bottomChildIndex as visibleRange
            this.adapter!.contentIndex = Math.max(topChildIndex, 0).toLong()

            /*
            // todo: temporary navigationRequest handling only for ScrollAdapter (LazyScrollAdapter handles the other way)
            if (!(this.adapter instanceof LazyScrollAdapter) && this.adapter.navigationRequest !== undefined) {
                const comp = node.components[this.adapter.navigationRequest.index]
                this.adapter.resolveNavigationRequest(Rectangle.makeXYWH(comp.localX, comp.localY, comp.boxWidth, comp.boxHeight))
            }
            */
        }
    }
}
