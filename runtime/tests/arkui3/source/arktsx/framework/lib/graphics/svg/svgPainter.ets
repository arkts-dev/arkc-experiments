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

import {
    Canvas,
    ClipMode,
    ColorFilter,
    FilterTileMode,
    FontSlant,
    FontStyleBase,
    GradientStyle,
    Matrix33,
    Paint,
    PaintMode,
    PaintStrokeCap,
    PaintStrokeJoin,
    Paragraph,
    ParagraphBuilder,
    ParagraphStyle,
    Path,
    PathDirection,
    PathEffect,
    Platform,
    Rectangle,
    RoundedRectangle,
    Shader,
    TextStyle,
} from 'arktsx.graphics'
import { Color } from '../color'
import { FontLoader } from '../fonts'
import { XmlElement, parseXml } from 'arktsx.xml'
import {
    CssStyleSheet,
    PropertyAnimation,
    SvgAnimProperty,
    SvgTransform,
    SvgTransformKind,
    parseCss,
    sampleBrightness,
    sampleDashOffset,
    sampleOpacity,
    sampleTransform,
    clampF,
} from './svgCss'
import { SvgDocument, SvgGradient, SvgNode, SvgNodeKind, buildSvgDocument } from './svgScene'
import { SvgPaintKind } from './svgColor'

/** A minimal axis-aligned bounding box. */
class BBox {
    minx: float = 0
    miny: float = 0
    maxx: float = 0
    maxy: float = 0
}

/** Viewport fit (meet/contain or slice/cover). */
class Fit {
    sx: float = 1
    tx: float = 0
    ty: float = 0
}

/**
 * Renders a parsed animated SVG document. Native `Path`/`Shader`/`Paragraph`
 * objects are owned by the painter and released in {@link close}.
 */
export class AnimatedSvgPainter {
    private readonly document: SvgDocument
    private readonly fillPaint: Paint
    private readonly strokePaint: Paint
    private readonly pathCache: Map<string, Path> = new Map<string, Path>()
    private readonly clipCache: Map<string, Path> = new Map<string, Path>()
    private readonly paragraphCache: Map<string, Paragraph> = new Map<string, Paragraph>()
    private readonly shaderCache: Map<string, Shader> = new Map<string, Shader>()
    private readonly dashCache: Map<string, PathEffect> = new Map<string, PathEffect>()
    private readonly identityMatrix: Matrix33
    private readonly gradientStyle: GradientStyle
    /**
     * Overrides the document's own `preserveAspectRatio` for the root viewBox.
     * The SVG's attribute is the author's intent for a document; a card is not a
     * document — the box is already decided — so whoever placed the picture gets
     * to say how it meets the box. `true` scales so the box is covered and the
     * excess is cropped (the largest dimension fits), `false` letterboxes.
     */
    private readonly slice: boolean | undefined

    constructor(svgText: string, slice: boolean | undefined = undefined) {
        this.fillPaint = Paint.make()
        this.strokePaint = Paint.make()
        this.identityMatrix = Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1)
        this.gradientStyle = new GradientStyle(FilterTileMode.CLAMP, false, this.identityMatrix)
        this.slice = slice

