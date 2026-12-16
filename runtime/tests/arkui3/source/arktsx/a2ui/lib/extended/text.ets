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
 * Extended Text component — uses "content" instead of "text",
 * supports styles, expressions, and text-specific properties
 * (fontColor, fontSize, fontWeight, textAlign, etc.) from the
 * styles JSON object.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { UseStyle, ThemeStyle, SizePolicy, Text as ArkText, TextStyle, UseTextOptions, TextAlignment, TextOverflow, FontScaleMode, UseComponentInfo, Container, RoundedCorners, Color } from "arktsx.ui"
import { FontStyle, FontSlant, FontWeight, FontWidth } from "arktsx.graphics"
import { ComponentCommonOptions, DynamicParser, DynamicString, a2uiIdProps } from "../types"
import { currentDynamicValueResolver } from "../state"
import { parseStylesField, getHexColor, ExtendedRegistryComponent } from "./common"
import { parseStyles, PerCornerRadius } from "../styles/styleParser"
import { applyStylesFromJson } from "../styles/styleApplier"

export class ExtendedTextOptions extends ComponentCommonOptions {
    content: DynamicString
    styles?: jsonx.JsonElement

    constructor() { super(); this.content = "" }
    constructor(id: string, content: DynamicString) { super(id); this.content = content }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined

        const contentElem = jsonElement.tryGetElement("content")
        if (contentElem === undefined) return undefined
        const content = DynamicParser.parseDynamicString(contentElem)
        if (content === undefined) return undefined

        const options = new ExtendedTextOptions(base.id, content)
        options.accessibility = base.accessibility
        options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        return options
    }
}

@memo
export function ExtendedText(options: ExtendedTextOptions): void {
    const styles = options.styles

    // styles.backgroundColor paints a chip BEHIND the text. It must not reach
    // the TextCoreNode: the resolved node style funnels backgroundColor into
    // `color`, which a text core uses as its GLYPH color — black text on a
    // purple chip would render purple-on-purple and nothing would paint
    // behind it. Wrap in a carrying Container instead, and strip the field
    // from what the core applies (skipBackgroundColor below).
    const props = styles !== undefined ? parseStyles(styles) : undefined
    let bgColor: Color | undefined = undefined
    if (styles !== undefined) bgColor = getHexColor(styles, "backgroundColor")
    let corners: RoundedCorners | undefined = undefined
    const radius: PerCornerRadius | number | undefined = props !== undefined ? props.borderRadius : undefined
    if (radius !== undefined) corners = cornersFromRadius(radius)
    if (bgColor === undefined) {
        ExtendedTextCore(options, false)
    } else {
        // The wrapper paints the background, so it must also carry the
        // box constraints from the styles — otherwise a divider (width:1/
        // height:58, or height:1 + matchParent width) sizes only its inner
        // text core and the wrapper's background stretches to whatever the
        // parent flow gives it (observed: a wide grey block between the
        // match-card teams and the time). Mirrors styleApplier's mapping:
        // numeric width/height verbatim, "matchParent" -> Stretched policy.
        // @SuppressWarnings("constant-condition")
        const widthSpec = styles !== undefined ? styles.tryGetString("width") : undefined
        // @SuppressWarnings("constant-condition")
        const heightSpec = styles !== undefined ? styles.tryGetString("height") : undefined
        const widthValue = numericStyleField(styles, "width")
        const heightValue = numericStyleField(styles, "height")
        Container({
            width: widthValue,
            height: heightValue,
            widthPolicy: widthSpec === "matchParent" ? SizePolicy.Stretched : undefined,
            heightPolicy: heightSpec === "matchParent" ? SizePolicy.Stretched : undefined,
        }) {
            UseStyle({ backgroundColor: bgColor, corners: corners })
            ExtendedTextCore(options, true)
        }
    }
}

/** Numeric value of a styles field, undefined when absent or non-numeric. */
function numericStyleField(styles: jsonx.JsonElement | undefined, key: string): number | undefined {
    if (styles === undefined) return undefined
    const elem = styles.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonNumber) return undefined
    return elem.asDouble()
}

/** borderRadius (number or per-corner object) to RoundedCorners. */
function cornersFromRadius(r: PerCornerRadius | number): RoundedCorners {
    if (r instanceof number) return RoundedCorners.dp(r)
    const c = r
    return RoundedCorners.dp(c.topLeft, c.topRight, c.bottomRight, c.bottomLeft)
}

