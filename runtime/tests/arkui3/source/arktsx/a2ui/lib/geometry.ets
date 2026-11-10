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
import { remember } from 'arkui.incremental.runtime'
import {
    SVGImage as ArkSVGImage,
    SVGImageFromUrl as ArkSVGImageFromUrl,
    ImageStyle,
    ImageFit,
    Component,
    Color,
    Text as ArkText,
    Column as ArkColumn,
    SizePolicy,
    UseComponentInfo,
} from "arktsx.ui"
import { CatalogComponentCommonOptions, DynamicParser, DynamicString } from "./types"
import { currentDynamicValueResolver } from "./state"

/**
 * Geometry — leaf component that renders a geometric diagram.
 * The server emits { component: 'Geometry', asymptoteCode, ... } and later pushes
 * the rendered SVG via updateGeometry (svgContent inline, or imageUrl).
 * On the client, the SVG content is rendered directly.
 */
export class GeometryOptions extends CatalogComponentCommonOptions {
    asymptoteCode?: string
    svgContent?: DynamicString
    imageUrl?: string
    caption?: string

    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): GeometryOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new GeometryOptions(commonOptions.id)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const asymElem = jsonElement.tryGetElement("asymptoteCode")
        if (asymElem !== undefined && asymElem.jsonType === jsonx.JsonType.JsonString) {
            options.asymptoteCode = asymElem.asString()
        }
        const svgElem = jsonElement.tryGetElement("svgContent")
        if (svgElem !== undefined) {
            const parsed = DynamicParser.parseDynamicString(svgElem)
            if (parsed !== undefined) {
                options.svgContent = parsed
            }
        }
        const urlElem = jsonElement.tryGetElement("imageUrl")
        if (urlElem !== undefined && urlElem.jsonType === jsonx.JsonType.JsonString) {
            options.imageUrl = urlElem.asString()
        }
        const capElem = jsonElement.tryGetElement("caption")
        if (capElem !== undefined && capElem.jsonType === jsonx.JsonType.JsonString) {
            options.caption = capElem.asString()
        }

        return options
    }
}

@memo
export function Geometry(options: GeometryOptions): void {
    const resolver = currentDynamicValueResolver()
    let svgContent: string = ""
    if (options.svgContent !== undefined) {
        svgContent = resolver.resolveDynamicString(options.svgContent!) ?? ""
    }
    const imageUrl = options.imageUrl ?? ""
    const caption = options.caption ?? ""
    const style: ImageStyle = remember(() => {
        const style: ImageStyle = { imageFit: ImageFit.Contain }
        return style
    })

    UseComponentInfo({ name: "Geometry" })

    ArkColumn({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        if (svgContent.length > 0) {
            ArkSVGImage(svgContent, style)
        } else if (imageUrl.length > 0) {
            ArkSVGImageFromUrl(imageUrl, style)
        } else {
            // No rendered output yet — show a neutral placeholder until the
            // server pushes the SVG via updateGeometry.
            Component({ backgroundColor: Color.rgb(220, 220, 220), height: 120 })
        }
        if (caption.length > 0) {
            ArkText(caption)
        }
    }
}
