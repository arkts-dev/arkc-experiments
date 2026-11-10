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

import { NodeShape } from "../model/diagram"
import { TextMeasurer } from "./measure"
import { ICON_GAP, LayoutOptions, PositionedNode, Pt, iconSizeFor } from "./layout"

// Shared measurement + anchoring for class/ER boxes (ClassBox shape: a title
// band plus a body of member/attribute lines). Reused by layout/er.ets and
// layout/class.ets so the two keep one notion of box geometry.
export interface BoxMeasure {
    width: float
    height: float
    titleHeight: float
}

export function measureBox(title: string, bodyLines: string[], measurer: TextMeasurer, options: LayoutOptions, icon?: string): BoxMeasure {
    const titleSize = measurer.measureLine(title, options.fontSize)
    let bodyWidth: float = 0
    let bodyHeight: float = 0
    for (let i = 0; i < bodyLines.length; i++) {
        const size = measurer.measureLine(bodyLines[i], options.fontSize)
        if (size.width > bodyWidth) bodyWidth = size.width
        bodyHeight += size.height + options.lineGap
    }
    let titleHeight: float = titleSize.height + options.nodePaddingY * 2
    let contentWidth: float = Math.max(titleSize.width, bodyWidth).toFloat()
    if (icon !== undefined) {
        const iconSize = iconSizeFor(options.fontSize)
        contentWidth += iconSize + ICON_GAP
        const iconHeight = iconSize + options.nodePaddingY * 2
        if (iconHeight > titleHeight) titleHeight = iconHeight
    }
    const bodyTotal: float = bodyHeight + options.nodePaddingY * 2
    return {
        width: (contentWidth + options.nodePaddingX * 2).toFloat(),
        height: titleHeight + bodyTotal,
        titleHeight: titleHeight,
    }
}

export function makeBoxNode(id: string, label: string, bodyText: string, centerX: float, centerY: float, size: BoxMeasure, icon?: string, iconSize?: float, iconColor?: int): PositionedNode {
    const node: PositionedNode = {
        id: id,
        centerX: centerX,
        centerY: centerY,
        width: size.width,
        height: size.height,
        shape: NodeShape.ClassBox,
        label: label,
        bodyText: bodyText,
        fill: 0,
        stroke: 0,
        strokeWidth: 1,
        dashed: false,
        titleHeight: size.titleHeight,
    }
    if (icon !== undefined) {
        node.icon = icon
        node.iconSize = iconSize
        if (iconColor !== undefined) node.iconColor = iconColor
    }
    return node
}

// The point on `center`'s axis-aligned box boundary in the direction of
// `toward`, so relationship lines anchor at the box edge rather than the center
// (the boxes are drawn over edges, but markers must sit outside them).
export function anchor(center: Pt, size: BoxMeasure, toward: Pt): Pt {
    const dx = toward.x - center.x
    const dy = toward.y - center.y
    const dist: double = Math.sqrt(dx * dx + dy * dy)
    if (dist < 0.001) return { x: center.x, y: center.y }
    const ux: float = (dx / dist).toFloat()
    const uy: float = (dy / dist).toFloat()
    const halfWidth: float = size.width / 2f
    const halfHeight: float = size.height / 2f
    const tx: float = Math.abs(ux) < 0.0001 ? Infinity.toFloat() : (halfWidth / Math.abs(ux)).toFloat()
    const ty: float = Math.abs(uy) < 0.0001 ? Infinity.toFloat() : (halfHeight / Math.abs(uy)).toFloat()
    const t: float = Math.min(tx, ty).toFloat()
    return { x: center.x + ux * t, y: center.y + uy * t }
}
