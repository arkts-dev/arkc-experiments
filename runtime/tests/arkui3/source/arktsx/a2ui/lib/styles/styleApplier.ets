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
import { UseStyle, Color, SizePolicy, Indents, shadow, shadowBlur, shadowInner, Shadow } from "arktsx.ui"
import { Point } from "arktsx.graphics"
import { RoundedCorners, LinearGradient, GradientDirection, stroke } from "arktsx.ui"
import { StyleProperties, parseStyles, PerCornerRadius, PerSideLengths, LinearGradientProps, ShadowProps } from "./styleParser"
import { parseHexColor } from "../extended/common"

@memo
export function applyStyles(props: StyleProperties): void {
    const w = props.width
    if (w !== undefined) {
        if (typeof w === "number") UseStyle({ width: w as number })
        else {
            const ws = w as string
            if (ws === "matchParent") UseStyle({ widthPolicy: SizePolicy.Stretched })
            else if (ws === "wrapContent") UseStyle({ widthPolicy: SizePolicy.Wrapped })
            else UseStyle({ widthSpec: ws })
        }
    }

    const h = props.height
    if (h !== undefined) {
        if (typeof h === "number") UseStyle({ height: h as number })
        else {
            const hs = h as string
            if (hs === "matchParent") UseStyle({ heightPolicy: SizePolicy.Stretched })
            else if (hs === "wrapContent") UseStyle({ heightPolicy: SizePolicy.Wrapped })
            else UseStyle({ heightSpec: hs })
        }
    }

    const bg = props.backgroundColor
    if (bg !== undefined) {
        const c = parseHexColor(bg)
        if (c !== undefined) UseStyle({ backgroundColor: c })
    }

    const margin = props.margin
    if (margin !== undefined && typeof margin === "number") {
        // margin applied via component; number works
    }

    const pad = props.padding
    if (pad !== undefined && typeof pad === "number") {
        UseStyle({ padding: Indents.dp(pad, pad, pad, pad) })
    }

    const padSides = props.paddingSides
    if (padSides !== undefined) {
        UseStyle({ padding: Indents.dp(padSides.left, padSides.top, padSides.right, padSides.bottom) })
    }

    const br = props.borderRadius
    if (br !== undefined) {
        if (typeof br === "number") {
            UseStyle({ corners: RoundedCorners.dp(br as number) })
        } else {
            const c = br as PerCornerRadius
            UseStyle({ corners: RoundedCorners.dp(c.topLeft, c.topRight, c.bottomRight, c.bottomLeft) })
        }
    }

    // Border: borderWidth + borderColor
    const bw = props.borderWidth
    const bc = props.borderColor
    if (bw !== undefined) {
        const width = parseBorderWidth(bw)
        if (width !== undefined) {
            const borderColor = bc !== undefined ? parseHexColor(bc) : Color.Black
            if (borderColor !== undefined) {
                UseStyle({ stroke: stroke(width, borderColor) })
            }
        }
    }

    // Linear gradient
    const lg = props.linearGradient
    if (lg !== undefined) {
        const gradient = parseLinearGradient(lg)
        if (gradient !== undefined) {
            UseStyle({ gradient: gradient })
        }
    }

    // Shadow
    const sh = props.shadow
    if (sh !== undefined) {
        const shadowValue = parseShadowValue(sh)
        if (shadowValue !== undefined) {
            UseStyle({ shadow: shadowValue })
        }
    }

    // constraintSize
    const cs = props.constraintSize
    if (cs !== undefined) {
        const cso = cs
        if (cso.minWidth !== undefined) UseStyle({ minWidth: cso.minWidth })
        if (cso.maxWidth !== undefined) UseStyle({ maxWidth: cso.maxWidth })
        if (cso.minHeight !== undefined) UseStyle({ minHeight: cso.minHeight })
        if (cso.maxHeight !== undefined) UseStyle({ maxHeight: cso.maxHeight })
    }

    const lw = props.layoutWeight
    if (lw !== undefined && lw > 0) UseStyle({ flowWeight: lw })

    const vis = props.visibility
    if (vis !== undefined) UseStyle({ visible: vis === "visible" })

    if (props.clip !== undefined) {
        UseStyle({ clippable: props.clip })
    } else if (props.borderRadius !== undefined) {
        // Auto-clip when borderRadius is set (without explicit clip=false) to prevent
        // content from overflowing rounded container boundaries.
        UseStyle({ clippable: true })
    }
}

