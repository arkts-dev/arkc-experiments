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
import { UseFlowLayout } from "./flow"
import { Orientation, SizePolicy } from "./policy"
import { Component, OnResize, UseLayout, UseStyle } from "../components/component"
import type { ComponentBoundsChangedEvent, Style } from "../components/style"
import { ThemeStyle } from "../theme/theme"
import { assertFinite, assertNotNegative } from "../utils/assertUtils"
import { InternalNamedStates } from "../utils/names"
import { LazyNode, UseLazyScrollState } from "./LazyComponent"
import { contextLocalScope, contextNode, NodeAttach } from "arkui.incremental.runtime"
import { ComponentType } from "../components/types"
import { LazyListItemsLayoutImpl } from "./LazyItemsLayout"
import { LazyFlowListOptions, LazyFlowListStyle, LazyScrollableListStyle } from "./LazyListStyle"
import { Alignment } from "./alignment"
import { Layout } from "./layout"
import { LazyScrollAdapter, rememberLazyScrollAdapter } from "./LazyScrollAdapter"

/**
 * A lazy scrollable list component.
 *
 * The list items can only be defined with {@link Items} or its peer functions.
 *
 * The component features lazy loading capability, holding only a sub-sequence of items
 * at any time. A certain sub-sequence is defined by an {@link IntegerRange} class.
 * The {@link ItemsRanges} interface classifies the ranges used by lazy loading.
 *
 * In order to track lazy loading listen to the {@link ItemsRangesEvent} with
 * the {@link OnItemsRangesChange} listener.
 *
 * @param style the style of the lazy scrollable container
 *
 * @see Items
 * @see ItemsWithKey
 * @see ItemsByArray
 * @see OnItemsRangesChange
 * @see LazyScrollAdapter
 */
@memo()
export function LazyScrollableList(
    style: LazyScrollableListStyle,
    @memo()
    content?: () => void
): void {
    const adapter = style.lazy.adapter ?? rememberLazyScrollAdapter()
    const flowStyle: LazyFlowListStyle = {
        lazy: style.lazy,
        contentGap: style.contentGap,
        orientation: style.orientation,
        color: style.color,
    }

    Component(ThemeStyle("Container"), () => {
        UseFlowLayout(flowStyle, adapter)
        LazyList(flowStyle, content)
    })
}

/**
 * A lazy list component used in {@link LazyScrollableList}.
 */
@memo()
function LazyList(
    style: LazyFlowListStyle,
    @memo()
    content?: () => void
): void {
    NodeAttach(() => new LazyListNode(), (node: LazyListNode) => {
        UseLazyListItemsLayout(style)
        OnResize((_event: ComponentBoundsChangedEvent) => node.onResize())
        contextLocalScope(InternalNamedStates.LAZY_SCOPE_OPTIONS, style.lazy, () => content?.())
    })
}

@memo()
function UseLazyListItemsLayout(style: LazyFlowListStyle): void {
    UseLayout(LazyListItemsLayout(style.orientation, undefined, style.contentGap))
    UseLazyListStyle(style)
    // @SuppressWarnings("redundant-non-null-assertion")
    UseLazyScrollState(style.lazy!.adapter!, style.orientation ?? Orientation.Vertical)
}

/**
 * @internal
 */
@memo()
export function LazyListItemsLayout(orientation?: Orientation, alignment?: Alignment, gap?: number): Layout {
    const newAlignment = alignment ?? (orientation == Orientation.Horizontal ? Alignment.StartCenter : Alignment.CenterTop)
    return new LazyListItemsLayoutImpl(orientation ?? Orientation.Vertical, newAlignment, gap ?? 0)
}

/**
 * @internal
 */
@memo()
export function UseLazyListStyle(style: LazyFlowListStyle): void {
    const orientation = style.orientation ?? Orientation.Vertical
    UseStyle(ThemeStyle("Container"))
    UseStyle({
        widthPolicy: orientation == Orientation.Vertical ? SizePolicy.Stretched : SizePolicy.Wrapped,
        heightPolicy: orientation == Orientation.Vertical ? SizePolicy.Wrapped : SizePolicy.Stretched,
    } as Style)

    const node = contextNode<LazyNode>(ComponentType.LazyNode)
    // @SuppressWarnings("redundant-non-null-assertion")
    node.useOptions(style.lazy!)
}

/** @internal */
export class LazyListNode extends LazyNode {
    constructor() {
        super()
    }

    override gap(): number {
        return 0
    }

    override orientation(): Orientation {
        return Orientation.Vertical
    }

    @memo()
    useListOptions(style: LazyFlowListStyle): void {
        // @SuppressWarnings("redundant-non-null-assertion")
        super.useOptions(style.lazy!)

        if (style.contentGap !== undefined) {
            assertFinite(style.contentGap, 'LazyFlowListOptions.contentGap')
            assertNotNegative(style.contentGap, 'LazyFlowListOptions.contentGap')
        }
    }
}
