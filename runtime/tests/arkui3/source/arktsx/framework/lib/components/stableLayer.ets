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
import { NodeAttach, RuntimeProfiler } from "arkui.incremental.runtime"
import {
    Canvas,
    Rectangle,
    RecorderType,
    Recorder,
} from "arktsx.graphics"
import { Style } from "../components/style"
import { ThemeStyle } from "../theme/theme"
import { ComponentNode, UseStyle, UseComponentInfo } from "./component"
import { ComponentType } from "../components/types"
import { ComponentDrawer, DrawOperator } from "../render"
import { uiInspectorEnabled } from "../utils/uiInspector"

// TODO: view port?
export class CachedDrawer extends ComponentDrawer {
    constructor(type?: RecorderType) {
        super(type)
        if (type == undefined) {
            this.recorder = new Recorder(RecorderType.Vector)
        }
    }

    draw(canvas: Canvas, node: ComponentNode): void {
        if (node.dirty) {
            this.clean()
            this.updateRect(node)
            this.canvas = this.begin(canvas)
            if (this.canvas) {
                this.canvas!.translate(
                    -node.globalX.toFloat(),
                    -node.globalY.toFloat()
                )
            }
        }
    }
    postDraw(canvas: Canvas, node: ComponentNode): void {
        if (node.dirty) {
            this.end()
            node.markClean()
        }
        canvas.save()
        if (this.resource) {
            const gx = ((node.parentComponent?.globalX ?? 0) + node.localX).toFloat()
            const gy = ((node.parentComponent?.globalY ?? 0) + node.localY).toFloat()
            canvas.translate(gx, gy)
            this.recorder.draw(
                canvas,
                undefined,
                this.resource,
                0.0f,
                0.0f
            )
        }
        canvas.restore()
        if (uiInspectorEnabled()) {
            DrawOperator.bounds(canvas, this, Rectangle.makeXYWH(
                node.globalX, node.globalY, node.boxWidth, node.boxHeight
            ))
        }
    }
}

export class StableLayerNode extends ComponentNode {
    constructor() {
        // Passing an explicit type skips SurfaceNode's default SurfaceDrawer
        // creation; we install our own below. The node kind is SurfaceNode so
        // CommonDrawer routes children into the drawer's recording canvas.
        super(ComponentType.StableLayerNode)
        this._drawer = new CachedDrawer()
    }
}

/**
 * A container that renders its whole subtree into a single cached picture.
 *
 * Use it to wrap static or rarely-changing content that is moved around
 * frequently (e.g. the content of a scrollable list): while the children are
 * unchanged, every frame is one picture replay translated to the node's
 * position instead of a full component-tree walk. On pure scrolls the cached
 * picture stays valid — only the node's position changes.
 *
 * Children with live animations or hover effects inside still work — they
 * invalidate the cache via fx-dirty and the picture is re-recorded for that
 * frame (at the cost of re-recording the whole subtree).
 *
 * @param style - options to modify the container's style
 * @param content - content to cache as a single picture
 */
@memo()
export function StableLayer(
    style?: Style,
    @memo()
    content?: () => void
): void {
    NodeAttach(() => new StableLayerNode(), () => {
        UseComponentInfo({ name: "StableLayer" })
        UseStyle({ clippable: true })
        UseStyle(ThemeStyle("Container"))
        // @SuppressWarnings("implicit-truthiness")
        if (style) UseStyle(style)
        content?.()
    })
}
