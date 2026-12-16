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
import {
    Component,
    UseStyle,
    AmbientTheme,
    Theme,
    ThemeStyle,
    withTheme,
    SizePolicy,
    HorizontalAlignment,
    VerticalAlignment,
    Container,
    indents,
    roundedCorners,
    shadow,
    Color,
    Text as ArkText
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicNumber,
    DynamicString,
    UseA2UIStyle
} from "./types"
import { currentDynamicValueResolver } from "./state"
import { ThemeCSSParser, ThemeMaker } from "./a2uiThemeMaker"

export class CardOptions extends CatalogComponentCommonOptions {
    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    // Note: child handled via content lambda, not in options
    /** Optional: Width in pixels (DynamicNumber) */
    width?: DynamicNumber
    /** Optional: Background color as CSS-style string (DynamicString) */
    backgroundColor?: DynamicString

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): CardOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new CardOptions(commonOptions.id)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional width field - DynamicNumber
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined) {
            const width = DynamicParser.parseDynamicNumber(widthElem)
            if (width !== undefined) {
                options.width = width
                console.error("[A2UI Card] Parsed width:", width)
            }
        }

        // Parse optional backgroundColor field - DynamicString
        const backgroundColorElem = jsonElement.tryGetElement("backgroundColor")
        if (backgroundColorElem !== undefined) {
            const backgroundColor = DynamicParser.parseDynamicString(backgroundColorElem)
            if (backgroundColor !== undefined) {
                options.backgroundColor = backgroundColor
                console.error("[A2UI Card] Parsed backgroundColor:", backgroundColor)
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

/**
 * Parse color string, supporting both hex formats (#RGB, #RGBA, #RRGGBB, #RRGGBBAA)
 * and CSS rgba(r, g, b, a) format.
 * Returns undefined if parsing fails.
 */
function parseColorString(colorStr: string): Color | undefined {
    // Try Color.parse first (supports hex formats)
    try {
        return Color.parse(colorStr)
    } catch (e) {
        // Try to parse rgba(r, g, b, a) format
        const rgbaMatch = colorStr.match(new RegExp('^rgba\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d*\\.?\\d+)\\s*\\)$', 'i'))
        // @SuppressWarnings("implicit-truthiness")
        if (rgbaMatch) {
            const r = parseInt(rgbaMatch[1]!)
            const g = parseInt(rgbaMatch[2]!)
            const b = parseInt(rgbaMatch[3]!)
            const a = parseFloat(rgbaMatch[4]!)
            if (r >= 0 && r <= 255 && g >= 0 && g <= 255 && b >= 0 && b <= 255 && a >= 0 && a <= 1) {
                const alphaInt = Math.round(a * 255)
                return Color.rgba(r.toInt(), g.toInt(), b.toInt(), alphaInt.toInt())
            }
        }
        // Try to parse rgb(r, g, b) format (alpha = 1.0)
        const rgbMatch = colorStr.match(new RegExp('^rgb\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)$', 'i'))
        // @SuppressWarnings("implicit-truthiness")
        if (rgbMatch) {
            const r = parseInt(rgbMatch[1]!)
            const g = parseInt(rgbMatch[2]!)
            const b = parseInt(rgbMatch[3]!)
            if (r >= 0 && r <= 255 && g >= 0 && g <= 255 && b >= 0 && b <= 255) {
                return Color.rgb(r.toInt(), g.toInt(), b.toInt())
            }
        }
        // Could add support for hsl(), hsla(), etc. here
        return undefined
    }
}

@memo
export function Card(
    options: CardOptions,
    @memo
    content?: () => void
): void {
    UseA2UIStyle(options)
    const resolver = currentDynamicValueResolver()

    // Resolve optional width
    let widthSpec: string | undefined = undefined
    if (options.width !== undefined) {
        const width = resolver.resolveDynamicNumber(options.width!)
        if (width !== undefined && width > 0) {
            widthSpec = width.toString()
            console.error("[A2UI Card] Resolved width:", width, "widthSpec:", widthSpec)
        } else {
            console.error("[A2UI Card] Width resolution failed or invalid:", width)
        }
    } else {
        //console.error("[A2UI Card] No width option provided")
    }

    // Resolve optional backgroundColor
    let bgColor: Color | undefined = undefined
    if (options.backgroundColor !== undefined) {
        const bgColorStr = resolver.resolveDynamicString(options.backgroundColor!)
        if (bgColorStr !== undefined) {
            console.error("[A2UI Card] Resolved backgroundColor string:", bgColorStr)
            const parsedColor = parseColorString(bgColorStr)
            if (parsedColor !== undefined) {
                bgColor = parsedColor
                console.error("[A2UI Card] Parsed color:", bgColor)
            } else {
                console.error("[A2UI Card] Failed to parse color string:", bgColorStr)
            }
        } else {
            console.error("[A2UI Card] Background color resolution failed")
        }
    } else {
        //console.error("[A2UI Card] No backgroundColor option provided")
    }

    Container(
        ThemeStyle("Card") // standard themed style for Card
    ) {
        UseStyle({
            widthPolicy: widthSpec === undefined
            ? SizePolicy.Stretched
            : SizePolicy.Fixed,
            widthSpec: widthSpec,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: bgColor,
            horizontalAlignment: HorizontalAlignment.Start,
            verticalAlignment: VerticalAlignment.Top,
        })
        content?.()
    }

}
