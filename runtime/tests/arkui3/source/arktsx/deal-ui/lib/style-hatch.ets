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

// The `style` escape hatch: a raw JSON object merged into the framework Style of
// the component that carries it, for the cases the named attributes do not
// reach. It exists because an aesthetics critique is open-ended prose —
// "place element edges on a consistent grid", "give the container enough
// height" — and a closed attribute set would make the rest unfixable.
//
// ArkTS has no reflection, so this is an explicit allowlist walk, not a blind
// merge. It lives outside the renderer because it is pure logic over a Style
// object, and the test harness cannot instantiate a component.

import { Color, Style, TextAlignment, TextOverflow, TextStyle, indents, roundedCorners } from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"

/** Keys that name a box's own colour, size or spacing. */
const BOX_COLOR_KEYS: string[] = ["background", "backgroundColor"]
/** Text keys, which name a glyph's appearance rather than its box. */
const TEXT_KEYS: string[] = ["color", "fontSize", "fontWeight", "letterSpacing", "lineSpacing", "maxLines", "align"]

/**
 * Messages already warned about. A descriptor re-runs on every render, so an
 * unguarded warning for one bad node would print on every frame.
 *
 * Process-lifetime and never cleared: the keys are the distinct mistakes a file
 * makes, not the nodes that make them, so the set is bounded by the vocabulary of
 * the file rather than by how often it renders.
 */
const reported: Set<string> = new Set<string>()

function reportOnce(message: string): void {
    if (reported.has(message)) {
        return
    }
    reported.add(message)
    console.error("[deal-ui] style: " + message)
}

/**
 * Parses a `style` prop's JSON object. Undefined when the prop is absent, empty,
 * malformed, or not an object — the node then renders with only its named
 * attributes, which is how it rendered before the prop existed.
 */
export function parseStyleProp(spec: string): jsonx.JsonElement | undefined {
    if (spec.length === 0) {
        return undefined // absent: no parse, no warning
    }
    try {
        const element = JSON.parseJsonElement(spec)
        if (element.jsonType !== jsonx.JsonType.JsonObject) {
            reportOnce("the `style` prop is not a JSON object: " + spec)
            return undefined
        }
        return element
    } catch (e) {
        reportOnce("the `style` prop is not valid JSON (" + e.message + "): " + spec)
        return undefined
    }
}

/** The colour a key names, or undefined when absent or unparseable. */
/**
 * Colour specs already found not to be colours. A descriptor re-runs on every
 * render, and [Color.parseSafely] warns with a formatted stack trace for every
 * string it cannot read — so without this, one bad hex written by a model prints
 * a stack per node per render, for the life of the process. Keyed by the spec,
 * which is bounded by what the file actually contains.
 */
const rejectedColors: Set<string> = new Set<string>()

/** A colour spec, or undefined when it is absent or is not a colour. */
export function parseColorOrUndefined(spec: string): Color | undefined {
    if (spec.length === 0 || rejectedColors.has(spec)) {
        return undefined
    }
    const parsed = Color.parseSafely(spec)
    if (parsed === undefined) {
        rejectedColors.add(spec)
    }
    return parsed
}

function colorOf(element: jsonx.JsonElement, key: string): Color | undefined {
    return parseColorOrUndefined(element.tryGetElement(key)?.tryAsString() ?? "")
}

/** A non-negative number, or undefined when absent, wrong-typed or negative. */
function sizeOf(element: jsonx.JsonElement, key: string): double | undefined {
    const value = element.tryGetElement(key)?.tryAsDouble()
    if (value === undefined || !(value >= 0)) {
        return undefined
    }
    return value
}

/**
 * Applies the box keys to a component's style: the inside spacing, the outside
 * spacing, the size, the corner radius and the opacity, and — when [allowFill] —
 * the fill. A key that is unknown, wrong-typed or unparseable is skipped and the
 * rest still apply.
 *
 * [allowFill] is false for a Text, where the single colour slot paints the
 * glyphs: a `background` key there would recolour the letters.
 */
