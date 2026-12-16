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
import { isRTL } from "../i18n/context"
import { Style } from "../components/style"
import { ThemeStyle, MergeStyles } from "../theme/theme"
import { BoxLayout, Layout } from "./layout"
import { Alignment, HorizontalAlignment, VerticalAlignment, horizontalAlignment, verticalAlignment } from "./alignment"
import { SizePolicy } from "./policy"
import { alignX, alignY } from "./utils"

/**
 * Style options for [ZStack].
 *
 * `alignment` positions every child within the ZStack's bounds; all other fields
 * (size, padding, background, etc.) apply to the container itself.
 */
export interface ZStackStyle extends Style {
    /**
     * The alignment of every child within this container. Defaults to [Alignment.Center].
     */
    // @SuppressWarnings("optional-interface-property")
    alignment?: Alignment
}

/**
 * A [BoxLayout] that places each child against the same container rect using a single
 * container-level alignment, with no sequential offset — so children overlap on the z-axis.
 *
 * Inherits measure/measureChildren/layout from [BoxLayout] unchanged: each child is measured
 * against the full container size (minus padding), and the container itself is positioned
 * normally. Only child placement is overridden.
 * @internal
 */
export class ZStackLayoutImpl extends BoxLayout {
    readonly halign: HorizontalAlignment
    readonly valign: VerticalAlignment

    constructor(alignment: Alignment) {
        super()
        this.halign = horizontalAlignment(alignment)
        this.valign = verticalAlignment(alignment)
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        for (const child of children) {
            if (child.style.visible) {
                child.layout.layout(
                    child,
                    x + alignX(this.halign, width, child.boxWidth, this._rtl),
                    y + alignY(this.valign, height, child.boxHeight))
            }
        }
    }
}

/**
 * Creates a [ZStackLayoutImpl] for the given alignment. Memoized so the same alignment yields
 * the same layout instance across recomputations, mirroring [FlowLayout].
 * @param alignment - the alignment of every child within the container. Defaults to [Alignment.Center].
 */
@memo
export function ZStackLayout(alignment?: Alignment): Layout {
    const layout = new ZStackLayoutImpl(alignment ?? Alignment.Center)
    layout._rtl = isRTL()
    return layout
}

/**
 * A container that overlays its children on the z-axis, like SwiftUI's `ZStack` or
 * CSS `position: relative` with absolutely-positioned children.
 *
 * Children stack in declaration order: the first child is the back layer, the last child is
 * the front layer (draw order is declaration order). Each child is positioned within the
 * ZStack's bounds according to `alignment`.
 *
 * By default a ZStack sizes itself to its largest child (`SizePolicy.Wrapped`), matching
 * SwiftUI `ZStack`, Compose `Box`, and Flutter `Stack`. Pass an explicit size policy
 * (`sizePolicy: SizePolicy.Stretched`) or an explicit `width`/`height` to override.
 *
 * Example:
 * ```
 * ZStack({ width: 100, height: 100, alignment: Alignment.Center }) {
 *     Image("avatar.png")              // back layer
 *     Text("✓", { color: Color.White }) // front layer (badge)
 * }
 * ```
 *
 * @param style - options to modify the container; `alignment` positions every child.
 * @param content - children, overlaid in declaration order.
 */
@memo
export function ZStack(
    style?: ZStackStyle,
    @memo
    content?: () => void
): void {
    // Resolve style fields once, up front (consistent with how Flow/Container feed style into
    // their layout), so the layout factory receives the actual values rather than re-reading
    // them inside the attach callback.
    const alignment = style?.alignment ?? Alignment.Center
    const widthPolicy = style?.widthPolicy ?? style?.sizePolicy ?? SizePolicy.Wrapped
    const heightPolicy = style?.heightPolicy ?? style?.sizePolicy ?? SizePolicy.Wrapped
    Component(ThemeStyle("Container"), () => {
        UseComponentInfo({ name: "ZStack" })
        UseLayout(ZStackLayout(alignment))
        UseStyle(MergeStyles({ widthPolicy, heightPolicy } as ZStackStyle, style))
        content?.()
    })
}
