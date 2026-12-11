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

const LENGTH_RE: RegExp = new RegExp("^-?\\d+(\\.\\d+)?(vp|fp|%)?$")
const COLOR_RE: RegExp = new RegExp("^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")

export class PerSideLengths {
    top: number = 0
    bottom: number = 0
    left: number = 0
    right: number = 0
}

export class PerCornerRadius {
    topLeft: number = 0
    topRight: number = 0
    bottomLeft: number = 0
    bottomRight: number = 0
}

export class ConstraintSizeProps {
    minWidth?: number
    maxWidth?: number
    minHeight?: number
    maxHeight?: number
}

export class LinearGradientProps {
    direction?: string
    colors: (string | number)[][] = []
    repeating: boolean = false
}

export class ShadowProps {
    radius?: number
    color?: string
    offsetX?: number
    offsetY?: number
    fill?: boolean
    type?: string
}

export class StyleProperties {
    width?: number | string
    height?: number | string
    constraintSize?: ConstraintSizeProps
    margin?: PerSideLengths | number
    padding?: number
    /** Per-side padding, set when padding is specified as {top,bottom,left,right} object. */
    paddingSides?: PerSideLengths
    borderRadius?: PerCornerRadius | number
    borderWidth?: number
    borderColor?: string
    backgroundColor?: string
    backgroundImage?: string
    backgroundImageSizeWithStyle?: string
    linearGradient?: LinearGradientProps
    layoutWeight?: number
    flexShrink?: number
    shadow?: ShadowProps | string
    visibility?: string
    clip?: boolean
}

export function parseStyles(jsonElement: jsonx.JsonElement | undefined): StyleProperties | undefined {
    if (jsonElement === undefined || jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const props = new StyleProperties()
    props.width = parseDimension(jsonElement, "width")
    props.height = parseDimension(jsonElement, "height")
    props.constraintSize = parseConstraintSize(jsonElement)
    props.margin = parseEdgeLength(jsonElement, "margin")
    // Padding: support number (uniform) or object {top,right,bottom,left} (per-side)
    const padElem = jsonElement.tryGetElement("padding")
    if (padElem !== undefined) {
        if (padElem.jsonType === jsonx.JsonType.JsonNumber) {
            const v = padElem.asDouble()
            if (v >= 0) props.padding = v
        } else if (padElem.jsonType === jsonx.JsonType.JsonObject) {
            const sides = new PerSideLengths()
            const pt = getNumber(padElem, "top")
            if (pt !== undefined) sides.top = pt
            const pb = getNumber(padElem, "bottom")
            if (pb !== undefined) sides.bottom = pb
            const pl = getNumber(padElem, "left")
            if (pl !== undefined) sides.left = pl
            const pr = getNumber(padElem, "right")
            if (pr !== undefined) sides.right = pr
            props.paddingSides = sides
        }
    }
    props.borderRadius = parseCornerRadius(jsonElement)
    const bwElem = jsonElement.tryGetElement("borderWidth")
    if (bwElem !== undefined && bwElem.jsonType === jsonx.JsonType.JsonNumber) {
        const v = bwElem.asDouble()
        if (v >= 0) props.borderWidth = v
    }
    props.borderColor = parseHexColor(jsonElement, "borderColor")
    props.backgroundColor = parseHexColor(jsonElement, "backgroundColor")
    props.backgroundImage = getString(jsonElement, "backgroundImage")
    props.backgroundImageSizeWithStyle = getString(jsonElement, "backgroundImageSizeWithStyle")
    props.linearGradient = parseLinearGradient(jsonElement)
    const lw = getNumber(jsonElement, "layoutWeight")
    if (lw !== undefined && lw > 0) props.layoutWeight = lw
    const fs = getNumber(jsonElement, "flexShrink")
    if (fs !== undefined) props.flexShrink = fs < 0 ? 0 : fs > 1 ? 1 : fs
    props.shadow = parseShadow(jsonElement)
    const vis = getString(jsonElement, "visibility")
    if (vis !== undefined) {
        const v = vis.trim()
        if (v === "visible" || v === "hidden" || v === "none") props.visibility = v
    }
    const clipElem = jsonElement.tryGetElement("clip")
    if (clipElem !== undefined) {
        const clipType = clipElem.jsonType
        if (clipType === jsonx.JsonType.JsonTrue || clipType === jsonx.JsonType.JsonFalse) {
            props.clip = clipElem.asBoolean()
        }
    }
    return props
}

// ─── Helpers ────────────────────────────────────────────

function getString(obj: jsonx.JsonElement, key: string): string | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    return e.asString()
}

