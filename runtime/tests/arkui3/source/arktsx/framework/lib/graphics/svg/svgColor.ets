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

import { Color } from "../color"

/**
 * The three ways an SVG shape can be painted: not at all, a solid color,
 * or a gradient defined in `<defs>` and referenced by id.
 */
export enum SvgPaintKind {
    None = 0,
    Color = 1,
    Gradient = 2,
}

/** A fill or stroke descriptor resolved from an SVG presentation attribute. */
export class SvgPaint {
    readonly kind: SvgPaintKind
    readonly color: Color
    readonly gradientId: string

    private constructor(kind: SvgPaintKind, color: Color, gradientId: string) {
        this.kind = kind
        this.color = color
        this.gradientId = gradientId
    }

    static none(): SvgPaint {
        return new SvgPaint(SvgPaintKind.None, Color.Black, "")
    }

    static ofColor(color: Color): SvgPaint {
        return new SvgPaint(SvgPaintKind.Color, color, "")
    }

    static ofGradient(id: string): SvgPaint {
        return new SvgPaint(SvgPaintKind.Gradient, Color.Black, id)
    }
}

/**
 * Parses a CSS/SVG color token. Handles the forms the animated-card corpus uses:
 * `#rgb`/`#rrggbb`, `rgb(r,g,b)`, `rgba(r,g,b,a)` and `hsl(h, s%, l%)`.
 * Named colors are intentionally out of scope (none appear in the test cards).
 */
export function parseSvgColor(text: string): Color | undefined {
    const t = text.trim()
    if (t.length === 0) return undefined
    if (t.startsWith("hsl") || t.startsWith("hsla")) return parseHsl(t)
    if (t.startsWith("#") || t.startsWith("rgb") || t.startsWith("0x")) {
        return Color.parseSafely(t)
    }
    return undefined
}

/** Parses `hsl(h, s%, l%)` / `hsla(h, s%, l%, a)` into an {@link Color}. */
function parseHsl(text: string): Color | undefined {
    const open = text.indexOf("(")
    const close = text.lastIndexOf(")")
    if (open < 0 || close < 0) return undefined
    const parts = text.substring(open + 1, close).split(",")
    if (parts.length < 3) return undefined
    const hue = parseFloat(parts[0].trim())
    const saturationPct = parseFloat(parts[1].trim().replace("%", ""))
    const lightPct = parseFloat(parts[2].trim().replace("%", ""))
    let alpha = 1.0
    if (parts.length >= 4) {
        alpha = parseFloat(parts[3].trim())
    }
    const s = saturationPct / 100.0
    const l = lightPct / 100.0
    // HSL -> HSV so the value feeds straight into Color.hsv.
    const v = l + s * Math.min(l, 1.0 - l)
    const sv = v <= 0.000001 ? 0.0 : 2.0 * (1.0 - l / v)
    return Color.hsv(hue, sv, v, alpha)
}

/**
 * Resolves a `fill`/`stroke` presentation attribute. A missing or `none`
 * value produces {@link SvgPaintKind.None}; `url(#id)` produces a gradient
 * reference; anything else is parsed as a color. Unrecognized color text
 * falls back to `defaultColor` (or `None`).
 */
export function parseSvgPaint(text: string | undefined, defaultColor?: Color): SvgPaint {
    if (text === undefined) {
        return defaultColor === undefined ? SvgPaint.none() : SvgPaint.ofColor(defaultColor)
    }
    const t = text.trim()
    if (t.length === 0 || t === "none") return SvgPaint.none()
    if (t.startsWith("url(")) {
        const close = t.lastIndexOf(")")
        const id = t.substring(t.indexOf("#") + 1, close >= 0 ? close : t.length).trim()
        if (id.length > 0) return SvgPaint.ofGradient(id)
        return SvgPaint.none()
    }
    const color = parseSvgColor(t)
    if (color !== undefined) return SvgPaint.ofColor(color)
    return defaultColor === undefined ? SvgPaint.none() : SvgPaint.ofColor(defaultColor)
}
