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
import { Paint, BlendMode, Color4f, ColorFilter, Path, PathEffect, ImageFilter, Shader, PaintStrokeCap, PaintStrokeJoin, TileMode, IRect } from "arktsx.graphics"

export function main(): void {
    suite("Paint") {
        test("Paint.blendMode") {
            let paint = Paint.make()
            Assert.equal(paint.blendMode, BlendMode.SRC_OVER)

            paint.blendMode = BlendMode.CLEAR
            Assert.equal(paint.blendMode, BlendMode.CLEAR)

            paint.blendMode = BlendMode.LUMINOSITY
            Assert.equal(paint.blendMode, BlendMode.LUMINOSITY)
        }

        test("Paint.clone and Paint.equals") {
            let a = Paint.make()
            let b = a.clone()

            Assert.isTrue(Paint.equals(a, b))

            a.blendMode = BlendMode.LUMINOSITY
            let c = a.clone()
            Assert.isTrue(Paint.equals(a, c))
            Assert.isFalse(Paint.equals(a, b))

            let d = Paint.make()
            d.blendMode = BlendMode.LUMINOSITY
            Assert.isTrue(Paint.equals(a, d))
        }

        test("color interops properly") {
            let color = 0xAABBCC.toInt()
            let paint = Paint.make()
            paint.color = color

            Assert.equal(paint.color, color)
        }

        test("Paint.reset resets") {
            let paint = Paint.make()
            let defaultColor = paint.color
            paint.color = 0xF8FF1117.toInt()
            Assert.equal(paint.color, 0xF8FF1117.toInt())
            paint.reset()
            Assert.equal(paint.color, defaultColor)
        }

        test("Paint color agrees with color4f") {
            let paint = Paint.make()

            paint.color4f = new Color4f(0, 0, 0, 0)
            Assert.equal(paint.color, 0x00000000.toInt())

            paint.color4f = new Color4f(1, 0, 1, 0)
            Assert.equal(paint.color, 0x00FF00FF.toInt())

            paint.color = 0x00FF0000.toInt()
            Assert.equal(paint.color, 0x00FF0000.toInt())
            let c4f = paint.color4f
            Assert.equal(c4f.r, 1)
            Assert.equal(c4f.g, 0)
            Assert.equal(c4f.b, 0)
            Assert.equal(c4f.a, 0)
        }

        test("Paint color filter can add") {
            let paint = Paint.make()
            Assert.isUndefined(paint.colorFilter)

            paint.colorFilter = ColorFilter.makeBlend(0xFFFF0000.toInt(), BlendMode.MULTIPLY)
            Assert.isDefined(paint.colorFilter)
        }

        test("Paint.strokeWidth") {
            let paint = Paint.make()
            Assert.equal(paint.strokeWidth, 0)

            paint.strokeWidth = 5.0f
            Assert.equal(paint.strokeWidth, 5.0f)
        }

        test("Paint.strokeMiter") {
            let paint = Paint.make()
            Assert.equal(paint.strokeMiter, 4.0f)

            paint.strokeMiter = 2.0f
            Assert.equal(paint.strokeMiter, 2.0f)
        }

        test("Paint.strokeCap") {
            let paint = Paint.make()
            Assert.equal(paint.strokeCap, PaintStrokeCap.BUTT)

            paint.strokeCap = PaintStrokeCap.ROUND
            Assert.equal(paint.strokeCap, PaintStrokeCap.ROUND)

            paint.strokeCap = PaintStrokeCap.SQUARE
            Assert.equal(paint.strokeCap, PaintStrokeCap.SQUARE)
        }

        test("Paint.strokeJoin") {
            let paint = Paint.make()
            Assert.equal(paint.strokeJoin, PaintStrokeJoin.MITER)

            paint.strokeJoin = PaintStrokeJoin.ROUND
            Assert.equal(paint.strokeJoin, PaintStrokeJoin.ROUND)

            paint.strokeJoin = PaintStrokeJoin.BEVEL
            Assert.equal(paint.strokeJoin, PaintStrokeJoin.BEVEL)
        }

        test("Paint.isAntiAlias") {
            let paint = Paint.make()
            // Default antiAlias is backend-dependent (Skia: true, Rosen: false)
            let defaultAA = paint.isAntiAlias

            paint.isAntiAlias = false
            Assert.isFalse(paint.isAntiAlias)

            paint.isAntiAlias = true
            Assert.isTrue(paint.isAntiAlias)
        }

        test("Paint.isDither") {
            let paint = Paint.make()
            Assert.isFalse(paint.isDither)

            paint.isDither = true
            Assert.isTrue(paint.isDither)
        }

        test("Paint.alpha") {
            let paint = Paint.make()
            // alpha is float 0.0-1.0 range
            let defaultAlpha = paint.alpha
            Assert.isTrue(defaultAlpha > 0)

            paint.alpha = 0.5f
            Assert.isTrue(Math.abs(paint.alpha - 0.5f) < 0.01)
        }

        test("Paint.pathEffect") {
            let paint = Paint.make()
            Assert.isUndefined(paint.pathEffect)

            const effect = PathEffect.makeDiscrete(4, 2, 0)
            paint.pathEffect = effect
            Assert.isDefined(paint.pathEffect)
        }

        test("Paint.imageFilter") {
            let paint = Paint.make()
            Assert.isUndefined(paint.imageFilter)

            const crop = new IRect(0, 0, 100, 100)
            paint.imageFilter = ImageFilter.makeBlur(5f, 5f, TileMode.CLAMP, undefined, crop)
            Assert.isDefined(paint.imageFilter)
        }

        test("Paint.shader") {
            let paint = Paint.make()
            Assert.isUndefined(paint.shader)

            paint.shader = Shader.makeColor(0xFF808080.toInt())
            Assert.isDefined(paint.shader)
        }

        test("Paint.getFillPath") {
            let paint = Paint.make()
            paint.strokeWidth = 10
            let path = Path.make()
            path.moveTo(0, 0).lineTo(100, 0)
            let fillPath = paint.getFillPath(path, 1.0f)
            Assert.isDefined(fillPath)
        }

        test("Paint.hasNothingToDraw") {
            let paint = Paint.make()
            paint.color = 0x00000000.toInt()
            // An empty paint with transparent color should indicate nothing to draw
            Assert.isTrue(paint.hasNothingToDraw())
        }
    }
}
