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
import { a2uiIdProps, CatalogComponentCommonOptions, DynamicParser, DynamicString } from "./types"
import { currentDynamicValueResolver } from "./state"
import {
    AnimatedSVG as ArkAnimatedSVG,
    SVGImage as ArkSVGImage,
    SVGImageFromUrl as ArkSVGImageFromUrl,
    ImageStyle,
    ImageFit,
    UseComponentInfo,
    Color,
    Component,
    OnDoubleClick,
    ThemeStyle,
    appendDefinedStyle,
    SizePolicy,
    systemClipboard,
} from "arktsx.ui"

export enum SVGImageVariant {
    Icon,
    SmallFeature,
    MediumFeature,
    LargeFeature,
    Header
}

export function parseSVGImageFit(value: string): ImageFit | undefined {
    switch (value.toLowerCase()) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        case "scale-down": return ImageFit.ScaleDown
        default: return undefined
    }
}

export function parseSVGImageVariant(value: string): SVGImageVariant | undefined {
    switch (value.toLowerCase()) {
        case "icon": return SVGImageVariant.Icon
        case "smallfeature": return SVGImageVariant.SmallFeature
        case "mediumfeature": return SVGImageVariant.MediumFeature
        case "largefeature": return SVGImageVariant.LargeFeature
        case "header": return SVGImageVariant.Header
        default: return undefined
    }
}

function parseFromSVGImageVariant(value: SVGImageVariant): string {
    switch (value) {
        case SVGImageVariant.Icon: return "icon"
        case SVGImageVariant.SmallFeature: return "smallFeature"
        case SVGImageVariant.MediumFeature: return "mediumFeature"
        case SVGImageVariant.LargeFeature: return "largeFeature"
        case SVGImageVariant.Header: return "header"
        default: return "mediumFeature"
    }
}

@memo
function withSVGImageStyle(
    variant: SVGImageVariant = SVGImageVariant.MediumFeature,
    fit: ImageFit = ImageFit.Contain,
    style: ImageStyle = {}
): ImageStyle {
    const result: ImageStyle = {}
    result.imageFit = fit
    appendDefinedStyle(result, ThemeStyle("SVGImage", parseFromSVGImageVariant(variant)))
    appendDefinedStyle(result, style)
    return result
}

export class SVGImageOptions extends CatalogComponentCommonOptions {
    /** Required: The SVG content as a raw SVG markup string */
    svgContent: DynamicString = ""
    /** Optional: URL to an SVG file (alternative to svgContent) */
    url?: string
    /** Optional: Specifies how the SVG should be resized to fit its container */
    fit?: ImageFit = ImageFit.Contain
    /** Optional: A hint for the SVG size and style */
    variant?: SVGImageVariant = SVGImageVariant.MediumFeature
    /** Optional: Explicit width in pixels */
    width?: number = undefined
    /** Optional: Explicit height in pixels */
    height?: number = undefined
    /** Optional: Called when SVG content is loaded (for URL-based SVGs) with the raw SVG text */
    onLoad?: (svgText: string) => void = undefined
    /** Optional: Render the SVG with CSS `@keyframes` animation support */
    animated?: boolean = false
    /**
     * Optional: double-click copies the SVG source to the clipboard.
     *
     * Off by default: attaching any pointer handler makes this node the hit-test
     * target for the whole gesture, so a swipe that starts on the picture never
     * reaches an enclosing pager — a diagram inside a Swiper made the deck
     * unswipeable. Callers that want the affordance opt in.
     */
    copyOnDoubleClick?: boolean = false

    constructor() {
        super()
    }

    static fromJSON(jsonElement: jsonx.JsonElement): SVGImageOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract svgContent field (optional, can fall back to url)
        const svgContentElem = jsonElement.tryGetElement("svgContent")
        let svgContent: DynamicString = ""
        if (svgContentElem !== undefined) {
            let parsed = DynamicParser.parseDynamicString(svgContentElem)
            if (parsed !== undefined) {
                svgContent = parsed
            }
        }

        const options = new SVGImageOptions()
        options.id = commonOptions.id
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan
        options.svgContent = svgContent

        // Parse optional url field
        const urlElem = jsonElement.tryGetElement("url")
        if (urlElem !== undefined && urlElem.jsonType === jsonx.JsonType.JsonString) {
            options.url = urlElem.asString()
        }

        // Parse optional fit field
        const fitElem = jsonElement.tryGetElement("fit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) {
            options.fit = parseSVGImageFit(fitElem.asString())
        }

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseSVGImageVariant(variantElem.asString())
        }

        // Parse optional width field
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.width = widthElem.asDouble()
        }

        // Parse optional height field
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.height = heightElem.asDouble()
        }

        // Parse optional animated flag
        const animatedElem = jsonElement.tryGetElement("animated")
        if (animatedElem !== undefined) {
            if (animatedElem.jsonType === jsonx.JsonType.JsonTrue || animatedElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.animated = animatedElem.asBoolean()
            }
        }

        // Parse optional copy-on-double-click flag (see SVGImageOptions)
        const copyElem = jsonElement.tryGetElement("copyOnDoubleClick")
        if (copyElem !== undefined) {
            if (copyElem.jsonType === jsonx.JsonType.JsonTrue || copyElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.copyOnDoubleClick = copyElem.asBoolean()
            }
        }

        return options
    }
}

@memo
function extraStyle(width?: number, height?: number): ImageStyle {
    let s: ImageStyle = {}
    if (width !== undefined) {
        s.width = width
    }
    if (height !== undefined) {
        s.height = height
    }
    return s
}

@memo
export function A2UISVGImage(options: SVGImageOptions): void {
    let resolver = currentDynamicValueResolver()
    let svgContent: string = resolver.resolveDynamicString(options.svgContent) ?? ""
    let url: string = options.url ?? ""
    let fit = options.fit ?? ImageFit.Contain
    let variant = options.variant ?? SVGImageVariant.MediumFeature
    let hint = url.length > 0 ? url : (svgContent.length > 0 ? svgContent.substring(0, 40) : "SVG")
    UseComponentInfo({ name: "A2UISVGImage", hint: hint, properties: a2uiIdProps(options.id) })

    let imageStyle = withSVGImageStyle(variant, fit, extraStyle(options.width, options.height))

    if (svgContent.length > 0) {
        // Inline SVG: double-click copies the SVG source
        if (options.animated === true) {
            ArkAnimatedSVG(svgContent, imageStyle, () => {
                options.onLoad?.(svgContent)
                if (options.copyOnDoubleClick === true) {
                    OnDoubleClick(() => {
                        systemClipboard().setText(svgContent)
                    })
                }
            })
        } else {
            ArkSVGImage(svgContent, imageStyle, () => {
                options.onLoad?.(svgContent)
                if (options.copyOnDoubleClick === true) {
                    OnDoubleClick(() => {
                        systemClipboard().setText(svgContent)
                    })
                }
            })
        }
    } else if (url.length > 0) {
        ArkSVGImageFromUrl(url, imageStyle)
    } else {
        // Show placeholder for missing content
        Component({ backgroundColor: Color.rgb(220, 220, 220), width: options.width, height: options.height })
    }
}
