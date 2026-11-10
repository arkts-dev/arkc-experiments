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
import {
    Canvas,
    ClipMode,
    Mat33,
    RecorderType,
} from "arktsx.graphics"
import { Style } from "../components/style"
import { UseBoxLayout } from "../layout/box"
import { ComponentNode, UseStyle, UseComponentInfo } from "./component"
import { SurfaceNode } from "./surface"
import { ComponentType } from "../components/types"
import { ComponentDrawer, DrawOperator } from "../render"

function uiInspectorEnabled(): boolean {
    return false
}

class SurfaceProxyDrawer extends ComponentDrawer {
    surface: SurfaceNode | undefined
    constructor() {
        super(RecorderType.SeparateRaster)
    }

    draw(canvas: Canvas, node: ComponentNode): void {
        const surface = this.surface
        // picture getter is declared Picture and throws (never returns undefined)
        if (surface) {
            const picture = surface.picture
            canvas.save()
            this.updateRect(node)
            // Pass the target canvas so the recorder captures its density: both
            // the proxy picture and the (device-resolution) source picture are
            // then density-consistent, and only the node/surface fit ratio is
            // applied to the source content below.
            const proxyCanvas = this.begin(canvas)
            if (!proxyCanvas) return
            const nodeWidth = node.boxWidth
            const nodeHeight = node.boxHeight
            const surfaceWidth = surface.boxWidth
            const surfaceHeight = surface.boxHeight
            if (surfaceWidth === 0 || surfaceHeight === 0) return
            const scaleX = (nodeWidth / surfaceWidth).toFloat()
            const scaleY = (nodeHeight / surfaceHeight).toFloat()
            if (uiInspectorEnabled()) {
                DrawOperator.bounds(proxyCanvas, this)
            }
            if (node.style.clippable) {
                proxyCanvas.save()
                const rect = this.rect
                if (rect) {
                    proxyCanvas.clipRRect(rect, ClipMode.INTERSECT, true)
                }
            }
            proxyCanvas.scale(scaleX, scaleY)
            // SkRecorder pre-concats the canvas CTM into the stored matrix:
            // the proxy records under CTM S(D·fit), so dividing D out of the
            // argument leaves the stored matrix at exactly S(fit) — the
            // device-resolution source geometry then lands at D·fit·g in the
            // proxy's own device-resolution space.
            const d = this.recorder.density
            proxyCanvas.drawPicture(picture, Mat33.makeScale(
                d == 1.0f ? scaleX : scaleX / d,
                d == 1.0f ? scaleY : scaleY / d
            ), scaleX, undefined)
            if (node.style.clippable) {
                proxyCanvas.restore()
            }
            this.clean()
            this.end()
            if (this.resource) {
                this.recorder.draw(
                    canvas,
                    undefined,
                    this.resource,
                    ((node.parentComponent?.globalX ?? 0) + node.localX).toFloat(),
                    ((node.parentComponent?.globalY ?? 0) + node.localY).toFloat()
                )
            }
            canvas.restore()
        }
    }
}
/**
 * @internal
 */
export class SurfaceProxyNode extends ComponentNode {
    set surface(value: SurfaceNode) {
        (this._drawer as SurfaceProxyDrawer).surface = value
        value.isProxyLinked = true
    }

    constructor() {
        super(ComponentType.SurfaceProxyNode)
        this._drawer = new SurfaceProxyDrawer()
    }

    override dispose(): void {
        super.dispose()
        const surface = (this._drawer as SurfaceProxyDrawer).surface
        if (surface) {
            surface.isProxyLinked = false
            surface.closeResource()
        }
    }
}

@memo()
export function SurfaceProxy(
    surface: SurfaceNode,
    style: Style,
    @memo()
    content?: () => void
): void {
    NodeAttach(() => new SurfaceProxyNode(), (node: SurfaceProxyNode) => {
        node.surface = surface
        UseBoxLayout()
        UseComponentInfo({ name: "SurfaceProxy" })
        UseStyle({ clippable: true })
        UseStyle(style)
        content?.()
    })
}
