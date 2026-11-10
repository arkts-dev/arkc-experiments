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
import { ControlledScope, NodeAttach, rememberControlledScope } from "arkui.incremental.runtime"
import { Canvas, ClipMode, RoundedRectangle } from "arktsx.graphics"
import { ShadowType } from "../graphics/shadow"
import { ThemeStyle } from "../theme/theme"
import { UseBoxLayout } from "../layout/box"
import { Style } from "./style"
import { ComponentNode, UseStyle, UseComponentInfo } from "./component"
import { ComponentType } from "./types"
import { ComponentDrawer, DrawOperator } from "../render"

export type CustomDraw = (canvas: Canvas, rect: RoundedRectangle) => void

class CanvasDrawer extends ComponentDrawer {
    customDraw: CustomDraw | undefined = undefined
    scope: ControlledScope | undefined = undefined

    // ComputedStyle has nor shadow, nor gradient, nor stroke yet (Style to be exact)
    drawComponent(canvas: Canvas, node: ComponentNode): void {
        if (node.style.color.alpha != 0 && node.style.shadow?.type != ShadowType.Inner) {
            DrawOperator.shadow(canvas, this, node.style.shadow)
        }
        DrawOperator.shape(canvas, this, node.style.color, node.style.gradient)
        const drawFunc = this.customDraw
        if (drawFunc) {
            try {
                this.scope?.enter()
                if (node.style.clippable) {
                    canvas.save()
                    canvas.clipRRect(this.rect!, ClipMode.INTERSECT, true)
                    drawFunc(canvas, this.rect!)
                    canvas.restore()
                } else {
                    drawFunc(canvas, this.rect!)
                }
            }
            finally {
                this.scope?.leave()
            }
        }
        if (node.style.shadow?.type == ShadowType.Inner) {
            DrawOperator.shadow(canvas, this, node.style.shadow)
        }
        DrawOperator.stroke(canvas, this, node.style.stroke)
    }
}

class CanvasCoreNode extends ComponentNode {
    public get canvasDrawer(): CanvasDrawer { return this._drawer as CanvasDrawer }
    constructor() {
        super(ComponentType.CanvasNode)
        this._drawer = new CanvasDrawer()
    }

    apply(draw: CustomDraw, scope: ControlledScope): void {
        if (this.canvasDrawer.customDraw != draw) this.markFxDirty()
        this.canvasDrawer.customDraw = draw
        this.canvasDrawer.scope = scope
    }
}

/**
 * Raw canvas component. Allows to render arbitrary content
 * with incrementality support. Incrementality is ensured using `update`
 * argument which shall use all states `onDraw` depends on.
 * Just simple `state.value` statement line is enough.
 * Redraw happens when affected states changes.
 * Note that `update` will be called only if any of the states it depends upon
 * changes.
 *
 * @param onDraw - function called to draw canvas
 * @param update - function called to update the data on which draw function depends
 */

@memo
export function CanvasCore(
    style: Style,
    onDraw: CustomDraw,
    @memo
    content?: () => void
): void {
    NodeAttach(() => new CanvasCoreNode(), (node: CanvasCoreNode) => {
        node.apply(onDraw, rememberControlledScope(() => node.markFxDirty()))
        UseBoxLayout()
        UseStyle(ThemeStyle("Container"))
        UseStyle(style)
        UseComponentInfo({ name: "Canvas" })
        content?.()
    })
}
