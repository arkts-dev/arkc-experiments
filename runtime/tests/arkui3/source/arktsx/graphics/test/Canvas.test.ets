/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Assert, suite, test } from "@koalaui/harness"
import { Canvas, CanvasBase, Bitmap, ImageInfo, ColorInfo, ColorType, ColorAlphaType, ColorSpace, SurfaceProps, Paint, CanvasPointMode, Point, Rect, RRect, Path, PathDirection, BlendMode, wrapCanvasBase, Matrix44, VertexMode, Region, ClipMode, PictureRecorder, Picture } from "arktsx.graphics"

function createBitmap(width: int, height: int): Bitmap {
    let bitmap = Bitmap.make()
    const colorInfo = new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.PREMUL, ColorSpace.makeSRGB())
    const info = new ImageInfo(colorInfo, width, height)
    bitmap.allocPixelsRowBytes(info, info.width * 4)
    return bitmap
}

function createCanvas(bitmap: Bitmap): Canvas {
    const props = SurfaceProps.empty()
    return wrapCanvasBase(CanvasBase.makeFromBitmap(bitmap, props))
}

export function main(): void {
    suite("Canvas") {
        test("draw to bitmap") {
            let initColor = 0xff000000.toInt()
            let clearColor = 0xffaabbcc.toInt()
            let bitmap = createBitmap(32, 32)
            bitmap.eraseColor(initColor)

            let canvas = createCanvas(bitmap)
            canvas.clear(clearColor)

            Assert.equal(bitmap.getColor(16, 16), clearColor)
        }

        test("can draw point") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            canvas.clear(clearColor)
            canvas.drawPoint(8.5, 8.5, paint)

            Assert.equal(bitmap.getColor(4, 4), clearColor)
            Assert.equal(bitmap.getColor(8, 8), fgColor)
        }

        test("can draw points") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            canvas.clear(clearColor)
            canvas.drawPoints(CanvasPointMode.POINTS, [new Point(8.5, 8.5), new Point(16.5, 16.5)], paint)

            Assert.equal(bitmap.getColor(8, 8), fgColor)
            Assert.equal(bitmap.getColor(12, 12), clearColor)
            Assert.equal(bitmap.getColor(16, 16), fgColor)
        }

        test("can draw line") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor
            paint.strokeWidth = 2

            canvas.clear(clearColor)
            canvas.drawLine(8, 8, 12, 12, paint)

            Assert.equal(bitmap.getColor(4, 4), clearColor)
            Assert.equal(bitmap.getColor(8, 8), fgColor)
            Assert.equal(bitmap.getColor(9, 9), fgColor)
            Assert.equal(bitmap.getColor(10, 10), fgColor)
            Assert.equal(bitmap.getColor(11, 11), fgColor)
        }

        test("can draw rect") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            canvas.clear(clearColor)
            canvas.drawRect(8, 8, 24, 24, paint)

            Assert.equal(bitmap.getColor(4, 4), clearColor)
            Assert.equal(bitmap.getColor(16, 16), fgColor)
        }

        test("can draw circle") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            canvas.clear(clearColor)
            canvas.drawCircle(16, 16, 8, paint)

            Assert.equal(bitmap.getColor(6, 6), clearColor)
            Assert.equal(bitmap.getColor(16, 16), fgColor)
            Assert.equal(bitmap.getColor(26, 26), clearColor)
        }

        test("can draw oval") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            canvas.clear(clearColor)
            canvas.drawOval(8, 8, 24, 24, paint)

            Assert.equal(bitmap.getColor(4, 4), clearColor)
            Assert.equal(bitmap.getColor(9, 9), clearColor)
            Assert.equal(bitmap.getColor(16, 16), fgColor)
        }

        test("can draw path") {
            let clearColor = 0xffaabbcc.toInt()
            let fgColor = 0xffccaabb.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = fgColor

            let path = Path.make()
            path.addRect(new Rect(8, 8, 24, 24), PathDirection.CLOCKWISE, 0)

            canvas.clear(clearColor)
            canvas.drawPath(path, paint)

            Assert.equal(bitmap.getColor(6, 6), clearColor)
            Assert.equal(bitmap.getColor(10, 10), fgColor)
            Assert.equal(bitmap.getColor(16, 16), fgColor)
            Assert.equal(bitmap.getColor(22, 22), fgColor)
            Assert.equal(bitmap.getColor(26, 26), clearColor)
        }

        test("can clear") {
            let clearColor = 0xffaabbcc.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)
            canvas.clear(clearColor)

            Assert.equal(bitmap.getColor(0, 0), clearColor)
            Assert.equal(bitmap.getColor(16, 16), clearColor)
            Assert.equal(bitmap.getColor(31, 31), clearColor)
        }

        test("can draw paint") {
            let clearColor = 0xffaabbcc.toInt()
            let bitmap = createBitmap(32, 32)

            let canvas = createCanvas(bitmap)

            let paint = Paint.make()
            paint.color = clearColor

            canvas.drawPaint(paint)

            Assert.equal(bitmap.getColor(0, 0), clearColor)
            Assert.equal(bitmap.getColor(16, 16), clearColor)
            Assert.equal(bitmap.getColor(31, 31), clearColor)
        }

        test("save and restore") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            let saveCount1 = canvas.save()
            let saveCount2 = canvas.save()
            Assert.isTrue(saveCount2 > saveCount1)

            canvas.restore()
            Assert.equal(canvas.saveCount, saveCount2)
            canvas.restore()
            Assert.equal(canvas.saveCount, saveCount1)
        }

        // The scale a canvas reports has to follow its save stack, because callers
        // read it back out mid-draw (the shadow operator's density, Recorder.begin's
        // nested recording). A plain field that save/restore does not cover keeps a
        // nested draw's fit scale visible after the matching restore, and the next
        // reader gets that instead of the real density.
        test("scale follows save and restore") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)
            Assert.equal(canvas.xscale, 1f)

            canvas.save()
            canvas.scale(2f, 3f)
            Assert.equal(canvas.xscale, 2f)
            Assert.equal(canvas.yscale, 3f)

            canvas.restore()
            Assert.equal(canvas.xscale, 1f)
            Assert.equal(canvas.yscale, 1f)

            // restoreToCount is the path the framework actually unwinds with
            // (savedState = save(); ...; restoreToCount(savedState)) — the scale
            // must come back here too, which it only does if the entry for the
            // level being unwound is popped.
            let count = canvas.save()
            canvas.scale(4f, 4f)
            Assert.equal(canvas.xscale, 4f)
            canvas.restoreToCount(count)
            Assert.equal(canvas.xscale, 1f)
        }

        // saveLayer opens a save level too; a stack that mirrored only save() would
        // pop a scale the matching restore does not own.
        test("scale follows saveLayer") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)
            let paint = Paint.make()
            canvas.saveLayer(paint)
            canvas.scale(5f, 5f)
            Assert.equal(canvas.xscale, 5f)
            canvas.restore()
            Assert.equal(canvas.xscale, 1f)
        }

        // An unmatched restore is a no-op on the native canvas and must stay one
        // here: popping an empty stack would leave the loop guard permanently
        // satisfied and spin the draw thread.
        test("an unmatched restore does not hang") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)
            canvas.restore()
            Assert.equal(canvas.xscale, 1f)
        }

        test("saveLayerRect and restoreToCount") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)
            let initialSaveCount = canvas.saveCount

            let paint = Paint.make()
            let saveCount = canvas.saveLayerRect(new Rect(0, 0, 16, 16), paint, 0)
            Assert.isTrue(saveCount >= initialSaveCount)

            canvas.restoreToCount(initialSaveCount)
            Assert.equal(canvas.saveCount, initialSaveCount)
        }

        test("scale and translate") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            canvas.scale(2.0f, 2.0f)
            canvas.translate(5, 5)

            let fgColor = 0xffccaabb.toInt()
            let paint = Paint.make()
            paint.color = fgColor
            canvas.drawPoint(0, 0, paint)

            Assert.equal(bitmap.getColor(10, 10), fgColor)
        }

        test("skew") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            canvas.skew(0.5f, 0)
            let paint = Paint.make()
            paint.color = 0xff000000.toInt()
            // Should not crash
            canvas.drawRect(0, 0, 10, 10, paint)
        }

        test("rotate") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            canvas.rotate(45)
            let paint = Paint.make()
            paint.color = 0xff000000.toInt()
            canvas.drawRect(0, 0, 10, 10, paint)
        }

        test("rotatePivot") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            canvas.rotatePivot(90, 16, 16)
            let paint = Paint.make()
            paint.color = 0xff000000.toInt()
            canvas.drawRect(0, 0, 10, 10, paint)
        }

        test("concat44") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            let identity = Matrix44.empty()
            canvas.concat44(identity)
            // Should not crash
        }

        test("setMatrix and resetMatrix") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)

            canvas.scale(2.0f, 2.0f)
            canvas.resetMatrix()

            let fgColor = 0xffaabbcc.toInt()
            let clearColor = 0xff000000.toInt()
            let paint = Paint.make()
            paint.color = fgColor
            canvas.clear(clearColor)
            canvas.drawPoint(5, 5, paint)
            Assert.equal(bitmap.getColor(5, 5), fgColor)
        }

        test("getLocalToDevice returns matrix") {
            let bitmap = createBitmap(32, 32)
            let canvas = createCanvas(bitmap)
            let m44 = canvas.getLocalToDevice()
            Assert.isDefined(m44)
        }
    }
}
