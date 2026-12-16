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

import { ControlledScope, RuntimeProfiler } from "arkui.incremental.runtime"
import { Finalizable } from "@koalaui/interop"
import {
    Canvas,
    ClipMode,
    FilterBlurMode,
    Image,
    MaskFilter,
    Mat33,
    Matrix33,
    Paint,
    PaintMode,
    PaintStrokeCap,
    Path,
    PathEffect,
    PathDirection,
    Graphics,
    Picture,
    PictureRecorder,
    Point3,
    Recorder,
    RecorderType,
    Rectangle,
    Rect,
    RoundedRectangle,
    SaveLayerFlagsSet,
    ShadowUtils,
    PathFillMode,
} from "arktsx.graphics"
import {
    ComponentNode
} from "../components/component"
import { ComponentType } from "../components/types"
import {
    RoundedCorners,
    ValueType
} from "../graphics/corners"
import { Color } from "../graphics/color"
import { Shadow, ShadowType } from "../graphics/shadow"
import { Gradient } from "../graphics/gradient"
import { Stroke, StrokeStyle, StrokePosition, StrokeOptions } from "../graphics/stroke"
import { uiInspectorEnabled } from "../utils/uiInspector"

export enum DrawModifiers {
    Shape,
    Shadow,
    Stroke,
    Gradient,
    Text,
}

export interface Drawer {
    // @SuppressWarnings("optional-interface-property")
    resource?: Finalizable
    // @SuppressWarnings("optional-interface-property")
    canvas?: Canvas
    // @SuppressWarnings("optional-interface-property")
    scope?: ControlledScope
    preDraw(canvas: Canvas, node: ComponentNode): void
    draw(canvas: Canvas, node: ComponentNode): void
    postDraw(canvas: Canvas, node: ComponentNode): void
    updateRect(node: ComponentNode, global?: boolean): RoundedRectangle
    clean(): void
}

export class EmptyDrawerImpl implements Drawer {
    canvas: Canvas | undefined;
    preDraw(canvas: Canvas, node: ComponentNode): void {}
    postDraw(canvas: Canvas, node: ComponentNode): void {}
    scope: ControlledScope | undefined;
    private rect: RoundedRectangle = RoundedRectangle.makeLTRB(0, 0, 0, 0)
    draw(canvas: Canvas, node: ComponentNode): void {}
    updateRect(node: ComponentNode, global: boolean = false): RoundedRectangle { return this.rect }
    clean(): void {}
}

export const EmptyDrawer: EmptyDrawerImpl = new EmptyDrawerImpl()

export class ComponentDrawer implements Drawer {
    scope: ControlledScope | undefined = undefined
    recorder: Recorder
    resource?: Finalizable
    shapePaint?: Paint
    commonPaint?: Paint
    shadowPath?: Path
    border?: StrokeBorder
    rect?: RoundedRectangle
    canvas: Canvas | undefined
    constructor(type?: RecorderType) {
        if (type == undefined) {
            this.recorder = Recorder.defaultRecorder
        } else {
            this.recorder = this.switchRecorder(type)
        }
    }

    preDraw(canvas: Canvas, node: ComponentNode): void {}
    postDraw(canvas: Canvas, node: ComponentNode): void {}

    switchRecorder(type: RecorderType): Recorder {
        switch (type) {
            case RecorderType.Vector: {
                this.recorder = Recorder.vector
                break
            }
            case RecorderType.InnerRaster: {
                this.recorder = Recorder.innerRaster
                break
            }
            case RecorderType.SeparateRaster: {
                this.recorder = Recorder.separateRaster
                break
            }
        }
        return this.recorder
    }

    begin(canvas?: Canvas): Canvas {
        return this.recorder.begin(this.rect!.toRect(), canvas)
    }

    end(): void {
        this.resource = this.recorder.end(this.rect!.toRect())
    }

