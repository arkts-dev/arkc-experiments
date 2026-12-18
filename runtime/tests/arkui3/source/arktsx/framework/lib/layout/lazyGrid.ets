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
import { contextLocalScope, contextNode, NodeAttach } from "arkui.incremental.runtime"
import { ComponentType } from "../components/types"
import { Component, OnResize, UseLayout, UseStyle } from "../components/component"
import { ThemeStyle } from "../theme/theme"
import { LazyNode, UseLazyScrollState } from "./LazyComponent"
import { orientationFromGridDirection } from "./gridDirection"
import { Orientation, SizePolicy } from "./policy"
import { InternalNamedStates } from "../utils/names"
import { UseFlowLayout } from "./flow"
import { LazyGridItemsLayoutImpl } from "./LazyItemsLayout"
import { ensureOriented, lazyGridStyle, LazyGridStyle, LazyScrollableGridStyle } from "./lazyGridStyle"
import { rememberLazyScrollAdapter } from "./LazyScrollAdapter"
import { Lengths, Length, LengthType } from "../graphics/length"
import { GridDirection } from "./gridDirection"
import type { ComponentBoundsChangedEvent, Style } from "../components/style"

@memo()
export function LazyScrollableGrid(
    style: LazyScrollableGridStyle,
    @memo()
    content?: () => void
): void {
    const adapter = style.lazy.adapter ?? rememberLazyScrollAdapter()
    const orientedStyle: LazyScrollableGridStyle = ensureOriented(style)
    const flowStyle: LazyGridStyle = lazyGridStyle(orientedStyle)
    Component(ThemeStyle("Container"), () => {
        UseFlowLayout(orientedStyle, adapter)
        LazyGrid(flowStyle, content)
    })
}

@memo()
function LazyGrid(
    style: LazyGridStyle,
    @memo()
    content?: () => void
): void {
    NodeAttach(() => new LazyGridNode(), (node: LazyGridNode) => {
        node.setGridStyle(style)
        UseLazyGridItemsLayout(style)
        OnResize((_event: ComponentBoundsChangedEvent) => node.onResize())
        contextLocalScope(InternalNamedStates.LAZY_SCOPE_OPTIONS, style.lazy, () => content?.())
    })
}

@memo()
function UseLazyGridItemsLayout(style: LazyGridStyle): void {
    const columns: Lengths = getColumnLengthsForStyle(style)
    const rows: Lengths = getRowLengthsForStyle(style)
    const direction = style.direction ?? GridDirection.Row
    const orientation = orientationFromGridDirection(direction)
    UseLayout(new LazyGridItemsLayoutImpl(direction, columns, rows))
    UseStyle({
        widthPolicy: orientation == Orientation.Vertical ? SizePolicy.Stretched : SizePolicy.Wrapped,
        heightPolicy: orientation == Orientation.Vertical ? SizePolicy.Wrapped : SizePolicy.Stretched,
    } as Style)
    const node = contextNode<LazyNode>(ComponentType.LazyNode)
    // @SuppressWarnings("implicit-truthiness")
    if (style.lazy) {
        node.useOptions(style.lazy)
    }
    const adapter = style.lazy?.adapter
    if (adapter) {
        UseLazyScrollState(adapter, orientation)
    }
}

@memo()
function getColumnLengthsForStyle(style: LazyGridStyle): Lengths {
    return parseLengths(style.columnsTemplate, style.columns, style.columnsGap)
}

@memo()
function getRowLengthsForStyle(style: LazyGridStyle): Lengths {
    return parseLengths(style.rowsTemplate, style.rows, style.rowsGap)
}

function parseLengths(template?: string, count?: number, gap?: number): Lengths {
    if (template !== undefined && template.length > 0) {
        const lengths = Lengths.parse(template)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = new Length(LengthType.Pixels, gap)
        return lengths
    }
    // @SuppressWarnings("implicit-truthiness")
    if (count) {
        const lengths = Lengths.createEqual(count)
        // @SuppressWarnings("implicit-truthiness")
        if (gap) lengths.gap = new Length(LengthType.Pixels, gap)
        return lengths
    }
    return Lengths.create()
}

class LazyGridNode extends LazyNode {
    private _direction: GridDirection = GridDirection.Row
    private _rowsGap: number = 0
    private _columnsGap: number = 0

    constructor() {
        super()
    }

    setGridStyle(style: LazyGridStyle): void {
        this._direction = style.direction ?? GridDirection.Row
        this._rowsGap = style.rowsGap ?? 0
        this._columnsGap = style.columnsGap ?? 0
    }

    override gap(): number {
        return this.orientation() == Orientation.Vertical ? this._rowsGap : this._columnsGap
    }

    override orientation(): Orientation {
        return orientationFromGridDirection(this._direction)
    }
}