@memo
export function applyStylesFromJson(jsonElement: jsonx.JsonElement, skipBackgroundColor: boolean): void {
    const props = parseStyles(jsonElement)
    if (props === undefined) return
    if (skipBackgroundColor) props.backgroundColor = undefined
    applyStyles(props)
}

function parseBorderWidth(value: number | string): number | undefined {
    if (typeof value === "number") {
        const num = value as number
        if (num > 0 && num < 1) return 1  // round sub-pixel to 1px
        if (num >= 1) return num
        return undefined
    }
    // Parse string like "12px", "12vp", "12fp" - parseInt extracts the number
    const str = value as string
    const num = Number.parseInt(str, 10)
    if (Number.isNaN(num) || num < 0) return undefined
    return num
}

function parseLinearGradient(props: LinearGradientProps): LinearGradient | undefined {
    if (props.colors.length === 0) return undefined

    // Parse colors - format is [["#RRGGBB", stop], ...] or ["#RRGGBB", ...]
    const colors: Color[] = []
    const stops: number[] = []
    let hasStops = false

    for (let i = 0; i < props.colors.length; i++) {
        const colorItem = props.colors[i]
        if (Array.isArray(colorItem) && colorItem.length >= 2) {
            const colorStr = colorItem[0]
            const stopRaw = colorItem[1]
            const stop = typeof stopRaw === "number" ? stopRaw as number : 0.0
            const color = parseHexColor(colorStr as string)
            if (color !== undefined) {
                colors.push(color)
                stops.push(stop)
                hasStops = true
            }
        } else if (typeof colorItem === "string") {
            // Plain color entry; skip non-strings instead of throwing on them
            // (typeof narrows only the branch, so the cast stays).
            const color = parseHexColor(colorItem as string)
            if (color !== undefined) {
                colors.push(color)
            }
        }
    }

    if (colors.length < 2) return undefined

    const colorStops = hasStops ? stops : undefined

    // Check if angle is set (takes priority over direction)
    // Note: The LinearGradientProps doesn't have angle field, but docs mention it
    // We'll use direction for now

    // Map direction string to GradientDirection enum
    const direction = parseGradientDirection(props.direction)
    if (direction !== undefined) {
        return LinearGradient.makeForDirection(direction, colors, colorStops, props.repeating)
    }

    // Default: Left to Right (Right direction)
    return LinearGradient.makeForDirection(GradientDirection.RightCenter, colors, colorStops, props.repeating)
}

function parseShadowValue(value: ShadowProps | string): Shadow | undefined {
    if (typeof value === "string") {
        const s = value as string
        const c = parseHexColor(s)
        return shadow(5, c ?? Color.Black)
    }
    const p = value as ShadowProps
    const colorStr = p.color
    const color = colorStr !== undefined ? (parseHexColor(colorStr) ?? Color.Black) : Color.Black
    const radius = p.radius ?? 10
    const offsetX = p.offsetX ?? 0
    const offsetY = p.offsetY ?? 5
    const typeStr = p.type
    const type = typeStr !== undefined ? typeStr.toLowerCase() : ""
    if (type === "inner") {
        return shadowInner(Point.create(offsetX.toFloat(), offsetY.toFloat()), radius, color)
    }
    if (type === "light") {
        return shadow(radius > 0 ? radius : 5, color)
    }
    // Default: blur shadow.
    return shadowBlur(Point.create(offsetX.toFloat(), offsetY.toFloat()), radius, color)
}

function parseGradientDirection(direction: string | undefined): GradientDirection | undefined {
    if (direction === undefined) return GradientDirection.RightCenter

    const dir = direction.toLowerCase().trim()

    // Map from docs to GradientDirection enum
    // Docs: Left, Right, Top, Bottom, LeftTop, LeftBottom, RightTop, RightBottom, None
    const dirMap: Record<string, GradientDirection> = {
        "left": GradientDirection.LeftCenter,
        "right": GradientDirection.RightCenter,
        "top": GradientDirection.CenterTop,
        "bottom": GradientDirection.CenterBottom,
        "lefttop": GradientDirection.LeftTop,
        "leftbottom": GradientDirection.LeftBottom,
        "righttop": GradientDirection.RightTop,
        "rightbottom": GradientDirection.RightBottom,
        "none": GradientDirection.None
    }

    return dirMap[dir]
}