    draw(canvas: Canvas, node: ComponentNode): void {
        if (node.dirty || uiInspectorEnabled()) {
            // Re-record picture only for actual appearance/geometry changes.
            // Scroll-only dirty (ScrollDirty) repositions via globalX/globalY
            // in recorder.draw() below — no re-recording needed.
            if (node.fxDirty || node.hasGeometrySizeChange || uiInspectorEnabled()) {
                this.updateRect(node)
                this.drawComponent(this.begin(canvas), node)
                this.clean()
                this.end()
                RuntimeProfiler.instance?.realDraw()
            } else {
                RuntimeProfiler.instance?.cachedDraw()
            }
            node.markClean()
        } else {
            RuntimeProfiler.instance?.cachedDraw()
        }

        this.recorder.draw(
            canvas,
            this.makePainter(node),
            this.resource,
            ((node.parentComponent?.globalX ?? 0) + node.localX).toFloat(),
            ((node.parentComponent?.globalY ?? 0) + node.localY).toFloat()
        )
        if (uiInspectorEnabled()) {
            DrawOperator.bounds(canvas, this, Rectangle.makeXYWH(
                node.globalX, node.globalY, node.boxWidth, node.boxHeight
            ))
        }
    }

    protected drawComponent(canvas: Canvas, node: ComponentNode): void {
        if (node.style.visible) {
            try {
                this.scope?.enter()
                if (node.style.color.alpha != 0) {
                    if (node.style.shadow !== undefined && node.style.shadow!.type != ShadowType.Inner) {
                        DrawOperator.shadow(canvas, this, node.style.shadow)
                    }
                    DrawOperator.shape(canvas, this, node.style.color, node.style.gradient)
                    if (node.style.shadow?.type == ShadowType.Inner) {
                        DrawOperator.shadow(canvas, this, node.style.shadow)
                    }
                }
                DrawOperator.stroke(canvas, this, node.style.stroke)
            } finally {
                this.scope?.leave()
            }
        }
    }
    protected makePainter(node: ComponentNode): Paint | undefined {
        return undefined
    }

    updateRect(node: ComponentNode, global: boolean = false): RoundedRectangle {
        let corners = node.style.corners
        let startTop = corners.startTop
        let startBottom = corners.startBottom
        let endTop = corners.endTop
        let endBottom = corners.endBottom

        // @SuppressWarnings("non-exhaustive-switch")
        switch (corners.type) {
            case ValueType.Pct:
                let sizePerPct = Math.min(node.boxWidth, node.boxHeight) / 100
                startTop *= sizePerPct
                startBottom *= sizePerPct
                endTop *= sizePerPct
                endBottom *= sizePerPct
                break
        }

        if (!this.rect
            || node.boxWidth != this.rect!.width
            || node.boxHeight != this.rect!.height
            || startTop != this.rect!.radii0
            || endTop != this.rect!.radii1
            || endBottom != this.rect!.radii2
            || startBottom != this.rect!.radii3
        ) {
            this.rect = RoundedRectangle.makeWH(node.boxWidth.toFloat(), node.boxHeight.toFloat(), [
                startTop.toFloat(),
                endTop.toFloat(),
                endBottom.toFloat(),
                startBottom.toFloat(),
            ])
        }

        if (global) {
            let global: RoundedRectangle = this.rect!
            // Compose the ancestors' scale into the rect. `boxWidth/boxHeight` are
            // the node's own (unscaled) box, while `globalX/globalY` are already in
            // window space — so a node under a scale transform (design-space
            // scaling, a zoomed surface) occupies more than its box size on screen.
            // Returning the bare box size here under-reports it to every caller:
            // the glass filter clips and layer-allocates to it, and visible-area
            // tracking publishes it as the node's visible extent.
            let left = node.globalX.toDouble()
            let top = node.globalY.toDouble()
            let right = left + global.width.toDouble()
            let bottom = top + global.height.toDouble()
            let current: ComponentNode | undefined = node
            while (current !== undefined) {
                const matrix = current.transform()?.matrix33
                if (matrix !== undefined) {
                    const sx = matrix.a11
                    const sy = matrix.a22
                    const cx = current.globalX.toDouble() + current.boxWidth.toDouble() / 2
                    const cy = current.globalY.toDouble() + current.boxHeight.toDouble() / 2
                    left = cx + (left - cx) * sx
                    top = cy + (top - cy) * sy
                    right = cx + (right - cx) * sx
                    bottom = cy + (bottom - cy) * sy
                }
                current = current.parentComponent
            }
            global = RoundedRectangle.makeXYWH(
                left.toFloat(),
                top.toFloat(),
                (right - left).toFloat(),
                (bottom - top).toFloat(),
                global.radii
            )
            return global
        }

        return this.rect!
    }

