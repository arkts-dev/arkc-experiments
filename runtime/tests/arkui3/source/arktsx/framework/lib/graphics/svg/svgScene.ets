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

import { Color } from '../color'
import { XmlElement } from 'arktsx.xml'
import { SvgPaint, parseSvgColor, parseSvgPaint } from './svgColor'
import {
    CssAnimationSpec,
    CssKeyframes,
    CssStyleSheet,
    PropertyAnimation,
    SvgAnimProperty,
    SvgTransform,
    parseAnimationShorthand,
    parseSvgTransform,
    parseFloatValue,
    resolveElementDeclarations,
    clampF,
} from './svgCss'

/** A scene-graph node. Geometry and presentation are stored as pure data so the
 *  tree is trivially disposable; native `Path`/`Shader` objects are owned by the painter. */
export enum SvgNodeKind {
    Group = 0,
    Svg = 1,
    Rect = 2,
    Circle = 3,
    Ellipse = 4,
    Line = 5,
    Polyline = 6,
    Polygon = 7,
    Path = 8,
    Text = 9,
}

export class SvgNode {
    readonly kind: SvgNodeKind
    readonly children: SvgNode[] = []

    // geometry (per kind)
    x: float = 0
    y: float = 0
    width: float = 0
    height: float = 0
    rx: float = 0
    ry: float = 0
    cx: float = 0
    cy: float = 0
    r: float = 0
    x1: float = 0
    y1: float = 0
    x2: float = 0
    y2: float = 0
    points: float[] = []
    d: string = ""
    text: string = ""
    // nested `<svg>` viewport
    viewBox: float[] = [] // [minX, minY, maxX, maxY], empty if absent
    preserveAspectRatio: SvgPreserveAspectRatio = new SvgPreserveAspectRatio()

    // presentation
    transform: SvgTransform[] = []
    transformOriginCenter: boolean = false
    transformOriginX: float = 0
    transformOriginY: float = 0
    opacity: float = 1
    fill: SvgPaint = SvgPaint.ofColor(Color.Black)
    fillOpacity: float = 1
    stroke: SvgPaint = SvgPaint.none()
    strokeWidth: float = 1
    strokeLineCap: string = ""
    strokeLineJoin: string = ""
    strokeDashArray: float[] = []
    strokeDashOffset: float = 0
    clipPathId: string = ""
    // text
    fontSize: float = 16
    fontWeight: float = 400
    textAnchor: string = ""
    dominantBaseline: string = ""

    // resolved CSS animations
    readonly animations: PropertyAnimation[] = []

    constructor(kind: SvgNodeKind) {
        this.kind = kind
    }
}

export class SvgGradientStop {
    offset: float
    color: Color
    constructor(offset: float, color: Color) {
        this.offset = offset
        this.color = color
    }
}

export class SvgPreserveAspectRatio {
    alignX: float = 0.5f // 0 = xMin, 0.5 = xMid, 1 = xMax
    alignY: float = 0.5f // 0 = yMin, 0.5 = yMid, 1 = yMax
    slice: boolean = false
}

export class SvgGradient {
    linear: boolean = true
    x1: float = 0
    y1: float = 0
    x2: float = 0
    y2: float = 0
    cx: float = 0
    cy: float = 0
    r: float = 0
    objectBoundingBox: boolean = true
    readonly stops: SvgGradientStop[] = []
}

export class SvgClipPath {
    readonly nodes: SvgNode[] = []
}

export class SvgDocument {
    root: SvgNode | undefined = undefined
    readonly gradients: Map<string, SvgGradient> = new Map<string, SvgGradient>()
    readonly clipPaths: Map<string, SvgClipPath> = new Map<string, SvgClipPath>()
    viewBox: float[] = [] // root viewBox
    preserveAspectRatio: SvgPreserveAspectRatio = new SvgPreserveAspectRatio()
    width: float = 0
    height: float = 0
    /** True if the document animates at all (drives the frame clock). */
    hasAnimation: boolean = false
    /** True if any animation repeats forever. */
    infinite: boolean = false
    /** Longest finite animation end (ms) across the document. */
    maxEnd: float = 0
}