@memo
function ExtendedTextCore(options: ExtendedTextOptions, skipBackground: boolean): void {
    const styles = options.styles
    const resolver = currentDynamicValueResolver()

    // Stretch width when a textAlign is set so the alignment has space to act on
    // (a Wrapped-width text box is only as wide as its glyphs, so start/end alignment
    // would be invisible).

    // Per-component overrides (fontSize, fontColor, fontWeight, textAlign) are applied
    // inside the ArkText content closure so they reach the TextCoreNode via
    // UseTextOptions/UseStyle.
    ExtendedRegistryComponent(styles, () => {
        const text: string = resolver.resolveDynamicString(options.content) ?? ""
        ArkText(text, ThemeStyle("Text") as TextStyle) {
            // jsonx id on the text core itself (extended Text has no wrapper
            // box): the aesthetics walker reads it here so contrast violations
            // cite "t2", not an inherited "root#2", and fixes can target it.
            UseComponentInfo({ name: "Text", properties: a2uiIdProps(options.id) })
            // Line height is 1.5x the font size.
            UseTextOptions({ lineSpacing: 1.5 })
            // Apply layout styles (width, height, etc.) from the styles JSON —
            // minus backgroundColor, which ExtendedText put on the wrapper.
            if (styles !== undefined) {
                applyStylesFromJson(styles, skipBackground)
                applyTextStyles(styles)
            }
        }
    })
}

/**
 * Apply text-specific style properties (fontSize, fontColor, fontWeight, textAlign)
 * from the styles JSON object. Must be invoked within the ArkText content closure so
 * that UseTextOptions/UseStyle resolve to the TextCoreNode rather than the parent.
 */
@memo
function applyTextStyles(stylesJson: jsonx.JsonElement | undefined): void {
    // @memo param: copy to a plain local so the guard narrows without `!`.
    const sj = stylesJson
    if (sj === undefined) return

    const fs = parseFontSize(sj, "fontSize")
    let fw = parseFontWeight(sj, "fontWeight")

    // Handle explicit fontStyle (e.g. "italic") — combines with fontWeight weight value
    const fontStyleStr = sj.tryGetString("fontStyle")
    const styleLower = fontStyleStr.toLowerCase()
    if (styleLower === "italic") {
        const weightNum: int = parseFontWeightNumeric(sj, "fontWeight") ?? FontWeight.NORMAL.valueOf()
        fw = FontStyle.make(weightNum, FontWidth.NORMAL, FontSlant.ITALIC)
    }
    // "normal" / "regular" → upright (default), no override needed
    const ta = parseTextAlign(sj, "textAlign")
    const ts = getHexColor(sj, "borderColor")
    const tsw = parseFontSize(sj, "borderWidth")
    const maxLinesValue = parseMaxLines(sj, "maxLines")
    const overflowMode = parseTextOverflow(sj, "textOverflow")
    const minFontSizeValue = parseFontSize(sj, "minFontSize")
    const maxFontSizeValue = parseFontSize(sj, "maxFontSize")
    const fontScaleMode = parseFontScaleMode(sj, "fontScaleMode")
    const minFontScale = parseFontScale(sj, "minFontScale")
    const maxFontScale = parseFontScale(sj, "maxFontScale")
    if (fs !== undefined || fw !== undefined || ta !== undefined || ts !== undefined || tsw !== undefined || maxLinesValue !== undefined || overflowMode !== undefined ||
        minFontSizeValue !== undefined || maxFontSizeValue !== undefined || fontScaleMode !== undefined || minFontScale !== undefined || maxFontScale !== undefined) {
        const textOpts: TextStyle = {}
        if (fs !== undefined) textOpts.fontSize = fs
        if (fw !== undefined) textOpts.fontStyle = fw
        if (ta !== undefined) textOpts.textAlign = ta
        if (ts !== undefined) textOpts.textStroke = ts
        if (tsw !== undefined) textOpts.textStrokeWidth = tsw
        if (maxLinesValue !== undefined) textOpts.maxLines = maxLinesValue
        if (overflowMode !== undefined) textOpts.textOverflow = overflowMode
        if (minFontSizeValue !== undefined) textOpts.minFontSize = minFontSizeValue
        if (maxFontSizeValue !== undefined) textOpts.maxFontSize = maxFontSizeValue
        if (fontScaleMode !== undefined) textOpts.fontScaleMode = fontScaleMode
        if (minFontScale !== undefined) textOpts.minFontScale = minFontScale
        if (maxFontScale !== undefined) textOpts.maxFontScale = maxFontScale
        UseTextOptions(textOpts)
    }

    // fontColor is the glyph color: map it to `textColor` (the foreground
    // alias) so it survives even when a fill color is also in play.
    const fc = getHexColor(sj, "fontColor")
    if (fc !== undefined) UseStyle({ textColor: fc })
}