    clean(): void {
        const resource = this.resource
        if (resource?.managed === true) {
            resource?.close();
        } else if (resource instanceof Picture) {
            // An unmanaged Picture (the SeparateRaster/InnerRaster recordings) owns
            // the only reference to its recorded ops, and `release()` merely
            // abandons the pointer without freeing it — so a node that re-records
            // every frame (fx or geometry dirty: animated text, a shader surface)
            // dropped one whole picture per frame into Skia-side memory that the
            // ArkTS heap never accounted for. Replay takes its own reference
            // (whose recorded parent holds it), so returning ours here is safe.
            Graphics.unrefPicture(resource)
        } else {
            resource?.release();
        }
        this.resource = undefined
    }
}
export class DrawOperator {

    static stroke(canvas: Canvas, resources: ComponentDrawer, stroke?: Stroke): void {
        const rect = resources.rect!
        if (stroke) {
            if (resources.border == undefined) resources.border = new StrokeBorder()
            resources.border!.draw(canvas, stroke, rect)
        }
    }

    static shape(canvas: Canvas, resources: ComponentDrawer, color: Color, gradient?: Gradient): void {
        if (color.alpha == 0 && gradient == undefined) {
            return
        }
        if (resources.shapePaint == undefined) {
            resources.shapePaint = Paint.make()
        }
        resources.shapePaint!.reset()
        resources.shapePaint!.isAntiAlias = true
        // The solid fill goes down first, then the gradient layers over it. A
        // gradient *replaces* the paint colour (`applyToPaint` sets the shader),
        // so a transparent-centre gradient over a surface would otherwise erase
        // the surface and show whatever is behind the shape. Two passes keep the
        // surface and let a translucent gradient tint it instead.
        if (color.alpha != 0 && !(gradient?.isOpaque() ?? false)) {
            resources.shapePaint!.color = color.value
            canvas.drawRRect(resources.rect!, resources.shapePaint!)
        }
        if (gradient != undefined) {
            gradient.applyToPaint(resources.shapePaint!, resources.rect!.toRect())
            canvas.drawRRect(resources.rect!, resources.shapePaint!)
        }
    }

    static shadow(canvas: Canvas, resources: ComponentDrawer, shadow?: Shadow): void {
        if (shadow) {
            switch (shadow.type) {
                case ShadowType.Blur: {
                    DrawOperator.shadowBlur(canvas, resources, shadow)
                    break
                }
                case ShadowType.Light: {
                    DrawOperator.shadowLight(canvas, resources, shadow)
                    break
                }
                case ShadowType.Inner: {
                    DrawOperator.shadowInner(canvas, resources, shadow)
                    break
                }
            }
        }
    }

    private static shadowLight(canvas: Canvas, resources: ComponentDrawer, shadow: Shadow) {
        const rect = resources.rect!
        const ambientAlpha = shadow.ambientAlpha * shadow.color.alpha
        const ambientColor = shadow.color.withAlpha(ambientAlpha.toInt()).value
        const spotAlpha = 0.2 * shadow.color.alpha
        const spotColor = shadow.color.withAlpha(spotAlpha.toInt()).value
        if (!resources.shadowPath) {
            resources.shadowPath = Path.make()
        } else {
            resources.shadowPath!.rewind()
        }
        resources.shadowPath!.addRRect(rect, PathDirection.CLOCKWISE, 0)

        canvas.save()
        if (shadow.clip) {
            canvas.clipRRect(rect, ClipMode.DIFFERENCE, true)
        }
        const density = canvas.xscale
        ShadowUtils.drawShadow(
            canvas,
            resources.shadowPath!,
            new Point3(0f, 0f, shadow.elevation.toFloat()),
            new Point3(
                (rect.width / 2),
                -200,
                600
            ),
            800f * density,
            ambientColor,
            spotColor,
            false,
            false
        )
        canvas.restore()

        DrawOperator.drawShadowChildren(canvas, resources, shadow)
    }