/** Builds an {@link SvgDocument} from a parsed element tree and its CSS style sheet. */
export function buildSvgDocument(rootElement: XmlElement, sheet: CssStyleSheet): SvgDocument {
    const document = new SvgDocument()
    const root = buildNode(rootElement, sheet, document, undefined)
    document.root = root
    document.width = parseFloatValue(rootElement.attribute("width") ?? "0")
    document.height = parseFloatValue(rootElement.attribute("height") ?? "0")
    document.viewBox = parseViewBox(rootElement.attribute("viewBox"))
    document.preserveAspectRatio = parsePreserveAspectRatio(rootElement.attribute("preserveAspectRatio"))
    return document
}

function buildNode(element: XmlElement, sheet: CssStyleSheet, document: SvgDocument, inheritedFill: SvgPaint | undefined): SvgNode {
    const name = element.name.toLowerCase()
    const node = new SvgNode(kindForTag(name))

    if (name === "defs") {
        buildDefs(element, sheet, document)
        return node
    }
    if (name === "lineargradient" || name === "radialgradient") {
        buildGradient(element, document)
        return node
    }
    if (name === "clippath") {
        buildClipPath(element, sheet, document)
        return node
    }

    const declarations = resolveElementDeclarations(element, sheet)

    // geometry
    node.x = parseFloatValue(element.attribute("x") ?? "0")
    node.y = parseFloatValue(element.attribute("y") ?? "0")
    node.width = parseFloatValue(element.attribute("width") ?? "0")
    node.height = parseFloatValue(element.attribute("height") ?? "0")
    node.rx = parseFloatValue(element.attribute("rx") ?? "0")
    node.ry = parseFloatValue(element.attribute("ry") ?? "0")
    node.cx = parseFloatValue(element.attribute("cx") ?? "0")
    node.cy = parseFloatValue(element.attribute("cy") ?? "0")
    node.r = parseFloatValue(element.attribute("r") ?? "0")
    node.x1 = parseFloatValue(element.attribute("x1") ?? "0")
    node.y1 = parseFloatValue(element.attribute("y1") ?? "0")
    node.x2 = parseFloatValue(element.attribute("x2") ?? "0")
    node.y2 = parseFloatValue(element.attribute("y2") ?? "0")
    node.points = parseNumberList(element.attribute("points") ?? "")
    node.d = element.attribute("d") ?? ""
    node.viewBox = parseViewBox(element.attribute("viewBox"))
    node.preserveAspectRatio = parsePreserveAspectRatio(element.attribute("preserveAspectRatio"))

    // presentation
    node.transform = parseSvgTransform(element.attribute("transform"))
    node.opacity = attrFloat(element, declarations, "opacity", 1)
    const fillAttr = element.attribute("fill")
    if (fillAttr !== undefined) {
        node.fill = parseSvgPaint(fillAttr)
    } else if (inheritedFill !== undefined) {
        node.fill = inheritedFill
    }
    node.fillOpacity = attrFloat(element, declarations, "fill-opacity", 1)
    const strokeAttr = element.attribute("stroke")
    if (strokeAttr !== undefined) node.stroke = parseSvgPaint(strokeAttr)
    node.strokeWidth = attrFloat(element, declarations, "stroke-width", 1)
    node.strokeLineCap = element.attribute("stroke-linecap") ?? ""
    node.strokeLineJoin = element.attribute("stroke-linejoin") ?? ""
    node.strokeDashArray = parseNumberList(declarations.get("stroke-dasharray") ?? element.attribute("stroke-dasharray") ?? "")
    node.strokeDashOffset = attrFloat(element, declarations, "stroke-dashoffset", 0)
    node.clipPathId = clipPathIdFrom(element.attribute("clip-path") ?? "")
    node.text = element.textContent()

    // text presentation
    node.fontSize = attrFloat(element, declarations, "font-size", 16)
    node.fontWeight = attrFloat(element, declarations, "font-weight", 400)
    node.textAnchor = element.attribute("text-anchor") ?? ""
    node.dominantBaseline = element.attribute("dominant-baseline") ?? ""

    // transform-origin (CSS)
    const origin = declarations.get("transform-origin")
    if (origin !== undefined) {
        resolveTransformOrigin(node, origin)
    }

    // resolve animations
    const animationDecl = declarations.get("animation")
    if (animationDecl !== undefined) {
        const spec = parseAnimationShorthand(animationDecl)
        if (spec !== undefined) {
            const keyframes = sheet.keyframes.get(spec.name)
            if (keyframes !== undefined) {
                attachAnimations(node, keyframes, spec)
                document.hasAnimation = true
                if (spec.iterations < 0) {
                    document.infinite = true
                } else {
                    const end = spec.delayMs + spec.durationMs * spec.iterations
                    if (end > document.maxEnd) document.maxEnd = end
                }
            }
        }
    }

    // children
    for (let i = 0; i < element.children.length; i++) {
        const childName = element.children[i].name.toLowerCase()
        if (childName === "style") continue
        if (childName === "defs") {
            buildDefs(element.children[i], sheet, document)
            continue
        }
        const child = buildNode(element.children[i], sheet, document, node.fill)
        node.children.push(child)
    }
    return node
}

