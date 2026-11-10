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

import { memo } from 'arkui.incremental.runtime.annotations'
import { ComponentCommonOptions } from "arktsx.a2ui"
import { SlideDesign, SlideViewport } from "arktsx.preso"

// SlideCanvas: children are laid out at a fixed design size (default 1920x1080)
// and uniformly scaled to fill the window — preso's slide viewport, so one
// billboard JSON composes identically on any physical aspect ratio.

export class BillboardSlideCanvasOptions extends ComponentCommonOptions {
    width: double = 1920
    height: double = 1080
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSlideCanvasOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSlideCanvasOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) options.width = widthElem.asDouble()
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) options.height = heightElem.asDouble()
        return options
    }
}

@memo
export function BillboardSlideCanvas(options: BillboardSlideCanvasOptions, @memo content?: () => void): void {
    const design: SlideDesign = { width: options.width.toInt(), height: options.height.toInt() }
    SlideViewport(design, content ?? @memo () => {})
}