    private static shadowBlur(canvas: Canvas, resources: ComponentDrawer, shadow: Shadow) {
        let rect = resources.rect!
        const paint = Paint.make()
        paint.color = shadow.color.value
        paint.maskFilter = MaskFilter.makeBlur(FilterBlurMode.NORMAL, shadow.radius.toFloat(), true)

        canvas.save()
        if (shadow.clip) {
            canvas.clipRRect(rect, ClipMode.DIFFERENCE, true)
        }
        // @SuppressWarnings("implicit-truthiness")
        if (shadow.shadowGradient) {
            shadow.shadowGradient!.applyToPaint(paint, rect.toRect())
        }
        const shadowRect = rect.inflate(shadow.spread.toFloat()).offsetXY(shadow.offset.x, shadow.offset.y)
            .withRadii(rect.radii)
        canvas.drawRRect(shadowRect, paint)
        canvas.restore()

        DrawOperator.drawShadowChildren(canvas, resources, shadow)
    }

    private static shadowInner(canvas: Canvas, resources: ComponentDrawer, shadow?: Shadow) {
        if (shadow?.type === ShadowType.Inner) {
            let rect = resources.rect!
            const paint = Paint.make()
            paint.color = shadow!.color.value
            paint.maskFilter = MaskFilter.makeBlur(FilterBlurMode.NORMAL, shadow.radius.toFloat(), true)

            canvas.save()
            canvas.clipRRect(rect, ClipMode.INTERSECT, true)
            // @SuppressWarnings("implicit-truthiness")
            if (shadow.shadowGradient) {
                shadow.shadowGradient!.applyToPaint(paint, rect.toRect())
            }

            const shadowRect = rect.inflate(shadow.spread.toFloat()).offsetXY(shadow.offset.x, shadow.offset.y)
                .withRadii(rect.radii)

            const extra = -Math.max(rect.width, rect.height).toFloat()
            const outerRect: RoundedRectangle = RoundedRectangle.cloneWithInsets(shadowRect, extra, extra, extra, extra)
            canvas.drawDRRect(outerRect, shadowRect, paint)
            canvas.restore()

            DrawOperator.drawShadowChildren(canvas, resources, shadow)
        }
    }

    private static drawShadowChildren(canvas: Canvas, resources: ComponentDrawer, parentShadow: Shadow) {
        let child = parentShadow.childShadow
        while (child !== undefined) {
            DrawOperator.shadow(canvas, resources, child)
            child = child.childShadow
        }
    }

    static bounds(canvas: Canvas, resources: ComponentDrawer, rect?: Rectangle, color?: Color): void {
        let strokePaint = Paint.make()
        strokePaint.isAntiAlias = true
        strokePaint.mode = PaintMode.STROKE
        strokePaint.color = color?.value ?? Color.rgb(255, 36, 0).value
        strokePaint.strokeWidth = 1
        let indent = 0.5
        const area = rect ?? resources.rect!
        canvas.drawRect(
            // @SuppressWarnings("union-property")
            (area.left + indent).toFloat(),
            // @SuppressWarnings("union-property")
            (area.top + indent).toFloat(),
            // @SuppressWarnings("union-property")
            (area.left + area.width - indent).toFloat(),
            // @SuppressWarnings("union-property")
            (area.top + area.height - indent).toFloat(),
            strokePaint
        )
    }
}
export class StrokeBorder {
    private cachedPaint?: Paint
    // recalculate `cachedPath` if `rect` or `stroke.width` or `stroke.position` are changed
    private cachedPath?: Path
    private strokePath?: StrokeOptions
    private rect?: RoundedRectangle
    // recalculate `cachedPathEffect` if `stroke.width` or `stroke.style` are is changed
    private cachedPathEffect?: PathEffect
    private strokePathEffect?: StrokeOptions

    draw(canvas: Canvas, strokeBuilder: Stroke, rect: RoundedRectangle): void {
        let stroke = strokeBuilder.build()
        if (stroke.style === StrokeStyle.Solid) {
            this.drawSolidColor(canvas, stroke, rect)
        } else {
            this.drawWithPath(canvas, stroke, rect)
        }
    }