function kindForTag(name: string): SvgNodeKind {
    if (name === "svg") return SvgNodeKind.Svg
    if (name === "rect") return SvgNodeKind.Rect
    if (name === "circle") return SvgNodeKind.Circle
    if (name === "ellipse") return SvgNodeKind.Ellipse
    if (name === "line") return SvgNodeKind.Line
    if (name === "polyline") return SvgNodeKind.Polyline
    if (name === "polygon") return SvgNodeKind.Polygon
    if (name === "path") return SvgNodeKind.Path
    if (name === "text") return SvgNodeKind.Text
    return SvgNodeKind.Group
}

function buildDefs(element: XmlElement, sheet: CssStyleSheet, document: SvgDocument): void {
    for (let i = 0; i < element.children.length; i++) {
        const child = element.children[i]
        const name = child.name.toLowerCase()
        if (name === "lineargradient" || name === "radialgradient") {
            buildGradient(child, document)
        } else if (name === "clippath") {
            buildClipPath(child, sheet, document)
        }
    }
}

function buildGradient(element: XmlElement, document: SvgDocument): void {
    const id = element.attribute("id")
    if (id === undefined) return
    const gradient = new SvgGradient()
    gradient.linear = element.name.toLowerCase() === "lineargradient"
    gradient.x1 = parseFloatValue(element.attribute("x1") ?? "0")
    gradient.y1 = parseFloatValue(element.attribute("y1") ?? "0")
    gradient.x2 = parseFloatValue(element.attribute("x2") ?? "1")
    gradient.y2 = parseFloatValue(element.attribute("y2") ?? "0")
    gradient.cx = parseFloatValue(element.attribute("cx") ?? "0")
    gradient.cy = parseFloatValue(element.attribute("cy") ?? "0")
    gradient.r = parseFloatValue(element.attribute("r") ?? "0")
    const units = element.attribute("gradientUnits") ?? "objectBoundingBox"
    gradient.objectBoundingBox = units !== "userSpaceOnUse"
    for (let i = 0; i < element.children.length; i++) {
        const stop = element.children[i]
        if (stop.name.toLowerCase() !== "stop") continue
        const offset = parseFloatValue(stop.attribute("offset") ?? "0") / 100f
        const color = parseStopColor(stop.attribute("stop-color"))
        gradient.stops.push(new SvgGradientStop(clampF(offset, 0f, 1f), color))
    }
    document.gradients.set(id, gradient)
}

function buildClipPath(element: XmlElement, sheet: CssStyleSheet, document: SvgDocument): void {
    const id = element.attribute("id")
    if (id === undefined) return
    const clip = new SvgClipPath()
    for (let i = 0; i < element.children.length; i++) {
        const child = element.children[i]
        const node = buildNode(child, sheet, document, undefined)
        clip.nodes.push(node)
    }
    document.clipPaths.set(id, clip)
}

