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
import { NodeAttach, rememberMutableState } from "arkui.incremental.runtime"
import { MouseEventButton, PointerEvent, Rectangle } from "arktsx.graphics"
import { Style } from "../components/style"
import { ComponentNode, OnClick, UseLayout, UseStyle, UseOpacity } from "../components/component"
import { Layouts } from "../layout/layout"
import { SizePolicy } from "../layout/policy"
import { Surface } from "../components/surface"
import { opacity } from "../graphics/filters"
import { ComponentType } from "../components/types"
import { DismissMode, OverlayOptions } from "./overlay"

export enum OrderType {
    /** Use auto ordering. This is default behavior. */
    Auto,

    /** Use order position from LayerStyle. It two layers have the same order then
     *  they are placed in the final drawing queue in unspecified order.
     */
    Fixed,

    /** Put the layer always on top of other content.
     *  It two layers are placed on top then they are placed in the final drawing queue
     *  in the order of appearance in the components tree. Later elements are placed to the right
     *  and below of earlier elements in the components tree. */
    OnTop
}

/**
 * Layer style has following optional parameters:
 * orderType - sets ordering constraints. See OrderType for more info. Default is Auto.
 * order - sets explicit order index for the layer. It's actual only for orderType equal to Fixed.
 */
export literal class LayerStyle extends Style implements OverlayOptions {
    modal?: boolean
    onClose?: () => void
    dismissMode?: DismissMode
    dismissButton?: MouseEventButton
    order?: int
    orderType?: OrderType
}

export class LayeredPaneNode extends ComponentNode {
    public modal: boolean = false
    public order: int = 0
    public orderType: OrderType = OrderType.Auto
    public implicitOrder: int = 0

    constructor() {
        super(ComponentType.LayeredPaneNode)
    }
}

@memo
function LayeredPane(
    style: LayerStyle,
    @memo
    content?: () => void
) {
    NodeAttach(() => new LayeredPaneNode(), (node: LayeredPaneNode) => {
        UseLayout(Layouts.Layer)
        UseStyle({ focusable: style.onClose !== undefined, hoverable: true, consumeEvents: style.modal })
        const modal = style.modal ?? false
        const order: int = Math.max(0, Math.trunc(style.order ?? 0)).toInt()
        const orderType = style.orderType ?? OrderType.Auto
        if (node.modal != modal || node.order != order || node.orderType != orderType) {
            node.modal = modal
            node.order = order
            node.orderType = orderType
            node.hierarchyDirty = true
        }
        content?.()
    })
}

/**
 * Build Layer.
 * @param style - optional style
 * @param content - layer content
 */
@memo
export function Layer(
    style: LayerStyle,
    @memo
    content?: () => void
): void {
    LayeredPane(style, () => {
        Surface({sizePolicy: SizePolicy.Stretched, focusable: false}, () => {
            UseLayout(Layouts.Free)
            // todo: remove unused?
            UseOpacity(style.opacity)
            content?.()
        })
    })
}