    private drawSolidColor(canvas: Canvas, stroke: StrokeOptions, rect: RoundedRectangle) {
        if (stroke.color.alpha == 0) return
        if (stroke.start < 0.01 && stroke.end < 0.01 && stroke.top < 0.01 && stroke.bottom < 0.01) return

        let outerRect: RoundedRectangle = RoundedRectangle.makeEmpty()
        let innerRect: RoundedRectangle = RoundedRectangle.makeEmpty()
        const shift = stroke.shift.toFloat()
        switch (stroke.position) {
        case StrokePosition.Inside:
            // @SuppressWarnings("implicit-truthiness")
            outerRect = shift ? RoundedRectangle.cloneWithInsets(rect, -shift, -shift, -shift, -shift) : rect
            innerRect = RoundedRectangle.cloneWithInsets(rect,
                (stroke.start - shift).toFloat(),
                (stroke.top - shift).toFloat(),
                (stroke.end - shift).toFloat(),
                (stroke.bottom - shift).toFloat()
            )
            break

        case StrokePosition.Outside:
            // @SuppressWarnings("implicit-truthiness")
            innerRect = shift ? RoundedRectangle.cloneWithInsets(rect, -shift, -shift, -shift, -shift) : rect
            outerRect = RoundedRectangle.cloneWithInsets(rect,
                (-stroke.start - shift).toFloat(),
                (-stroke.top - shift).toFloat(),
                (-stroke.end - shift).toFloat(),
                (-stroke.bottom - shift).toFloat()
            )
            break

        case StrokePosition.Default:
            innerRect = RoundedRectangle.cloneWithInsets(rect,
                (stroke.start / 2 -shift).toFloat(),
                (stroke.top / 2 -shift).toFloat(),
                (stroke.end / 2 -shift).toFloat(),
                (stroke.bottom / 2 -shift).toFloat()
            )
            outerRect = RoundedRectangle.cloneWithInsets(rect,
                (-stroke.start / 2 -shift).toFloat(),
                (-stroke.top / 2 -shift).toFloat(),
                (-stroke.end / 2 -shift).toFloat(),
                (-stroke.bottom / 2 -shift).toFloat()
            )
            break
        }

        if (this.cachedPaint) {
            this.cachedPaint!.reset()
        } else {
            this.cachedPaint = Paint.make()
        }
        this.cachedPaint!.mode = PaintMode.FILL
        this.cachedPaint!.isAntiAlias = true
        // @SuppressWarnings("implicit-truthiness")
        if (stroke.gradient) {
            stroke.gradient!.applyToPaint(this.cachedPaint!, rect.toRect())
        }
        this.cachedPaint!.color = stroke.color.value
        canvas.drawDRRect(outerRect, innerRect, this.cachedPaint!)
    }

    private drawWithPath(canvas: Canvas, stroke: StrokeOptions, rect: RoundedRectangle) {
        // TODO support different sizes
        const width = stroke.start.toFloat()
        const paint = this.getPaint(stroke, width)
        if (!paint) return
        const path = this.getPath(rect, stroke, width)
        if (!path) return

        // clipping is needed to be consistent with rounded background
        const clipRect = this.getClipRect(rect, stroke, width)
        if (clipRect) {
            canvas.save()
            canvas.clipRRect(clipRect, ClipMode.INTERSECT, true)
        }
        // @SuppressWarnings("implicit-truthiness")
        if (stroke.gradient) {
            stroke.gradient!.applyToPaint(paint, rect.toRect())
        }
        canvas.drawPath(path, paint)
        if (clipRect) {
            canvas.restore()
        }

    }

    private getPaint(stroke: StrokeOptions, width: float): Paint | undefined {
        // @SuppressWarnings("implicit-truthiness")
        if (width > 0 && stroke.color.alpha) {
            if (this.cachedPaint) {
                this.cachedPaint!.reset()
            } else {
                this.cachedPaint = Paint.make()
            }
            this.cachedPaint!.isAntiAlias = true
            this.cachedPaint!.mode = PaintMode.STROKE
            this.cachedPaint!.color = stroke.color.value
            this.cachedPaint!.strokeWidth = stroke.position != StrokePosition.Default
                ? (width + 0.1).toFloat()
                : width

            this.cachedPaint!.pathEffect = this.getPathEffect(stroke, width)
            if (stroke.style == StrokeStyle.Dotted) {
                this.cachedPaint!.strokeCap = PaintStrokeCap.ROUND
            }
            return this.cachedPaint
        }
        return undefined
    }

    private getClipRect(rect: RoundedRectangle, stroke: StrokeOptions, width: float): RoundedRectangle | undefined {
        if (stroke.position === StrokePosition.Inside) {
            for (const radius of rect.radii) {
                if (width > radius && radius > 0.01) return rect
            }
        }
        return undefined
    }

