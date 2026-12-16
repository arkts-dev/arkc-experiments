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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Canvas, FilterMode, FilterTileMode, Paint, PaintMode, Path, Picture, PictureRecorder, Rect, Rectangle, SamplingMode, Shader, makeConcat, makeTranslate, makeScale, wrapCanvasBase } from "arktsx.graphics"
import { ImagePainter, ImagePainterType } from "./imagePainter"
import { Color } from "./color"

/**
 * @param path - a path to draw
 * @param color - a color to draw the given path (style.foreground or black by default)
 * @param mode - a paint mode to draw the given path
 * @returns painter to draw the given path on a canvas
 * @see ImagePainter
 */
@memo
export function pathPainter(path: Path, color?: Color, mode?: PaintMode): ImagePainter {
    return new PathPainterImpl(path, color, mode)
}

/**
 * @param pathSpec - a string that specifies a path to draw
 * @param color - a color to draw the specified path (style.foreground or black by default)
 * @param mode - a paint mode to draw the specified path
 * @returns painter to draw the specified path on a canvas
 * @see ImagePainter
 */
@memo
export function pathPainterSVG(pathSpec: string, color?: Color, mode?: PaintMode): ImagePainter {
    const path = Path.makeFromSVGString(pathSpec)
    // makeFromSVGString returns undefined for unparseable data and a Path with
    // getValid() == false for parseable-but-degenerate geometry; both are the
    // same problem to a caller, since invalid data usually comes from an LLM.
    if (path === undefined || !path.getValid()) {
        // Invalid SVG path data (e.g. hallucinated by an LLM): log it and render
        // nothing rather than crashing the whole surface.
        console.error(`[SVG] invalid path data discarded: "${pathSpec.substring(0, 80)}"`)
        return new PathPainterImpl(Path.make(), color, mode)
    }
    return new PathPainterImpl(path, color, mode)
}

/**
 * One layer of a multi-color icon: a single SVG path drawn in one color.
 * Layers share a viewBox and are drawn in array order (later layers on top).
 */
export interface IconColorLayer {
    readonly path: string
    readonly color: Color
}

/**
 * @param layers - ordered (path, color) layers to draw in one box
 * @returns painter that draws every layer, each in its own color, scaled to
 *   the shared bounds so the layers keep their relative positions
 * @see ImagePainter
 */
@memo
export function pathPainterSVGMulti(layers: Array<IconColorLayer>): ImagePainter {
    return new MultiPathPainterImpl(layers)
}

/**
 * Shared tile-render path: paints `painter` into a repeated picture, then fills
 * `dstRect` with it. Both [PathPainterImpl] and [MultiPathPainterImpl] tile this
 * way, so the recorder→picture→shader sequence lives here once.
 */
function paintTiledFromPainter(painter: ImagePainter, canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
    const recorder = PictureRecorder.make()
    const width = tileRect.right - tileRect.left
    const height = tileRect.bottom - tileRect.top
    const canvasRect = Rectangle.makeWH(width, height)
    let shader: Shader | undefined = undefined
    let picture: Picture | undefined = undefined
    try {
        painter.paint(wrapCanvasBase(recorder.beginRecording(canvasRect.left, canvasRect.top, canvasRect.right, canvasRect.bottom)), canvasRect, paint, sampling, false)
        picture = recorder.finishRecordingAsPicture()
        shader = picture.makeShader(FilterTileMode.REPEAT, FilterTileMode.REPEAT, FilterMode.LINEAR, makeTranslate(tileRect.left, tileRect.top), undefined)
        paint.shader = shader
        canvas.drawRect(dstRect.left, dstRect.top, dstRect.right, dstRect.bottom, paint)
    } finally {
        paint.shader = undefined
        shader?.close()
        picture?.close()
        recorder.close()
    }
}


class PathPainterImpl implements ImagePainter {
    private readonly bounds = Rect.empty()
    width: number
    height: number
    type?: ImagePainterType

    private readonly path: Path
    private readonly color?: Color
    private readonly mode?: PaintMode