/** Parse a font size given as "24fp"/"24" (string) or 24 (number) into points. */
function parseFontSize(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) return e.asDouble()
    if (e.jsonType === jsonx.JsonType.JsonString) {
        const n = Number.parseFloat(e.asString().trim())
        if (!Number.isNaN(n)) return n
    }
    return undefined
}

/** Parse a font scale ratio ("0.5"/0.5) into a number. */
function parseFontScale(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const v = e.asDouble()
        return v >= 0 ? v : undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonString) {
        const n = Number.parseFloat(e.asString().trim())
        if (!Number.isNaN(n) && n >= 0) return n
    }
    return undefined
}

/** Parse fontScaleMode ("followSystem" | "custom") into a FontScaleMode. */
function parseFontScaleMode(obj: jsonx.JsonElement, key: string): FontScaleMode | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    switch (e.asString().trim().toLowerCase()) {
        case "custom": return FontScaleMode.Custom
        case "followsystem":
        case "follow_system":
        case "system": return FontScaleMode.FollowSystem
        default: return undefined
    }
}

/** Parse fontWeight ("bold"/"italic"/"normal" or numeric 100-900) into a FontStyle. */
function parseFontWeight(obj: jsonx.JsonElement, key: string): FontStyle | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined

    // Handle numeric font weight (100-900)
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const weight = e.asDouble()
        if (weight >= 100 && weight <= 900) {
            return FontStyle.make(weight.toInt())
        }
        return undefined
    }

    // Handle string font weight
    if (e.jsonType === jsonx.JsonType.JsonString) {
        let fontWeightStr = e.asString().trim().toLowerCase()
        switch (fontWeightStr) {
            case "bold":
            case "bolder": return FontStyle.BOLD
            case "normal":
            case "regular": return FontStyle.NORMAL
        }
        let fontWeightNum = Number.parseInt(fontWeightStr)
        if (Number.isFinite(fontWeightNum) && fontWeightNum > 0) {
            return FontStyle.make(fontWeightNum.toInt())
        }
        return undefined
    }

    return undefined
}

/** Extract the numeric weight value from a fontWeight style property (100-900). */
function parseFontWeightNumeric(obj: jsonx.JsonElement, key: string): int | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const weight = e.asDouble()
        if (weight >= 100 && weight <= 900) return weight.toInt()
        return undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonString) {
        let s = e.asString().trim().toLowerCase()
        switch (s) {
            case "bold": case "bolder": return FontWeight.BOLD
            case "normal": case "regular": return FontWeight.NORMAL
        }
        let n = Number.parseInt(s)
        if (Number.isFinite(n) && n >= 100 && n <= 900) return n.toInt()
        return undefined
    }
    return undefined
}

/** Parse textAlign ("start"/"center"/"end") into a TextAlignment. */
function parseTextAlign(obj: jsonx.JsonElement, key: string): TextAlignment | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    switch (e.asString().trim().toLowerCase()) {
        case "center": return TextAlignment.Center
        case "end":
        case "right": return TextAlignment.End
        case "start":
        case "left": return TextAlignment.Start
        default: return undefined
    }
}

function parseMaxLines(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonNumber) return undefined
    const v = e.asDouble()
    if (v < 0) return undefined  // spec range is [0, inf]; 0 is valid (zero lines)
    return v.toInt()
}

function parseTextOverflow(obj: jsonx.JsonElement, key: string): TextOverflow | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    switch (e.asString().trim().toLowerCase()) {
        case "clip": return TextOverflow.Clip
        case "ellipsis": return TextOverflow.Ellipsis
        case "overflow": return TextOverflow.Overflow
        default: return undefined
    }
}