    private getPath(rect: RoundedRectangle, stroke: StrokeOptions, width: float): Path | undefined {
        if (this.strokePath !== undefined && this.strokePath!.position == stroke.position && this.strokePath!.start == width && this.rect?.equals(rect) === true) return this.cachedPath
        this.rect = rect
        this.strokePath = stroke
        // @SuppressWarnings("non-exhaustive-switch")
        switch (stroke.position) {
            case StrokePosition.Inside:
                rect = indentRRect(rect, -width / 2)
                break
            case StrokePosition.Outside:
                rect = indentRRect(rect, width / 2)
                break
        }
        if (this.cachedPath) {
            this.cachedPath!.reset()
        } else {
            this.cachedPath = Path.make()
        }
        this.cachedPath!.addRRect(rect, PathDirection.CLOCKWISE, 0)
        return this.cachedPath
    }

    private getPathEffect(stroke: StrokeOptions, width: float): PathEffect | undefined {
        if (this.strokePathEffect !== undefined && this.strokePathEffect!.style === stroke.style && this.strokePathEffect!.start === width) return this.cachedPathEffect
        this.strokePathEffect = stroke
        switch (stroke.style) {
            case StrokeStyle.Solid:
                this.cachedPathEffect = undefined
                break
            case StrokeStyle.Dashed:
                this.cachedPathEffect = PathEffect.makeDash([stroke.dash.toFloat(), stroke.gap.toFloat()], 2, 0f)
                break
            case StrokeStyle.Dotted:
                this.cachedPathEffect = PathEffect.makeDash([0f, (width * 3).toFloat()], 2, 0f)
                break
        }
        return this.cachedPathEffect
    }
}

export class CommonDrawer {

    readonly rootPaint: Paint
    readonly root: ComponentNode
    private scratchRect: Rectangle = Rectangle.makeEmpty()
    constructor(root: ComponentNode) {
        this.root = root
        this.rootPaint = Paint.make()
    }