function getNumber(obj: jsonx.JsonElement, key: string): number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonNumber) return undefined
    return e.asDouble()
}

function parseDimension(obj: jsonx.JsonElement, key: string): number | string | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const v = e.asDouble()
        if (v >= 0) return v
        return undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonString) {
        const s = e.asString().trim()
        if (s.length === 0) return undefined
        const lower = s.toLowerCase()
        if (lower === "matchparent" || lower === "match_parent") return "matchParent"
        if (lower === "wrapcontent" || lower === "wrap_content") return "wrapContent"
        if (LENGTH_RE.test(s)) return s
    }
    return undefined
}

function parseEdgeLength(obj: jsonx.JsonElement, key: string): PerSideLengths | number | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const v = e.asDouble()
        if (v >= 0) return v
        return undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonObject) {
        const sides = new PerSideLengths()
        const t = getNumber(e, "top")
        if (t !== undefined) sides.top = t
        const b = getNumber(e, "bottom")
        if (b !== undefined) sides.bottom = b
        const l = getNumber(e, "left")
        if (l !== undefined) sides.left = l
        const r = getNumber(e, "right")
        if (r !== undefined) sides.right = r
        return sides
    }
    return undefined
}

function parseCornerRadius(obj: jsonx.JsonElement): PerCornerRadius | number | undefined {
    const e = obj.tryGetElement("borderRadius")
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonNumber) {
        const v = e.asDouble()
        if (v >= 0) return v
        return undefined
    }
    if (e.jsonType === jsonx.JsonType.JsonObject) {
        const c = new PerCornerRadius()
        const tl = getNumber(e, "topLeft")
        if (tl !== undefined) c.topLeft = tl
        const tr = getNumber(e, "topRight")
        if (tr !== undefined) c.topRight = tr
        const bl = getNumber(e, "bottomLeft")
        if (bl !== undefined) c.bottomLeft = bl
        const br = getNumber(e, "bottomRight")
        if (br !== undefined) c.bottomRight = br
        return c
    }
    return undefined
}

function parseConstraintSize(obj: jsonx.JsonElement): ConstraintSizeProps | undefined {
    const e = obj.tryGetElement("constraintSize")
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const cs = new ConstraintSizeProps()
    cs.minWidth = getNumber(e, "minWidth")
    cs.maxWidth = getNumber(e, "maxWidth")
    cs.minHeight = getNumber(e, "minHeight")
    cs.maxHeight = getNumber(e, "maxHeight")
    return cs
}

function parseHexColor(obj: jsonx.JsonElement, key: string): string | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    const s = e.asString().trim()
    if (COLOR_RE.test(s)) return s
    return undefined
}

function parseLinearGradient(obj: jsonx.JsonElement): LinearGradientProps | undefined {
    const e = obj.tryGetElement("linearGradient")
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const lg = new LinearGradientProps()
    const dir = getString(e, "direction")
    if (dir !== undefined) lg.direction = dir
    const colorsElem = e.tryGetElement("colors")
    if (colorsElem !== undefined && colorsElem.jsonType === jsonx.JsonType.JsonArray) {
        const arr = colorsElem.asArray()
        for (let i = 0; i < arr.length; i++) {
            const item = arr[i]
            if (item.jsonType === jsonx.JsonType.JsonArray) {
                const inner = item.asArray()
                if (inner.length >= 2) {
                    const colorElem = inner[0]
                    if (colorElem.jsonType === jsonx.JsonType.JsonString) {
                        const stopElem = inner[1]
                        const stop = stopElem.jsonType === jsonx.JsonType.JsonNumber ? stopElem.asDouble() : 0.0
                        lg.colors.push([colorElem.asString(), stop])
                    }
                }
            }
        }
    }
    const repElem = e.tryGetElement("repeating")
    if (repElem !== undefined) {
        const repType = repElem.jsonType
        if (repType === jsonx.JsonType.JsonTrue) {
            lg.repeating = true
        } else if (repType === jsonx.JsonType.JsonFalse) {
            lg.repeating = false
        }
    }
    return lg.colors.length > 0 ? lg : undefined
}

function parseShadow(obj: jsonx.JsonElement): ShadowProps | string | undefined {
    const e = obj.tryGetElement("shadow")
    if (e === undefined) return undefined
    if (e.jsonType === jsonx.JsonType.JsonString) return e.asString()
    if (e.jsonType === jsonx.JsonType.JsonObject) {
        const s = new ShadowProps()
        s.radius = getNumber(e, "radius")
        s.color = getString(e, "color")
        s.offsetX = getNumber(e, "offsetX")
        s.offsetY = getNumber(e, "offsetY")
        s.type = getString(e, "type")
        return s
    }
    return undefined
}