function parseStopColor(text: string | undefined): Color {
    if (text === undefined) return Color.Black
    return parseSvgColor(text) ?? Color.Black
}

function attrFloat(element: XmlElement, declarations: Map<string, string>, name: string, fallback: float): float {
    const decl = declarations.get(name)
    if (decl !== undefined) return parseFloatValue(decl)
    const attr = element.attribute(name)
    if (attr !== undefined) return parseFloatValue(attr)
    return fallback
}

function resolveTransformOrigin(node: SvgNode, origin: string): void {
    const trimmed = origin.trim()
    if (trimmed === "center" || trimmed === "50% 50%") {
        node.transformOriginCenter = true
        return
    }
    const parts = trimmed.split(" ")
    node.transformOriginX = parseFloatValue(parts[0])
    node.transformOriginY = parts.length > 1 ? parseFloatValue(parts[1]) : parseFloatValue(parts[0])
    node.transformOriginCenter = false
}

function attachAnimations(node: SvgNode, keyframes: CssKeyframes, spec: CssAnimationSpec): void {
    for (let i = 0; i < keyframes.stops.length; i++) {
        const decls = keyframes.stops[i].declarations
        if (decls.has("opacity")) {
            node.animations.push(new PropertyAnimation(SvgAnimProperty.Opacity, keyframes, spec))
            break
        }
    }
    for (let i = 0; i < keyframes.stops.length; i++) {
        const decls = keyframes.stops[i].declarations
        if (decls.has("transform")) {
            node.animations.push(new PropertyAnimation(SvgAnimProperty.Transform, keyframes, spec))
            break
        }
    }
    for (let i = 0; i < keyframes.stops.length; i++) {
        const decls = keyframes.stops[i].declarations
        if (decls.has("stroke-dashoffset")) {
            node.animations.push(new PropertyAnimation(SvgAnimProperty.StrokeDashOffset, keyframes, spec))
            break
        }
    }
    for (let i = 0; i < keyframes.stops.length; i++) {
        const decls = keyframes.stops[i].declarations
        if (decls.has("filter")) {
            node.animations.push(new PropertyAnimation(SvgAnimProperty.Brightness, keyframes, spec))
            break
        }
    }
}

function clipPathIdFrom(text: string): string {
    const open = text.indexOf("(")
    if (open < 0) return ""
    const hash = text.indexOf("#", open)
    if (hash < 0) return ""
    const close = text.indexOf(")", hash)
    return text.substring(hash + 1, close >= 0 ? close : text.length).trim()
}

function parsePreserveAspectRatio(text: string | undefined): SvgPreserveAspectRatio {
    const result = new SvgPreserveAspectRatio()
    if (text === undefined) return result
    const trimmed = text.trim()
    // "none" (stretch to fill) is unsupported — fall back to xMidYMid meet.
    if (trimmed.length === 0 || trimmed === "none") return result
    const tokens = trimmed.split(" ")
    const align = tokens[0]
    if (align.startsWith("xMin")) result.alignX = 0
    else if (align.startsWith("xMax")) result.alignX = 1
    if (align.indexOf("YMin") >= 0) result.alignY = 0
    else if (align.indexOf("YMax") >= 0) result.alignY = 1
    if (tokens.length > 1 && tokens[1] === "slice") result.slice = true
    return result
}

function parseViewBox(text: string | undefined): float[] {
    if (text === undefined) return []
    const values = parseNumberList(text)
    if (values.length >= 4) return [values[0], values[1], values[2], values[3]]
    return []
}

export function parseNumberList(text: string): float[] {
    const result: float[] = []
    let i = 0
    const s = text.trim()
    while (i < s.length) {
        while (i < s.length && (isSpace(s.charCodeAt(i)) || s.charCodeAt(i) === 44)) i++
        const start = i
        while (i < s.length && !isSpace(s.charCodeAt(i)) && s.charCodeAt(i) !== 44) i++
        if (i > start) result.push(parseFloatValue(s.substring(start, i)))
    }
    return result
}

function isSpace(code: number): boolean {
    return code === 32 || code === 9 || code === 10 || code === 13
}