    draw(canvas: Canvas, node: ComponentNode, clipRect: Rectangle): void {
        const drawer = node.drawer
        if (node.isKind(ComponentType.WindowNode) && node !== this.root) return

        node.prevVisibleX = node.visibleX
        node.prevVisibleY = node.visibleY
        node.prevVisibleHeight = node.visibleHeight
        node.prevVisibleWidth = node.visibleWidth
        node.visibleWidth = 0
        node.visibleHeight = 0
        node.visibleX = 0
        node.visibleY = 0

        if (!node.style.visible) return
        if (node.discarded) return

        const matrix = node.transform()
        if (matrix && matrix.matrix33) {
            // Transform clip rect to for testing to ensure that initially invisible components are visible when translated into view
            clipRect = CommonDrawer.applyInvertedTransformToClipRect(matrix.matrix33!, node, clipRect)
            // TODO coordinate space work becomes messy, refactor me
        }

        let nodeTooSmall = node.boxWidth < 0.1 || node.boxHeight < 0.1
        let nodeOutOfClip = !CommonDrawer.isInsideOfClipRect(node, clipRect)
        let willDrawSelf = !nodeTooSmall && !nodeOutOfClip
        let willDrawChildren = !node.childrenHitBoxEmpty && node.childrenHitBoxIntersectsWith(clipRect)
        const stableLayer = node.isKind(ComponentType.StableLayerNode)
        if (stableLayer) {
            willDrawChildren = node.dirty
        }

        if (!willDrawSelf && node.style.clippable) { willDrawChildren = false }
        if (!willDrawChildren && !willDrawSelf) return

        let savedState = -1

        let item = node
        const surface: boolean = item.isKind(ComponentType.SurfaceNode)
        if (surface) {
            drawer.preDraw(canvas, item)
        }

        let rect: RoundedRectangle | undefined = undefined
        let needLayer = this.isLayerNeeded(item)
        const glass = item.style.filters?.isGlass === true && needLayer
        if (glass) {
            rect = (drawer as ComponentDrawer).updateRect(item, true)
        }
        if (needLayer) {
            if (glass) {
                canvas.save()
                canvas.clipRRect(rect, ClipMode.INTERSECT, true)
                savedState = canvas.saveLayerRect(
                    rect.toRect(),
                    item.style.filters!.compose()!,
                    SaveLayerFlagsSet.INIT_WITH_PREVIOUS
                )
            } else {
                savedState = canvas.saveLayerRect(
                    new Rect(0, 0, this.root.width, this.root.height),
                    item.style.filters!.compose()!,
                    0
                )
            }
        } else {
            savedState = canvas.save()
        }

        if (matrix?.matrix44) {
            canvas.translate(node.globalX.toFloat(), node.globalY.toFloat())
            canvas.concat44(matrix.matrix44!)
            canvas.translate(-node.globalX.toFloat(), -node.globalY.toFloat())
        }

        // Compute actual sizes for visible area change tracking
        if (willDrawSelf) {
            if (rect === undefined) {
                rect = (drawer as ComponentDrawer).updateRect(item, true)
            }
            rect.intersectInto(clipRect, this.scratchRect);
            node.visibleWidth = this.scratchRect.width.toInt()
            node.visibleHeight = this.scratchRect.height.toInt()
            node.visibleX = this.scratchRect.left.toInt()
            node.visibleY = this.scratchRect.top.toInt()

            // TODO: clipFactory
            // let clip = node.style.clipFactory
            // if (clip) {
            //     let clipPath = Path.make() // TODO cache me
            //     // clipPath.rewind() // Clean if cached
            //     clip.applyClip(clipPath, rect!)
            //     canvas.clipPath(clipPath, clip.mode ?? ClipMode.INTERSECT, true)
            //     // TODO optionally recompute childrenClipRect based on path
            // }

            if (glass) {
                canvas.restoreToCount(savedState)
                canvas.restore()
            }
            drawer.draw(canvas, item)
            // draw outlines

            if (willDrawChildren) {
                // clip for children
                if (node.style.clippable) { // TODO think about more correct way for clipping

                    // Actually stroke should not affect clipping, except of border radius
                    // TODO fix our rendering process: draw border over content
                    let contentClipRect = rect
                    let stroke = item.style.stroke?.build()
                    if (stroke) {
                        // @SuppressWarnings("non-exhaustive-switch")
                        switch (stroke.position) {// TODO try to avoid duplication of innerRect calculation, or remove this from clip rect
                        case StrokePosition.Inside:
                            contentClipRect = RoundedRectangle.cloneWithInsets(rect, stroke.start.toFloat(), stroke.top.toFloat(), stroke.end.toFloat(), stroke.bottom.toFloat())
                            break;
                        case StrokePosition.Default:
                            contentClipRect = RoundedRectangle.cloneWithInsets(rect, (stroke.start / 2).toFloat(), (stroke.top / 2).toFloat(), (stroke.end / 2).toFloat(), (stroke.bottom / 2).toFloat())
                            break;
                        }
                    }
                    canvas.clipRRect(contentClipRect, ClipMode.INTERSECT, true)
                    clipRect = clipRect.intersect(contentClipRect.toRect())
                }
            }
        }

        const childrenCanvas = (surface || stableLayer) ? (drawer.canvas ?? canvas) : canvas
        if (willDrawChildren) {
            for (const child of node.componentsInZOrder) {
                this.draw(childrenCanvas, child, stableLayer ? (drawer as ComponentDrawer).rect!.toRect() : clipRect)
            }
        }

        if (willDrawSelf) {
            if (surface || stableLayer) {
                if (childrenCanvas === canvas) {
                    canvas.restoreToCount(savedState)
                }
                drawer.postDraw(canvas, item)
            }
            canvas.restoreToCount(savedState)
        }
    }

    static isInsideOfClipRect(node: ComponentNode, clipRect: Rect): boolean {
        let intersectionL = Math.max(node.globalX, clipRect.left)
        let intersectionR = Math.min(node.globalX + node.boxWidth, clipRect.right)
        if (intersectionR <= intersectionL) return false

        let intersectionT = Math.max(node.globalY, clipRect.top)
        let intersectionB = Math.min(node.globalY + node.boxHeight, clipRect.bottom)
        if (intersectionB <= intersectionT) return false

        return true
    }