    constructor(path: Path, color?: Color, mode?: PaintMode) {
        this.mode = mode
        this.color = color
        this.path = path
        this.path.getBounds(this.bounds)
        this.width = this.bounds.right - this.bounds.left
        this.height = this.bounds.bottom - this.bounds.top
        this.type = ImagePainterType.Vector
    }

    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
        paintTiledFromPainter(this, canvas, tileRect, dstRect, paint, sampling)
    }

    private translate(x: number, y: number) {
        // @SuppressWarnings("implicit-truthiness")
        if (x || y) this.path.transform(
            makeTranslate(x.toFloat(), y.toFloat()),
            this.path,
            true
        )
    }

    private scale(dx: number, dy: number) {
        this.path.transform(
            makeScale(dx.toFloat(), dy.toFloat()),
            this.path,
            true
        )
    }

    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {
        let rectWidth = rect.right - rect.left
        let rectHeight = rect.bottom - rect.top
        if (rectWidth >= 1 && rectHeight >= 1) {
            this.path.getBounds(this.bounds)
            let boundsWidth = this.bounds.right - this.bounds.left
            let boundsHeight = this.bounds.bottom - this.bounds.top
            if (boundsWidth > 0 && boundsHeight > 0) {
                if (rectWidth == boundsWidth && rectHeight == boundsHeight) {
                    this.translate(rect.left - this.bounds.left, rect.top - this.bounds.top)
                } else {
                    this.translate(-this.bounds.left, -this.bounds.top)
                    this.scale(rectWidth / boundsWidth, rectHeight / boundsHeight)
                    this.translate(rect.left, rect.top)
                }
                if (this.color) paint.color = this.color!.value
                if (this.mode) paint.mode = this.mode!
                canvas.drawPath(this.path, paint)
            }
        }
    }

    close(): void {
        this.path.close()
    }
}

class MultiPathPainterImpl implements ImagePainter {
    private readonly layers: Array<IconColorLayer>
    private readonly paths: Array<Path>
    // Combined original bounds of every layer, computed once here and reused by
    // paint() so a fit neither re-reads nor mutates the cached source paths.
    private readonly boundsLeft: number
    private readonly boundsTop: number
    private readonly boundsWidth: number
    private readonly boundsHeight: number
    width: number
    height: number
    type?: ImagePainterType

    constructor(layers: Array<IconColorLayer>) {
        this.layers = layers
        this.paths = []
        const scratch = Rect.empty()
        let minLeft = 0.0
        let minTop = 0.0
        let maxRight = 0.0
        let maxBottom = 0.0
        let hasBounds = false
        for (let i = 0; i < layers.length; i++) {
            const path = Path.makeFromSVGString(layers[i].path)
            if (path === undefined || !path.getValid()) {
                console.error(`[SVG] invalid multi-color layer discarded: "${layers[i].path.substring(0, 80)}"`)
                continue
            }            path.getBounds(scratch)
            if (!hasBounds) {
                minLeft = scratch.left
                minTop = scratch.top
                maxRight = scratch.right
                maxBottom = scratch.bottom
                hasBounds = true
            } else {
                if (scratch.left < minLeft) minLeft = scratch.left
                if (scratch.top < minTop) minTop = scratch.top
                if (scratch.right > maxRight) maxRight = scratch.right
                if (scratch.bottom > maxBottom) maxBottom = scratch.bottom
            }
            this.paths.push(path)
        }
        this.boundsLeft = minLeft
        this.boundsTop = minTop
        this.boundsWidth = maxRight - minLeft
        this.boundsHeight = maxBottom - minTop
        this.width = this.boundsWidth
        this.height = this.boundsHeight
        this.type = ImagePainterType.Vector
    }

    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
        paintTiledFromPainter(this, canvas, tileRect, dstRect, paint, sampling)
    }

    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {
        const rectWidth = rect.right - rect.left
        const rectHeight = rect.bottom - rect.top
        if (rectWidth >= 1 && rectHeight >= 1 && this.paths.length > 0 && this.boundsWidth > 0 && this.boundsHeight > 0) {
            // One shared fit for every layer, composed from the original combined
            // bounds (translate to origin → scale → translate to rect). Drawn into a
            // fresh path each paint so the cached sources stay untouched and the fit
            // is idempotent across re-records.
            const matrix = (rectWidth == this.boundsWidth && rectHeight == this.boundsHeight)
                ? makeTranslate((rect.left - this.boundsLeft).toFloat(), (rect.top - this.boundsTop).toFloat())
                : makeConcat(
                    makeTranslate(rect.left.toFloat(), rect.top.toFloat()),
                    makeConcat(
                        makeScale((rectWidth / this.boundsWidth).toFloat(), (rectHeight / this.boundsHeight).toFloat()),
                        makeTranslate((-this.boundsLeft).toFloat(), (-this.boundsTop).toFloat())))
            for (let i = 0; i < this.paths.length; i++) {
                const transformed = Path.make()
                this.paths[i].transform(matrix, transformed, false)
                paint.color = this.layers[i].color.value
                canvas.drawPath(transformed, paint)
                transformed.close()
            }
        }
    }

    close(): void {
        for (let i = 0; i < this.paths.length; i++) {
            this.paths[i].close()
        }
    }
}
