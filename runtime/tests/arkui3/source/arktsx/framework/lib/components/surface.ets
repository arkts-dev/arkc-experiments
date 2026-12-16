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
import { NodeAttach, contextNode } from "arkui.incremental.runtime"
import {
    Canvas,
    Recorder,
    Picture,
    RecorderType,
    Paint,
} from "arktsx.graphics"
import { Effect } from "../effect/effect"
import { Style } from "../components/style"
import { UseBoxLayout } from "../layout/box"
import { ThemeStyle } from "../theme/theme"
import { ComponentNode, UseStyle, UseComponentInfo } from "./component"
import { ComponentType } from "../components/types"
import { ComponentDrawer, DrawOperator } from "../render"

function uiInspectorEnabled(): boolean {
    return false
}

/**
 * @internal
 */
export class SurfaceDrawer extends ComponentDrawer {
    fxPaint: Paint|undefined = undefined
    fx?: Effect

    constructor(type?: RecorderType) {
        super(type)
        if (type == undefined) {
            this.recorder = new Recorder(RecorderType.SeparateRaster)
        }
    }

    draw(canvas: Canvas, node: ComponentNode): void {
        this.updateRect(node)
        const canvasResult = this.begin(canvas)
        // @SuppressWarnings("implicit-truthiness")
        if (canvasResult) {
            this.canvas = canvasResult
            const currentCanvas = this.canvas
            if (currentCanvas) {
                currentCanvas.translate(
                    -node.globalX.toFloat(),
                    -node.globalY.toFloat()
                )
            }
        }
    }

    postDraw(canvas: Canvas, node: ComponentNode): void {
        canvas.save()
        this.clean()
        this.end()
        let fxPaint = this.fxPaint
        if (!fxPaint) {
            fxPaint = Paint.make()
            this.fxPaint = fxPaint
        }
        // The recorder's density, not 1.0: fx pictures store device-resolution
        // geometry, so the runtime shader evaluates in device pixels and must
        // size its resolution-dependent uniforms accordingly.
        let paint = this.fx?.make(this.recorder.density, fxPaint)

        if (this.resource) {
            const gx = ((node.parentComponent?.globalX ?? 0) + node.localX).toFloat()
            const gy = ((node.parentComponent?.globalY ?? 0) + node.localY).toFloat()
            canvas.translate(gx, gy)
            this.recorder.draw(canvas, paint, this.resource, 0.0f, 0.0f)
        }
        canvas.restore()
        node.markClean()
        if (uiInspectorEnabled()) {
            DrawOperator.bounds(canvas, this)
        }
    }
}

/**
 * @internal
 */
export class SurfaceNode extends ComponentNode {
    /** @internal */ isProxyLinked: boolean = false
    set fx(value: Effect) {
        if (this.surfaceDrawer) {
            if (value != this.surfaceDrawer!.fx) {
                this.markFxDirty()
            }
            this.surfaceDrawer!.fx = value
        }
    }
    get canvas(): Canvas | undefined {
        return this.surfaceDrawer?.canvas
    }

    get picture(): Picture {
        const drawer = this.drawer
        // @SuppressWarnings("implicit-truthiness")
        if (!drawer) throw new Error("SurfaceNode has no drawer")
        const resource = drawer.resource
        if (!resource) throw new Error("SurfaceNode drawer has no resource")
        return resource as Picture
    }

    override closeResource(): void {
        if (!this.isProxyLinked) {
            super.closeResource()
        }
    }

    surfaceDrawer?: SurfaceDrawer
    constructor(type?: RecorderType) {
        super(ComponentType.SurfaceNode)
        if (type == undefined) {
            let drawer = new SurfaceDrawer()
            this.surfaceDrawer = drawer
            this._drawer = drawer
        }
    }
}

@memo()
export function Surface(
    style?: Style,
    @memo()
    content?: () => void
): void {
    NodeAttach(() => new SurfaceNode(), () => {
        UseBoxLayout()
        UseComponentInfo({ name: "Surface" })
        UseStyle({ clippable: true })
        UseStyle(ThemeStyle("Container"))
        // @SuppressWarnings("implicit-truthiness")
        if (style) UseStyle(style)
        content?.()
    })
}

@memo()
export function UseFx(effect: Effect): void {
    contextNode<SurfaceNode>(ComponentType.SurfaceNode, "UseFx")
        .fx = effect
}