    private static applyInvertedTransformToClipRect(matrix: Matrix33, node: ComponentNode, clipRect: Rectangle): Rectangle {
        let left: number = clipRect.left - node.globalX
        let top: number = clipRect.top - node.globalY
        let right: number = left + clipRect.width
        let bottom: number = top + clipRect.height

        let a = matrix.a11
        let b = matrix.a12
        let c = matrix.a13
        let d = matrix.a21
        let e = matrix.a22
        let f = matrix.a23

        const D = a * e  - b * d
        if (D === 0) {
            return Rectangle.makeEmpty() // Shape degenerates in this case
        }
        const T1 = b * f - c * e
        const T2 = a * f - c * d

        // Coefficients of matrix multiplication, precomputed
        const el = e * left, dl = -d * left, er = e * right, dr = -d * right
        const gt = -b * top, at = a * top, bb = -b * bottom, ab = a * bottom

        let topLeftX        = el + gt     // ( e * left  - b * top    + T1) / D, + T1 will be added later, as well as division by D
        let topLeftY        = dl + at     // (-d * left  + a * top    - T2) / D, - T2 will be added later, as well as division by D
        let bottomLeftX     = el + bb     // ( e * left  - b * bottom + T1) / D, + T1 will be added later, as well as division by D
        let bottomLeftY     = dl + ab     // (-d * left  + a * bottom - T2) / D, - T2 will be added later, as well as division by D
        let topRightX       = er + gt     // ( e * right - b * top    + T1) / D, + T1 will be added later, as well as division by D
        let topRightY       = dr + at     // (-d * right + a * top    - T2) / D, - T2 will be added later, as well as division by D
        let bottomRightX    = er + bb     // ( e * right - b * bottom + T1) / D, + T1 will be added later, as well as division by D
        let bottomRightY    = dr + ab     // (-d * right + a * bottom - T2) / D, - T2 will be added later, as well as division by D

        const sx = node.globalX, sy = node.globalY
        const invD = D < 0 ? -1 / D : 1 / D // Negative D just flips left and right bounds, we can ignore the sign for our purposes
        left = sx + (Math.min(topLeftX, topRightX, bottomLeftX, bottomRightX) + T1) * invD
        right = sx + (Math.max(topLeftX, topRightX, bottomLeftX, bottomRightX) + T1) * invD
        top = sy + (Math.min(topLeftY, topRightY, bottomLeftY, bottomRightY) - T2) * invD
        bottom = sy + (Math.max(topLeftY, topRightY, bottomLeftY, bottomRightY) - T2) * invD

        return new Rectangle(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat())
    }

    private isLayerNeeded(component: ComponentNode): boolean {
        return (component.style.filters != undefined && component.style.filters!.isNotEmpty())
    }

    // TODO: make texture from branch of the components
    cacheBranch(node: ComponentNode, canvas: Canvas): Image {
        // TODO: implement Recorder functionality
        const drawer = node.getDrawerOrDefault()
        const recorder = Recorder.innerRaster
        const rect = drawer.updateRect(node, false)
        const cached = recorder.begin(rect.toRect(), canvas)
        const picture = recorder.end(rect.toRect()) as Picture
        return Image.makeFromPicture(picture, node.boxWidth.toInt(), node.boxHeight.toInt(), new Mat33())
    }

    /**
     * Compute whether a component will be drawn (visible) given a clip rectangle.
     * This replicates the visibility checks from draw() without side effects.
     */
    static computeWillDrawSelf(node: ComponentNode, clipRect: Rectangle): boolean {
        // Check style properties
        if (!node.style.visible) return false
        if (node.discarded) return false

        // Check if component is too small to be visible
        if (node.boxWidth < 0.1 || node.boxHeight < 0.1) return false

        // Handle transform if present
        const matrix = node.transform()
        if (matrix && matrix.matrix33) {
            // Transform clip rect for testing
            clipRect = CommonDrawer.applyInvertedTransformToClipRect(matrix.matrix33!, node, clipRect)
        }

        // Check intersection with clip rectangle
        const nodeOutOfClip = !CommonDrawer.isInsideOfClipRect(node, clipRect)
        return !nodeOutOfClip
    }
}

function indentRRect(rect: RoundedRectangle, indent: float): RoundedRectangle {
    const radii = rect.radii
    for (let i = 0; i < radii.length; i++) {
        const radius = radii[i];
        radii[i] = radius < 0.01 && indent > 0 ? 0 : Math.max(0, radius + indent).toFloat()
    }
    const top = rect.top - indent
    const left = rect.left - indent
    const right = Math.max(left, rect.right + indent).toFloat()
    const bottom = Math.max(top, rect.bottom + indent).toFloat()
    return RoundedRectangle.makeLTRB(left, top, right, bottom, radii)
}