        let element: XmlElement | undefined = undefined
        try {
            element = parseXml(svgText)
        } catch (error) {
            // Malformed SVG — leave the document empty and render nothing.
        }
        if (element !== undefined) {
            const sheet = parseCss(collectCssText(element))
            this.document = buildSvgDocument(element, sheet)
        } else {
            this.document = new SvgDocument()
        }
    }

    get hasAnimation(): boolean {
        return this.document.hasAnimation
    }

    get infinite(): boolean {
        return this.document.infinite
    }

    get maxEnd(): float {
        return this.document.maxEnd
    }

    get intrinsicWidth(): float {
        const doc = this.document
        if (doc.viewBox.length >= 4) return doc.viewBox[2] - doc.viewBox[0]
        return doc.width
    }

    get intrinsicHeight(): float {
        const doc = this.document
        if (doc.viewBox.length >= 4) return doc.viewBox[3] - doc.viewBox[1]
        return doc.height
    }

    draw(canvas: Canvas, rect: RoundedRectangle, elapsed: float): void {
        const doc = this.document
        const root = doc.root
        if (root === undefined) return
        canvas.save()
        canvas.clipRect(rect.left, rect.top, rect.right, rect.bottom, ClipMode.INTERSECT, true, true)
        let vb = doc.viewBox
        if (vb.length < 4 && doc.width > 0 && doc.height > 0) {
            vb = [0f, 0f, doc.width, doc.height]
        }
        const boxW = rect.right - rect.left
        const boxH = rect.bottom - rect.top
        let vw = doc.width
        let vh = doc.height
        if (vb.length >= 4) {
            const slice: boolean = this.slice !== undefined ? this.slice! : doc.preserveAspectRatio.slice
            const fit = fitViewBox(vb, boxW, boxH, doc.preserveAspectRatio.alignX, doc.preserveAspectRatio.alignY, slice)
            canvas.translate(rect.left + fit.tx, rect.top + fit.ty)
            canvas.scale(fit.sx, fit.sx)
            vw = vb[2] - vb[0]
            vh = vb[3] - vb[1]
        } else {
            canvas.translate(rect.left, rect.top)
        }
        this.applyTransforms(canvas, root.transform)
        for (let i = 0; i < root.children.length; i++) {
            this.drawNode(canvas, root.children[i], elapsed, doc, vw, vh)
        }
        canvas.restore()
    }

    private closed: boolean = false

    close(): void {
        if (this.closed) return
        this.closed = true
        this.pathCache.forEach((path: Path) => path.close())
        this.pathCache.clear()
        this.clipCache.forEach((path: Path) => path.close())
        this.clipCache.clear()
        this.paragraphCache.forEach((p: Paragraph) => p.close())
        this.paragraphCache.clear()
        this.shaderCache.forEach((sh: Shader) => sh.close())
        this.shaderCache.clear()
        this.dashCache.forEach((effect: PathEffect) => effect.close())
        this.dashCache.clear()
        this.fillPaint.close()
        this.strokePaint.close()
    }

    // --- node traversal ------------------------------------------------------

    private drawNode(canvas: Canvas, node: SvgNode, elapsed: float, doc: SvgDocument, vw: float, vh: float): void {
        canvas.save()
        this.applyTransforms(canvas, node.transform)

        if (node.kind === SvgNodeKind.Svg) {
            canvas.translate(node.x, node.y)
            if (node.viewBox.length >= 4) {
                const fit = fitViewBox(node.viewBox, node.width, node.height, node.preserveAspectRatio.alignX, node.preserveAspectRatio.alignY, node.preserveAspectRatio.slice)
                canvas.clipRect(0, 0, node.width, node.height, ClipMode.INTERSECT, true, false)
                canvas.translate(fit.tx, fit.ty)
                canvas.scale(fit.sx, fit.sx)
                vw = node.viewBox[2] - node.viewBox[0]
                vh = node.viewBox[3] - node.viewBox[1]
            } else {
                canvas.clipRect(0, 0, node.width, node.height, ClipMode.INTERSECT, true, false)
            }
        }

        if (node.clipPathId.length > 0) {
            const clip = this.clipPath(doc, node.clipPathId)
            if (clip !== undefined) canvas.clipPath(clip, ClipMode.INTERSECT, true, false)
        }

        const animated = this.animatedTransform(node, elapsed)
        if (animated.length > 0) {
            const ox = node.transformOriginCenter ? vw / 2 : node.transformOriginX
            const oy = node.transformOriginCenter ? vh / 2 : node.transformOriginY
            canvas.translate(ox, oy)
            this.applyTransforms(canvas, animated)
            canvas.translate(-ox, -oy)
        }

        this.drawShape(canvas, node, elapsed, doc)

        for (let i = 0; i < node.children.length; i++) {
            this.drawNode(canvas, node.children[i], elapsed, doc, vw, vh)
        }
        canvas.restore()
    }

    private drawShape(canvas: Canvas, node: SvgNode, elapsed: float, doc: SvgDocument): void {
        const kind = node.kind
        if (kind === SvgNodeKind.Group || kind === SvgNodeKind.Svg) return
        if (kind === SvgNodeKind.Text) {
            this.drawText(canvas, node)
            return
        }

        const opacity = this.animatedOpacity(node, elapsed)
        const brightness = this.animatedBrightness(node, elapsed)
        const drawFill = node.fill.kind !== SvgPaintKind.None
        const drawStroke = node.stroke.kind !== SvgPaintKind.None && node.strokeWidth > 0
        if (!drawFill && !drawStroke) return

        let colorFilter: ColorFilter | undefined = undefined
        let dashEffect: PathEffect | undefined = undefined
        let closeDash = false
        try {
            if (brightness !== 1) {
                colorFilter = brightnessColorFilter(brightness)
            }
            if (drawFill) {
                const paint = this.fillPaint
                paint.mode = PaintMode.FILL
                paint.isAntiAlias = true
                paint.colorFilter = colorFilter
                paint.pathEffect = undefined
                if (node.fill.kind === SvgPaintKind.Gradient) {
                    paint.shader = this.gradientShader(doc, node, node.fill.gradientId)
                    paint.color = Color.Black.value
                } else {
                    paint.shader = undefined
                    paint.color = node.fill.color.value
                }
                // `alpha` is a view of the paint's *colour*, not a second channel: every
                // backend writes the whole ARGB from `setColor` (Skia `setColor`, Rosen
                // `BrushSetColor`, Android `Paint.setColor`), so setting it before the
                // colour discards it and the fill paints opaque whatever the SVG says.
                paint.alpha = clampF(opacity * node.fillOpacity, 0, 1)
                this.drawGeometry(canvas, node, paint, false)
            }
            if (drawStroke) {
                const paint = this.strokePaint
                paint.mode = PaintMode.STROKE
                paint.isAntiAlias = true
                paint.colorFilter = colorFilter
                paint.strokeWidth = node.strokeWidth
                paint.strokeCap = capFor(node.strokeLineCap)
                paint.strokeJoin = joinFor(node.strokeLineJoin)
                if (node.stroke.kind === SvgPaintKind.Gradient) {
                    paint.shader = this.gradientShader(doc, node, node.stroke.gradientId)
                    paint.color = Color.Black.value
                } else {
                    paint.shader = undefined
                    paint.color = node.stroke.color.value
                }
                // After the colour, for the same reason as the fill above.
                paint.alpha = clampF(opacity, 0, 1)
                if (node.strokeDashArray.length > 0) {
                    const offset = this.animatedDashOffset(node, elapsed)
                    dashEffect = this.dashEffect(node, offset)
                    // A static dash effect is cached and owned by the painter
                    // (closed in close()); only a freshly-built animated effect
                    // is disposed per-frame here.
                    closeDash = this.hasStrokeDashAnimation(node)
                    paint.pathEffect = dashEffect
                } else {
                    paint.pathEffect = undefined
                }
                this.drawGeometry(canvas, node, paint, true)
            }
        } finally {
            if (colorFilter !== undefined) colorFilter.close()
            if (closeDash && dashEffect !== undefined) dashEffect.close()
            this.fillPaint.shader = undefined
            this.fillPaint.colorFilter = undefined
            this.fillPaint.pathEffect = undefined
            this.strokePaint.shader = undefined
            this.strokePaint.colorFilter = undefined
            this.strokePaint.pathEffect = undefined
        }
    }

    private drawGeometry(canvas: Canvas, node: SvgNode, paint: Paint, _isStroke: boolean): void {
        const kind = node.kind
        if (kind === SvgNodeKind.Rect) {
            const r = node.rx > 0 ? node.rx : node.ry
            if (r > 0) {
                canvas.drawRRect(RoundedRectangle.makeXYWH(node.x, node.y, node.width, node.height, [r]), paint)
            } else {
                canvas.drawRect(node.x, node.y, node.x + node.width, node.y + node.height, paint)
            }
        } else if (kind === SvgNodeKind.Circle) {
            canvas.drawCircle(node.cx, node.cy, node.r, paint)
        } else if (kind === SvgNodeKind.Ellipse) {
            canvas.drawOval(node.cx - node.rx, node.cy - node.ry, node.cx + node.rx, node.cy + node.ry, paint)
        } else if (kind === SvgNodeKind.Line) {
            canvas.drawLine(node.x1, node.y1, node.x2, node.y2, paint)
        } else if (kind === SvgNodeKind.Polyline || kind === SvgNodeKind.Polygon || kind === SvgNodeKind.Path) {
            const path = this.pathFor(node)
            if (path !== undefined) canvas.drawPath(path, paint)
        }
    }

    private drawText(canvas: Canvas, node: SvgNode): void {
        const paragraph = this.paragraphFor(node)
        const w = paragraph.longestLine
        const h = paragraph.height
        let px = node.x
        if (node.textAnchor === "middle") px = node.x - w / 2
        else if (node.textAnchor === "end") px = node.x - w
        let py = node.y
        if (node.dominantBaseline === "central") py = node.y - h / 2
        paragraph.paint(canvas, px, py)
    }

    // --- property sampling ----------------------------------------------------

    private animatedOpacity(node: SvgNode, elapsed: float): float {
        for (let i = 0; i < node.animations.length; i++) {
            const anim = node.animations[i]
            if (anim.property === SvgAnimProperty.Opacity) return sampleOpacity(anim, elapsed, node.opacity)
        }
        return node.opacity
    }

    private animatedTransform(node: SvgNode, elapsed: float): SvgTransform[] {
        for (let i = 0; i < node.animations.length; i++) {
            const anim = node.animations[i]
            if (anim.property === SvgAnimProperty.Transform) return sampleTransform(anim, elapsed, [])
        }
        return []
    }

    private animatedDashOffset(node: SvgNode, elapsed: float): float {
        for (let i = 0; i < node.animations.length; i++) {
            const anim = node.animations[i]
            if (anim.property === SvgAnimProperty.StrokeDashOffset) return sampleDashOffset(anim, elapsed, node.strokeDashOffset)
        }
        return node.strokeDashOffset
    }

    private animatedBrightness(node: SvgNode, elapsed: float): float {
        for (let i = 0; i < node.animations.length; i++) {
            const anim = node.animations[i]
            if (anim.property === SvgAnimProperty.Brightness) return sampleBrightness(anim, elapsed, 1)
        }
        return 1
    }

    private applyTransforms(canvas: Canvas, transforms: SvgTransform[]): void {
        for (let i = 0; i < transforms.length; i++) {
            const t = transforms[i]
            if (t.kind === SvgTransformKind.Translate) {
                canvas.translate(t.e, t.f)
            } else if (t.kind === SvgTransformKind.Scale) {
                canvas.scale(t.a, t.d)
            } else if (t.kind === SvgTransformKind.Rotate) {
                canvas.rotate(t.a)
            } else {
                canvas.concat(Matrix33.create(t.a, t.c, t.e, t.b, t.d, t.f, 0, 0, 1))
            }
        }
    }

    // --- native resource factories --------------------------------------------

    private pathFor(node: SvgNode): Path | undefined {
        if (node.kind === SvgNodeKind.Path) {
            if (node.d.length === 0) return undefined
            const cached = this.pathCache.get(node.d)
            if (cached !== undefined) return cached
            const path = Path.makeFromSVGString(node.d)
            if (path === undefined) return undefined
            this.pathCache.set(node.d, path)
            return path
        }
        if (node.kind === SvgNodeKind.Polyline || node.kind === SvgNodeKind.Polygon) {
            if (node.points.length < 2) return undefined
            const key = polyKey(node)
            const cached = this.pathCache.get(key)
            if (cached !== undefined) return cached
            const path = Path.make()
            path.moveTo(node.points[0], node.points[1])
            let i = 2
            while (i + 1 < node.points.length) {
                path.lineTo(node.points[i], node.points[i + 1])
                i += 2
            }
            if (node.kind === SvgNodeKind.Polygon) path.closePath()
            this.pathCache.set(key, path)
            return path
        }
        return undefined
    }

    private clipPath(doc: SvgDocument, id: string): Path | undefined {
        const cached = this.clipCache.get(id)
        if (cached !== undefined) return cached
        const clip = doc.clipPaths.get(id)
        if (clip === undefined) return undefined
        const combined = Path.make()
        for (let i = 0; i < clip.nodes.length; i++) {
            const node = clip.nodes[i]
            if (node.kind === SvgNodeKind.Rect) {
                const r = node.rx > 0 ? node.rx : node.ry
                if (r > 0) {
                    combined.addRRect(RoundedRectangle.makeXYWH(node.x, node.y, node.width, node.height, [r]), PathDirection.CLOCKWISE, 0)
                } else {
                    combined.addRect(Rectangle.makeLTRB(node.x, node.y, node.x + node.width, node.y + node.height), PathDirection.CLOCKWISE, 0)
                }
            } else if (node.kind === SvgNodeKind.Circle) {
                combined.addCircle(node.cx, node.cy, node.r, PathDirection.CLOCKWISE)
            } else if (node.kind === SvgNodeKind.Path && node.d.length > 0) {
                const sub = Path.makeFromSVGString(node.d)
                if (sub !== undefined) {
                    combined.addPath(sub, true)
                    sub.close()
                }
            }
        }
        this.clipCache.set(id, combined)
        return combined
    }

    private gradientShader(doc: SvgDocument, node: SvgNode, id: string): Shader | undefined {
        const gradient = doc.gradients.get(id)
        if (gradient === undefined) return undefined
        const count = gradient.stops.length
        // Skia's gradient factories return null (→ throw) for fewer than 2 stops.
        if (count < 2) return undefined

        let x0 = gradient.x1
        let y0 = gradient.y1
        let x1 = gradient.x2
        let y1 = gradient.y2
        let cx = gradient.cx
        let cy = gradient.cy
        if (gradient.objectBoundingBox) {
            const box = nodeBBox(node)
            const w = box.maxx - box.minx
            const h = box.maxy - box.miny
            if (gradient.linear) {
                x0 = box.minx + gradient.x1 * w
                y0 = box.miny + gradient.y1 * h
                x1 = box.minx + gradient.x2 * w
                y1 = box.miny + gradient.y2 * h
            } else {
                cx = box.minx + gradient.cx * w
                cy = box.miny + gradient.cy * h
            }
        }
        // Guard the factory inputs Skia rejects (non-finite endpoints, negative radius).
        const key = gradient.linear
            ? `L|${id}|${x0}|${y0}|${x1}|${y1}`
            : `R|${id}|${cx}|${cy}|${gradient.r}`
        if (gradient.linear && (!isFinite(x0) || !isFinite(y0) || !isFinite(x1) || !isFinite(y1))) return undefined
        if (!gradient.linear && (gradient.r < 0 || !isFinite(cx) || !isFinite(cy) || !isFinite(gradient.r))) return undefined
        const cached = this.shaderCache.get(key)
        if (cached !== undefined) return cached

        const colors = new Int32Array(count)
        const positions = new Float32Array(count)
        for (let i = 0; i < count; i++) {
            colors[i] = gradient.stops[i].color.value
            positions[i] = gradient.stops[i].offset
        }
        const shader = gradient.linear
            ? Shader.makeLinearGradient(x0, y0, x1, y1, colors.buffer, positions.buffer, this.gradientStyle)
            : Shader.makeRadialGradient(cx, cy, gradient.r, colors.buffer, positions.buffer, this.gradientStyle)
        this.shaderCache.set(key, shader)
        return shader
    }

    private dashEffect(node: SvgNode, offset: float): PathEffect | undefined {
        // An animated stroke-dashoffset changes the phase every frame; only
        // cache the effect when the offset is static.
        if (this.hasStrokeDashAnimation(node)) return makeDashEffect(node.strokeDashArray, offset)
        const key = `${dashKey(node.strokeDashArray)}|${offset}`
        const cached = this.dashCache.get(key)
        if (cached !== undefined) return cached
        const effect = makeDashEffect(node.strokeDashArray, offset)
        if (effect !== undefined) this.dashCache.set(key, effect)
        return effect
    }

    private hasStrokeDashAnimation(node: SvgNode): boolean {
        for (let i = 0; i < node.animations.length; i++) {
            if (node.animations[i].property === SvgAnimProperty.StrokeDashOffset) return true
        }
        return false
    }

    private paragraphFor(node: SvgNode): Paragraph {
        const key = `${node.text}|${node.fontSize}|${node.fontWeight}|${node.fill.color.value}|${node.textAnchor}`
        const cached = this.paragraphCache.get(key)
        if (cached !== undefined) return cached
        const style = TextStyle.make()
        style.setFontSize(node.fontSize)
        style.setFontFamilies(Platform.defaultFontFamilies)
        style.setColor(node.fill.color.value)
        if (node.fontWeight >= 600) {
            style.setFontStyle(FontStyleBase.create(node.fontWeight.toInt(), 5, FontSlant.UPRIGHT))
        }
        const paragraphStyle = ParagraphStyle.make()
        const builder = ParagraphBuilder.make(paragraphStyle, FontLoader.fontCollection)
        const paragraph = builder.pushStyle(style).addText(node.text).popStyle().build()
        builder.close()
        style.close()
        paragraphStyle.close()
        paragraph.layout(Infinity.toFloat())
        this.paragraphCache.set(key, paragraph)
        return paragraph
    }
}

