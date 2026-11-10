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
import { contextLocal, contextLocalValue } from "arkui.incremental.runtime"
import {
    Component,
    UseStyle,
    ThemeStyle,
    SizePolicy,
    indents,
    Container,
    HorizontalAlignment,
    VerticalAlignment,
    Color,
    Text as ArkText,
    TextStyle,
    UseComponentInfo,
    UseTextOptions
} from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DataBinding,
    UseA2UIStyle
} from "./types"
import { currentDynamicValueResolver } from "./state"
import { FontStyle, FontWeight, FontWidth, FontSlant } from "arktsx.graphics"

export enum TextVariant {
    H1,
    H2,
    H3,
    H4,
    H5,
    Caption,
    Body
}

/** Standalone enum parsing function */
export function parseTextVariant(value: string): TextVariant | undefined {
    switch (value.toLowerCase()) {
        case "h1": return TextVariant.H1
        case "h2": return TextVariant.H2
        case "h3": return TextVariant.H3
        case "h4": return TextVariant.H4
        case "h5": return TextVariant.H5
        case "caption": return TextVariant.Caption
        case "body": return TextVariant.Body
        default: return undefined
    }
}

export function parseFromTextVariant(value: TextVariant): string {
    switch (value) {
        case TextVariant.H1: return "h1"
        case TextVariant.H2: return "h2"
        case TextVariant.H3: return "h3"
        case TextVariant.H4: return "h4"
        case TextVariant.H5: return "h5"
        case TextVariant.Caption: return "caption"
        case TextVariant.Body: return "body"
        default: return "body"
    }
}

export class TextOptions extends CatalogComponentCommonOptions {
    /** Required: The text content to display */
    text: DynamicString
    /** Optional: Text variant style */
    variant: TextVariant = TextVariant.Body

    constructor() {
        super()
        this.text = ""
    }

    constructor(id: string, text: DynamicString) {
        super(id)
        this.text = text
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): TextOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required text field - DynamicString
        const textElem = jsonElement.tryGetElement("text")
        if (textElem === undefined) {
            return undefined
        }
        const text = DynamicParser.parseDynamicString(textElem)
        if (text === undefined) {
            return undefined
        }
        const options = new TextOptions(commonOptions.id, text)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseTextVariant(variantElem.asString()) ?? TextVariant.Body
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

const DEFAULT_MARGIN = 4

/** Built with .set() calls — array-literal Map entries trigger inserted casts. */
function createVariantMargins(): Map<TextVariant, int> {
    const margins = new Map<TextVariant, int>()
    margins.set(TextVariant.H1, DEFAULT_MARGIN * 2)
    margins.set(TextVariant.H2, DEFAULT_MARGIN * 2)
    margins.set(TextVariant.H3, DEFAULT_MARGIN)
    margins.set(TextVariant.H4, DEFAULT_MARGIN)
    margins.set(TextVariant.H5, DEFAULT_MARGIN)
    margins.set(TextVariant.Caption, DEFAULT_MARGIN)
    margins.set(TextVariant.Body, DEFAULT_MARGIN)
    return margins
}
const TEXT_VARIANT_TO_MARGIN = createVariantMargins()

@memo
export function Text(options: TextOptions): void {
    let resolver = currentDynamicValueResolver()
    const text: string = resolver.resolveDynamicString(options.text) ?? ""
    Container({}) {
        UseA2UIStyle(options)
        // jsonx id on the wrapper box (spacing/alignment geometry); the inner
        // ArkText stamps it again so contrast violations cite it too.
        UseComponentInfo({ name: "Text", properties: a2uiIdProps(options.id) })
        UseStyle({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: Color.Transparent,
            padding: indents(
                DEFAULT_MARGIN,
                0,
                DEFAULT_MARGIN,
                TEXT_VARIANT_TO_MARGIN.get(options.variant) ?? DEFAULT_MARGIN
            ),
        })
        let componentScope = contextLocal<string>("arktsx.a2ui.componentScope")
        if (componentScope?.value == "button") {
            UseStyle({
                padding: indents(0),
                horizontalAlignment: HorizontalAlignment.Center,
                verticalAlignment: VerticalAlignment.Center
            })
        }
        // TODO Ask SM why can't it be extracted to a variable
        ArkText(resolver.resolveDynamicString(options.text) ?? "",
            // Apply themed text style based on variant (e.g., Title, Body, Caption)
            ThemeStyle("Text", parseFromTextVariant(options.variant)) as TextStyle
        ) {
            UseComponentInfo({ name: "Text", properties: a2uiIdProps(options.id) })
            if (componentScope?.value == "button") {
                UseStyle({
                    color: contextLocalValue<Color>("arktsx.a2ui.componentScopeForeground"),
                })
            }
        }
    }
}
