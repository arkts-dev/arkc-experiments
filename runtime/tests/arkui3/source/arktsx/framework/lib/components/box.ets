/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * VBox — universal container replacing Container / Column / Row.
 *
 * Use VBox for everything. It auto-selects the right layout:
 *
 *   // Single child — acts like Container
 *   VBox({ padding: indents(12) }) { Text("Hello") }
 *
 *   // Vertical stack — acts like Column
 *   VBox({ direction: "vertical", gap: 8 }) {
 *     Text("Item 1")
 *     Text("Item 2")
 *   }
 *
 *   // Horizontal row — acts like Row
 *   VBox({ direction: "horizontal", gap: 8 }) {
 *     Text("A")
 *     Text("B")
 *   }
 *
 * No need to remember which of Container/Column/Row to use.
 * direction defaults to undefined (single-child box layout).
 * gap only applies when direction is set.
 * alignment works as contentAlignment when direction is set.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { Component, UseStyle, UseComponentInfo } from "./component"
import { Style } from "./style"
import { ThemeStyle } from "../theme/theme"
import { UseBoxLayout, UseFlowLayout } from "../layout"
import { Orientation } from "../layout/policy"
import { Alignment, HorizontalAlignment, VerticalAlignment } from "../layout/alignment"

export interface VBoxStyle extends Style {
    /**
     * Layout direction:
     *   undefined / "none"  → single-child box (like Container)
     *   "vertical" / "column" / "v" → vertical flow (like Column)
     *   "horizontal" / "row" / "h"  → horizontal flow (like Row)
     */
    // @SuppressWarnings("optional-interface-property")
    direction?: string
    /** Gap between children (only applies when direction is set). */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
    /** Content alignment for flow layouts (like contentAlignment on Column/Row). */
    // @SuppressWarnings("optional-interface-property")
    contentAlignment?: Alignment
    // @SuppressWarnings("optional-interface-property")
    contentHorizontalAlignment?: HorizontalAlignment
    // @SuppressWarnings("optional-interface-property")
    contentVerticalAlignment?: VerticalAlignment
}

@memo
export function VBox(
    style: VBoxStyle,
    @memo
    content?: () => void
): void {
    const dir = style.direction
    const isFlow = dir === "vertical" || dir === "column" || dir === "v" ||
                   dir === "horizontal" || dir === "row" || dir === "h"
    const isVertical = dir === "vertical" || dir === "column" || dir === "v"
    const contentAlignment = style.contentAlignment
    const contentHorizontalAlignment = style.contentHorizontalAlignment
    const contentVerticalAlignment = style.contentVerticalAlignment

    if (isFlow) {
        const orientation = isVertical ? Orientation.Vertical : Orientation.Horizontal
        const gap = style.gap ?? 0
        Component(ThemeStyle("Container"), () => {
            UseComponentInfo({ name: "VBox" })
            UseFlowLayout({
                orientation: orientation,
                contentGap: gap,
                contentAlignment: contentAlignment,
                contentHorizontalAlignment: contentHorizontalAlignment,
                contentVerticalAlignment: contentVerticalAlignment,
            })
            UseStyle(style)
            content?.()
        })
    } else {
        Component(ThemeStyle("Container"), () => {
            UseComponentInfo({ name: "VBox" })
            UseBoxLayout()
            UseStyle(style)
            content?.()
        })
    }
}