// --- free functions ------------------------------------------------------------

function collectCssText(root: XmlElement): string {
    let result = ""
    const styles = root.descendants("style")
    for (let i = 0; i < styles.length; i++) {
        result = result + styles[i].textContent()
    }
    return result
}

function fitViewBox(viewBox: float[], w: float, h: float, alignX: float, alignY: float, slice: boolean): Fit {
    const fit = new Fit()
    const vbW = viewBox[2] - viewBox[0]
    const vbH = viewBox[3] - viewBox[1]
    if (vbW <= 0 || vbH <= 0 || w <= 0 || h <= 0) return fit
    const scale = slice ? Math.max(w / vbW, h / vbH) : Math.min(w / vbW, h / vbH)
    fit.sx = scale.toFloat()
    fit.tx = ((w - vbW * scale) * alignX - viewBox[0] * scale).toFloat()
    fit.ty = ((h - vbH * scale) * alignY - viewBox[1] * scale).toFloat()
    return fit
}

function nodeBBox(node: SvgNode): BBox {
    const box = new BBox()
    if (node.kind === SvgNodeKind.Rect) {
        box.minx = node.x
        box.miny = node.y
        box.maxx = node.x + node.width
        box.maxy = node.y + node.height
    } else if (node.kind === SvgNodeKind.Circle) {
        box.minx = node.cx - node.r
        box.miny = node.cy - node.r
        box.maxx = node.cx + node.r
        box.maxy = node.cy + node.r
    } else if (node.kind === SvgNodeKind.Ellipse) {
        box.minx = node.cx - node.rx
        box.miny = node.cy - node.ry
        box.maxx = node.cx + node.rx
        box.maxy = node.cy + node.ry
    }
    return box
}

