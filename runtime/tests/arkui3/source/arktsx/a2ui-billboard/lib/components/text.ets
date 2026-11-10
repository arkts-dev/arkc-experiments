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
import { Text, TextAlignment } from "arktsx.ui"
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    parseContentText,
} from "arktsx.a2ui"
import { Kicker as PresoKicker, currentSlideTheme, SlideTheme } from "arktsx.preso"
import { resolveStringField } from "./dynamicValue"

// Billboard typography: preso's Kicker accent label and role-based display text,
// exposed as A2UI components so the theme (not the server) owns sizes and colors.

/** Type roles mapped onto the billboard theme's type scale. */
export enum DisplayTextRole {
    Display = 0,
    Title = 1,
    Subtitle = 2,
    Body = 3,
    Caption = 4,
}

export function parseDisplayTextRole(value: string): DisplayTextRole {
    switch (value) {
        case "display": return DisplayTextRole.Display
        case "title": return DisplayTextRole.Title
        case "subtitle": return DisplayTextRole.Subtitle
        case "body": return DisplayTextRole.Body
        case "caption": return DisplayTextRole.Caption
        // LLM-generated data must not kill the surface — unknown roles degrade to body.
        default: return DisplayTextRole.Body
    }
}

export class BillboardKickerOptions extends ComponentCommonOptions {
    text?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardKickerOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardKickerOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const textElem = jsonElement.tryGetElement("text")
        if (textElem !== undefined) options.text = DynamicParser.parseDynamicString(textElem)
        return options
    }
}

@memo
export function BillboardKicker(options: BillboardKickerOptions): void {
    const text = resolveStringField(options.text)
    PresoKicker(text)
}

export class BillboardDisplayTextOptions extends ComponentCommonOptions {
    content?: DynamicString
    role: string = "body"
    align: string = "start"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDisplayTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDisplayTextOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.content = parseContentText(jsonElement)
        const roleElem = jsonElement.tryGetElement("role")
        if (roleElem !== undefined && roleElem.jsonType === jsonx.JsonType.JsonString) options.role = roleElem.asString()
        const alignElem = jsonElement.tryGetElement("align")
        if (alignElem !== undefined && alignElem.jsonType === jsonx.JsonType.JsonString) options.align = alignElem.asString()
        return options
    }
}

@memo
export function BillboardDisplayText(options: BillboardDisplayTextOptions): void {
    const content = resolveStringField(options.content)
    const role = parseDisplayTextRole(options.role)
    const alignment = options.align === "center" ? TextAlignment.Center : (options.align === "end" ? TextAlignment.End : TextAlignment.Start)
    const theme = currentSlideTheme()
    let fontSize = theme.bodySize
    let color = theme.textPrimary
    if (role == DisplayTextRole.Display) {
        fontSize = theme.displaySize
        color = theme.textPrimary
    } else if (role == DisplayTextRole.Title) {
        fontSize = theme.titleSize
        color = theme.textPrimary
    } else if (role == DisplayTextRole.Subtitle) {
        fontSize = theme.subtitleSize
        color = theme.textSecondary
    } else if (role == DisplayTextRole.Caption) {
        fontSize = theme.captionSize
        color = theme.textMuted
    }
    Text(content, {
        fontSize: fontSize,
        color: color,
        textAlign: alignment,
        fontFamily: theme.fontFamily,
    })
}

/**
 * The DSL's TextContent — the base-protocol shape (`text` + `variant`), not the
 * extended protocol's `content` one. Registered as "Text" by the billboard
 * catalog in BOTH registries: the extended registry's own Text answers only to
 * `content` and silently skipped every TextContent the daemon emitted, and a
 * parse/render registry disagreement on the feed surface crashed the renderer
 * outright (TextOptions cast to ExtendedTextOptions). Billboard surfaces map
 * the DSL's variant onto the theme's type scale instead.
 */
export class BillboardTextOptions extends ComponentCommonOptions {
    text?: DynamicString
    variant: string = "body"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTextOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const textElem = jsonElement.tryGetElement("text")
        if (textElem !== undefined) options.text = DynamicParser.parseDynamicString(textElem)
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) options.variant = variantElem.asString()
        return options
    }
}

/** DSL TextVariant → the billboard theme's type scale. Unknown variants degrade to body. */
function parseTextVariantSize(variant: string, theme: SlideTheme): int {
    switch (variant) {
        case "h1": return theme.displaySize
        case "h2": return theme.titleSize
        case "h3": return theme.subtitleSize
        case "h4": return theme.bodySize
        case "h5": return theme.captionSize
        case "caption": return theme.captionSize
        default: return theme.bodySize
    }
}

/** Whether the variant reads as secondary/muted chrome rather than primary copy. */
function variantIsMuted(variant: string): boolean {
    return variant === "h5" || variant === "caption"
}

@memo
export function BillboardText(options: BillboardTextOptions): void {
    const text = resolveStringField(options.text)
    const theme = currentSlideTheme()
    Text(text, {
        fontSize: parseTextVariantSize(options.variant, theme),
        color: variantIsMuted(options.variant) ? theme.textMuted : theme.textPrimary,
        fontFamily: theme.fontFamily,
    })
}
