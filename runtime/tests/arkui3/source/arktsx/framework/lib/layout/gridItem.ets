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
import { NodeAttach } from "arkui.incremental.runtime"
import { ComponentNode, UseStyle } from "../components/component"
import { ComponentType } from "../components/types"
import { UseBoxLayout } from "./box"
import { SizePolicy } from "./policy"
import type { Style } from "../components/style"

export interface GridItemOptions {
    columnSpan: number
    rowSpan: number
}

@memo
export function GridItem(
    options?: GridItemOptions,
    @memo
    content?: () => void,
): void {
    NodeAttach(() => new GridItemNode(), (node: GridItemNode) => {
        UseBoxLayout()
        // Grids measure items with unbounded extent along the auto (flow)
        // axis; a node without its own size collapses to zero there under
        // the default stretched policy. The item wraps its content and the
        // grid positions it inside its (possibly joined) cell region.
        UseStyle({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
        } as Style)
        node.setColumnSpan(options?.columnSpan)
        node.setRowSpan(options?.rowSpan)
        content?.()
    })
}

export class GridItemNode extends ComponentNode {
    private options: GridItemOptions = {
        columnSpan: 1,
        rowSpan: 1,
    }

    constructor() {
        super(ComponentType.GridItemNode)
    }

    setColumnSpan(columnSpan: number = 1): void {
        if (this.options.columnSpan == columnSpan) return
        if (!Number.isInteger(columnSpan) || columnSpan < 1) throw new Error("illegal columnSpan: " + columnSpan)
        this.options.columnSpan = columnSpan
        this.markGeometryDirty()
    }

    setRowSpan(rowSpan: number = 1): void {
        if (this.options.rowSpan == rowSpan) return
        if (!Number.isInteger(rowSpan) || rowSpan < 1) throw new Error("illegal rowSpan: " + rowSpan)
        this.options.rowSpan = rowSpan
        this.markGeometryDirty()
    }

    static getColumnSpan(node: ComponentNode): number {
        return node instanceof GridItemNode ? node.options.columnSpan : 1
    }

    static getRowSpan(node: ComponentNode): number {
        return node instanceof GridItemNode ? node.options.rowSpan : 1
    }
}