export function applyBoxStyle(target: Style, element: jsonx.JsonElement | undefined, allowFill: boolean): void {
    if (element === undefined) {
        return
    }

    if (allowFill) {
        for (let i = 0; i < BOX_COLOR_KEYS.length; i++) {
            const fill = colorOf(element, BOX_COLOR_KEYS[i])
            if (fill !== undefined) {
                target.color = fill
                break
            }
        }
    }

    const padding = sizeOf(element, "padding")
    if (padding !== undefined) {
        target.padding = indents(padding)
    }

    const margin = sizeOf(element, "margin")
    if (margin !== undefined) {
        target.margin = indents(margin)
    }

    const width = sizeOf(element, "width")
    if (width !== undefined) {
        target.width = width
    }

    const height = sizeOf(element, "height")
    if (height !== undefined) {
        target.height = height
    }

    const corners = sizeOf(element, "corners")
    if (corners !== undefined) {
        target.corners = roundedCorners(corners)
    }

    const opacity = element.tryGetElement("opacity")?.tryAsDouble()
    if (opacity !== undefined) {
        target.opacity = opacity < 0 ? 0 : (opacity > 1 ? 1 : opacity)
    }
}

/**
 * Applies the text keys to a glyph's style. `color` here is the *text* colour —
 * on a Text the single colour slot paints the glyphs, so a `background` key is
 * deliberately dropped rather than allowed to repaint the letters.
 */
export function applyTextStyle(target: TextStyle, element: jsonx.JsonElement | undefined): void {
    if (element === undefined) {
        return
    }

    const foreground = colorOf(element, "color")
    if (foreground !== undefined) {
        target.foreground = foreground
    }

    const fontSize = sizeOf(element, "fontSize")
    if (fontSize !== undefined) {
        target.fontSize = fontSize
    }

    const fontWeight = sizeOf(element, "fontWeight")
    if (fontWeight !== undefined) {
        target.fontStyle = FontStyle.make(fontWeight.toInt())
    }

    const letterSpacing = sizeOf(element, "letterSpacing")
    if (letterSpacing !== undefined) {
        target.letterSpacing = letterSpacing
    }

    const lineSpacing = sizeOf(element, "lineSpacing")
    if (lineSpacing !== undefined) {
        target.lineSpacing = lineSpacing
    }

    const align = element.tryGetElement("align")?.tryAsString() ?? ""
    if (align === "start") {
        target.textAlign = TextAlignment.Start
    } else if (align === "center") {
        target.textAlign = TextAlignment.Center
    } else if (align === "end") {
        target.textAlign = TextAlignment.End
    } else if (align.length > 0) {
        reportOnce("`align` is one of start, center, end — not \"" + align + "\"")
    }

    // A line cap without an overflow mode is not the fix the text-overflow rule
    // asks for: clipping mid-word is not a fix. They travel together.
    const maxLines = sizeOf(element, "maxLines")
    if (maxLines !== undefined && maxLines > 0) {
        target.maxLines = maxLines.toInt()
        target.textOverflow = TextOverflow.Ellipsis
    }
}

const BOX_KEYS: string[] = ["background", "backgroundColor", "padding", "margin", "width", "height", "corners", "opacity"]

/** Whether this element carries any box key, so a caller can skip building a style object. */
export function hasBoxKeys(element: jsonx.JsonElement | undefined): boolean {
    if (element === undefined) {
        return false
    }
    for (let i = 0; i < BOX_KEYS.length; i++) {
        if (element.tryGetElement(BOX_KEYS[i]) !== undefined) {
            return true
        }
    }
    return false
}

/** Whether this element carries any text key at all, so a caller can skip a style object. */
export function hasTextKeys(element: jsonx.JsonElement | undefined): boolean {
    if (element === undefined) {
        return false
    }
    for (let i = 0; i < TEXT_KEYS.length; i++) {
        if (element.tryGetElement(TEXT_KEYS[i]) !== undefined) {
            return true
        }
    }
    return false
}
