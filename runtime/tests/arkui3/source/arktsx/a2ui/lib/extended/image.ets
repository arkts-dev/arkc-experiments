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
 * Extended Image component — uses "src" instead of "url".
 * Renders images via ArkUI Image with size constraints and async loading.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    rememberMutableState,
    RunEffect
} from 'arkui.incremental.runtime'
import { UseStyle, Color, SizePolicy, ImageCore as ArkImageCore, ImageStyle, ImageFit, Component, ImagePainter, OnDispose } from "arktsx.ui"
import { ComponentCommonOptions, DynamicParser, DynamicString } from "../types"
import { currentDynamicValueResolver } from "../state"
import { applyStylesFromJson } from "../styles/styleApplier"
import { parseStylesField, parseHexColor } from "./common"
import {
    Data
} from "arktsx.graphics"
import { DataLoader } from "arktsx.ui"
import { imagePainterFromData, imagePainterFromSVGData, isSvgUrl } from "../shared/imagePainter"

export class ExtendedImageOptions extends ComponentCommonOptions {
    src: DynamicString
    styles?: jsonx.JsonElement
    constructor() { super(); this.src = "" }
    constructor(id: string, src: DynamicString) { super(id); this.src = src }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedImageOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const srcElem = jsonElement.tryGetElement("src")
        if (srcElem === undefined) return undefined
        const src = DynamicParser.parseDynamicString(srcElem)
        if (src === undefined) return undefined
        const options = new ExtendedImageOptions(base.id, src)
        options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        return options
    }
}
/** Parse objectFit string to ImageFit enum */
function parseImageFit(value: string): ImageFit | undefined {
    switch (value.toLowerCase()) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        case "scaledown": return ImageFit.ScaleDown   // spec camelCase
        default: return undefined
    }
}

@memo
export function ExtendedImage(options: ExtendedImageOptions): void {
    let resolver = currentDynamicValueResolver()
    const src: string = resolver.resolveDynamicString(options.src) ?? ""
    const stylesElem = options.styles
    let imageStyle: ImageStyle = { widthPolicy: SizePolicy.Stretched }

    // Parse image-specific styles: objectFit, aspectRatio, width, height
    let computedWidth: number | undefined = undefined
    let computedHeight: number | undefined = undefined

    if (stylesElem !== undefined) {
        // objectFit
        const fitElem = stylesElem.tryGetElement("objectFit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) {
            const fit = parseImageFit(fitElem.asString())
            if (fit !== undefined) imageStyle.imageFit = fit
        }

        // Parse width and height for aspect ratio computation
        const widthElem = stylesElem.tryGetElement("width")
        const heightElem = stylesElem.tryGetElement("height")

        let widthValue: number | undefined = undefined
        let heightValue: number | undefined = undefined

        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            const w = widthElem.asDouble()
            if (w > 0) widthValue = w
        }
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            const h = heightElem.asDouble()
            if (h > 0) heightValue = h
        }

        // aspectRatio - compute missing dimension if exactly one is set
        const aspectRatioElem = stylesElem.tryGetElement("aspectRatio")
        if (aspectRatioElem !== undefined && aspectRatioElem.jsonType === jsonx.JsonType.JsonNumber) {
            const aspectRatio = aspectRatioElem.asDouble()
            if (aspectRatio > 0) {
                // If exactly one dimension is numeric, compute the other
                if (widthValue !== undefined && heightValue === undefined) {
                    // Width is set, compute height: height = width / aspectRatio
                    computedHeight = widthValue / aspectRatio
                } else if (heightValue !== undefined && widthValue === undefined) {
                    // Height is set, compute width: width = height * aspectRatio
                    computedWidth = heightValue * aspectRatio
                } else if (widthValue !== undefined && heightValue !== undefined) {
                    // Both set — aspectRatio overrides height, width is primary.
                    computedHeight = widthValue / aspectRatio
                } else {
                    // Neither set — could use image intrinsic size later.
                }
            }
        }

        // fillColor — SVG tint color (static #RRGGBB, {path} binding, or {{expr}})
        const fillElem = stylesElem.tryGetElement("fillColor")
        if (fillElem !== undefined) {
            const fillDynamic = DynamicParser.parseDynamicString(fillElem)
            if (fillDynamic !== undefined) {
                const fillStr = resolver.resolveDynamicString(fillDynamic)
                if (fillStr !== undefined && fillStr.length > 0) {
                    const c = parseHexColor(fillStr)
                    if (c !== undefined) imageStyle.foreground = c
                }
            }
        }
    }

    // Apply computed dimensions to imageStyle
    if (computedWidth !== undefined) imageStyle.width = computedWidth
    if (computedHeight !== undefined) imageStyle.height = computedHeight

    // Inline SVG (packed into the JSON sample) vs URL. Inline SVG is parsed
    // synchronously from the string; URLs go through DataLoader.
    const isInlineSvg = src.startsWith("<svg") || src.startsWith("<?xml")

    // Use RunEffect + rememberMutableState pattern for async loading
    const inlineData = isInlineSvg ? Data.makeFromString(src) : undefined
    let imageData = rememberMutableState<Data | undefined>(inlineData)
    OnDispose(() => { imageData.value = undefined })

    if (!isInlineSvg && src.length > 0) {
        RunEffect(src, (url: string) => {
            DataLoader.load(url).then((data: Data): void => {
                imageData.value = data
            }).catch((err: Error): void => {
                console.error(`[ExtendedImage] load error for ${url}: ${err}`)
            })
        })
    }

    let data = imageData.value
    let painter: ImagePainter | undefined = undefined
    if (data !== undefined) {
        if (isSvgUrl(src) || isInlineSvg) {
            painter = imagePainterFromSVGData(data)
        } else {
            painter = imagePainterFromData(data)
        }
    }
    if (painter !== undefined) {
        ArkImageCore(painter, imageStyle) {
            // Apply layout styles (width, height, padding, etc.)
            if (stylesElem !== undefined) {
                applyStylesFromJson(stylesElem, false)
            }
            // Re-apply computed dimensions on top — applyStylesFromJson may
            // have set width/height from JSON, which we intentionally override.
            if (computedWidth !== undefined) UseStyle({ width: computedWidth })
            if (computedHeight !== undefined) UseStyle({ height: computedHeight })
        }
    } else {
        Component({ backgroundColor: Color.rgb(220, 220, 220), width: computedWidth, height: computedHeight }) {
            // Apply layout styles (width, height, padding, etc.)
            if (stylesElem !== undefined) {
                applyStylesFromJson(stylesElem, false)
            }
            if (computedWidth !== undefined) UseStyle({ width: computedWidth })
            if (computedHeight !== undefined) UseStyle({ height: computedHeight })
        }
    }
}
