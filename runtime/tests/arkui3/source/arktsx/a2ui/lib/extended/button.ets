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
 * Extended Button — uses "label" (direct string) instead of "child" (component ID ref).
 * Supports styles, action, onClick, enabled, borderRadius from styles.
 * Action takes priority over onClick (per schema).
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { UseStyle, Text as ArkText, SizePolicy, Color, Button as ArkButton, ButtonStyle, OnClick, Component, TextStyle, FontScaleMode } from "arktsx.ui"
import { PointerEvent, FontStyle } from 'arktsx.graphics'
import { ComponentCommonOptions, Action, ActionParser, DynamicValueResolver, DynamicParser, DynamicType, DynamicTypeChecker, DynamicBoolean, DynamicString } from "../types"
import { applyStyles } from "../styles/styleApplier"
import { parseStyles } from "../styles/styleParser"
import { parseStylesField, parseEventHandlers, EventHandlerChain, getHexColor, ExtendedRegistryComponent } from "./common"
import { currentDynamicValueResolver, currentSurfaceState } from "../state"

export class ExtendedButtonOptions extends ComponentCommonOptions {
    label?: DynamicString
    action?: Action
    enabled?: DynamicBoolean
    styles?: jsonx.JsonElement
    onClick?: EventHandlerChain
    constructor() { super() }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedButtonOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedButtonOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined) options.label = DynamicParser.parseDynamicString(labelElem)
        const actionElem = jsonElement.tryGetElement("action")
        if (actionElem !== undefined) options.action = ActionParser.parseAction(actionElem)
        const enabledElem = jsonElement.tryGetElement("enabled")
        if (enabledElem !== undefined) options.enabled = DynamicParser.parseDynamicBoolean(enabledElem)
        options.styles = parseStylesField(jsonElement)
        if (options.action === undefined) options.onClick = parseEventHandlers(jsonElement, "onClick")
        return options
    }
}

@memo
export function ExtendedButton(options: ExtendedButtonOptions): void {
    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()

    // Extract font-related styles from options.styles
    const styles = options.styles
    const fontSize = styles !== undefined ? parseFontSize(styles, "fontSize") : undefined
    const fontWeight = styles !== undefined ? parseFontWeight(styles) : undefined
    const fontColor = styles !== undefined ? getHexColor(styles, "fontColor") : undefined
    const minFontSize = styles !== undefined ? parseFontSize(styles, "minFontSize") : undefined
    const maxFontSize = styles !== undefined ? parseFontSize(styles, "maxFontSize") : undefined
    const fontScaleMode = styles !== undefined ? parseFontScaleMode(styles, "fontScaleMode") : undefined
    const minFontScale = styles !== undefined ? parseFontScale(styles, "minFontScale") : undefined
    const maxFontScale = styles !== undefined ? parseFontScale(styles, "maxFontScale") : undefined

    // Build textStyle object from parsed font properties
    const textStyle: TextStyle = {}
    if (fontSize !== undefined) textStyle.fontSize = fontSize
    if (fontWeight !== undefined) textStyle.fontStyle = fontWeight
    if (fontColor !== undefined) textStyle.color = fontColor
    if (minFontSize !== undefined) textStyle.minFontSize = minFontSize
    if (maxFontSize !== undefined) textStyle.maxFontSize = maxFontSize
    if (fontScaleMode !== undefined) textStyle.fontScaleMode = fontScaleMode
    if (minFontScale !== undefined) textStyle.minFontScale = minFontScale
    if (maxFontScale !== undefined) textStyle.maxFontScale = maxFontScale

    // Style is an INLINE LITERAL arg to ArkButton (not a const extracted to a local,
    // which would be re-allocated every memo invoke and defeat the runtime's literal
    // caching). onClick is computed in place in the style — that scopes it to the
    // button's own node (a top-level OnClick would attach to the parent ComponentNode
    // since this @memo has no Component wrapper, firing every sibling on one click).
    // `disabled` handles enable/disable, so the handler doesn't capture an enabled flag.
    // Wrap in ExtendedRegistryComponent so object `margin` (e.g. {top,left}) is
    // translated to padding on a wrapper Container — ArkButton itself doesn't route
    // through ExtendedRegistryComponent, so object margins were silently dropped (A-4).
    // The styles JSON is parsed once here and the result is threaded into both the
    // wrapper decision and the content's applyStyles (double walk otherwise).
    const styleProps = styles !== undefined ? parseStyles(styles) : undefined
    ExtendedRegistryComponent(styles, () => {
        ArkButton({
            // @SuppressWarnings("implicit-truthiness")
            text: (options.label ? resolver.resolveDynamicString(options.label!) : undefined) ?? "",
            // @SuppressWarnings("implicit-truthiness")
            disabled: !((options.enabled ? resolver.resolveDynamicBoolean(options.enabled!) : undefined) ?? true),
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            textStyle: textStyle,
            onClick: (_event: PointerEvent): void => {
                if (options.action !== undefined) {
                    options.action!.invoke(resolver)
                } else if (options.onClick !== undefined) {
                    options.onClick!.wire(resolver, surfaceState)()
                }
            },
        }) {
            // Apply common styles (width, height, backgroundColor, borderRadius, etc.)
            // on the button's own node — ArkButton's variant/default fill ignores the
            // JSON background, so it must be applied here (see !1430 regression).
            if (styleProps !== undefined) applyStyles(styleProps)
        }
    }, styleProps)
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

/** Parse fontWeight ("bold"/"normal"/"regular"/"medium"/"bolder"/number) into a FontStyle. */
function parseFontWeight(obj: jsonx.JsonElement): FontStyle | undefined {
    const e = obj.tryGetElement("fontWeight")
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const weight = e.asDouble()
        if (weight >= 100 && weight <= 900) {
            return FontStyle.make(weight.toInt())
        }
        return undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonString) {
        switch (e.asString().trim().toLowerCase()) {
            case "lighter": return FontStyle.make(300)
            case "bold": return FontStyle.BOLD          // 700
            case "bolder": return FontStyle.make(900)
            case "medium": return FontStyle.make(500)   // spec: medium = 500
            case "normal":
            case "regular": return FontStyle.NORMAL      // 400
            default: return undefined
        }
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