function dashKey(intervals: float[]): string {
    let key = ""
    for (let i = 0; i < intervals.length; i++) {
        key = `${key},${intervals[i]}`
    }
    return key
}

function polyKey(node: SvgNode): string {
    let key = node.kind === SvgNodeKind.Polygon ? "P" : "L"
    for (let i = 0; i < node.points.length; i++) {
        key = `${key},${node.points[i]}`
    }
    return key
}

function capFor(value: string): PaintStrokeCap {
    if (value === "round") return PaintStrokeCap.ROUND
    if (value === "square") return PaintStrokeCap.SQUARE
    return PaintStrokeCap.BUTT
}

function joinFor(value: string): PaintStrokeJoin {
    if (value === "round") return PaintStrokeJoin.ROUND
    if (value === "bevel") return PaintStrokeJoin.BEVEL
    return PaintStrokeJoin.MITER
}

function makeDashEffect(intervals: float[], dashOffset: float): PathEffect | undefined {
    // SVG repeats an odd-length dash list to make it even, and a single value
    // means "dash == gap". Skia's SkDashPathEffect::Make returns null (which the
    // Finalizable wrapper turns into a hard throw) for fewer than 2 intervals,
    // an odd count, or a non-positive sum — so build a valid list, or bail out.
    const values: float[] = []
    for (let i = 0; i < intervals.length; i++) {
        if (intervals[i] > 0) values.push(intervals[i])
    }
    if (values.length === 0) return undefined
    if (values.length === 1) {
        values.push(values[0])
    } else if (values.length % 2 === 1) {
        const n = values.length
        for (let i = 0; i < n; i++) values.push(values[i])
    }
    const array = new ValueArray<float>(values.length)
    for (let i = 0; i < values.length; i++) {
        array[i] = values[i]
    }
    // Skia's dash phase is the opposite sign of SVG stroke-dashoffset.
    return PathEffect.makeDash(array, values.length, -dashOffset)
}

function brightnessColorFilter(brightness: float): ColorFilter {
    let v = Math.round((brightness * 255).toDouble()).toInt()
    if (v < 0) v = 0
    if (v > 255) v = 255
    const mul = ((255 << 24) | (v << 16) | (v << 8) | v).toInt()
    return ColorFilter.makeLighting(mul, 0)
}
