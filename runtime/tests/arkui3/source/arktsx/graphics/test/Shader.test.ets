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

import { Assert, suite, test } from "@koalaui/harness"
import {
    BlendMode,
    Color4f,
    ColorAlphaType,
    ColorFilter,
    ColorInfo,
    ColorSpace,
    ColorType,
    FilterTileMode,
    GradientStyle,
    ImageInfo,
    Matrix33,
    Paint,
    Pixmap,
    Shader,
    Surface,
    CanvasBase
} from "arktsx.graphics"
import {
    peekPixels_,
} from "./test-utils"

// Helper functions
function rgbColor(r: int, g: int, b: int): int {
    return (0xFF << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)
}

function getRed(color: int): int {
    return (color >> 16) & 0xFF
}

function getGreen(color: int): int {
    return (color >> 8) & 0xFF
}

function getBlue(color: int): int {
    return color & 0xFF
}

function clamp(num: int, min: int, max: int): int {
    return Math.min(Math.max(num, min), max).toInt()
}

function checkColorInRange(c: int, cMin: int, cMax: int): boolean {
    return (getRed(c) >= getRed(cMin) && getRed(c) <= getRed(cMax) &&
            getGreen(c) >= getGreen(cMin) && getGreen(c) <= getGreen(cMax) &&
            getBlue(c) >= getBlue(cMin) && getBlue(c) <= getBlue(cMax))
}

function identityMatrix33(): Matrix33 {
    return new Matrix33(
        1, 0, 0,
        0, 1, 0,
        0, 0, 1
    )
}

type PixelsCheckExec = (pixels: Pixmap, x: int, y: int) => void

function draw(surface: Surface, drawFn: (canvas: CanvasBase) => void, pixelVerify?: PixelsCheckExec): Pixmap {
    let canvas = surface.canvas

    drawFn(canvas)

    let image = surface.makeImageSnapshot()
    let pixels = image.peekPixels_()

    if (pixelVerify !== undefined) {
        for (let i = 0; i < pixels!.info.height; i++) {
            for (let j = 0; j < pixels.info.width; j++) {
                pixelVerify(pixels, j, i)
            }
        }
    }

    return pixels!
}

function drawAndCheckColors(shader: Shader, surface: Surface, pixelVerify: PixelsCheckExec): void {
    draw(surface,
        (canvas: CanvasBase) => {
            let paint = Paint.make()
            paint.shader = shader
            canvas.drawPaint(paint)
        },
        pixelVerify
    )
}

function makeColor4fFromColor(c: int): Color4f {
    let a = ((c >> 24) & 0xFF) / 255.0
    let r = ((c >> 16) & 0xFF) / 255.0
    let g = ((c >> 8) & 0xFF) / 255.0
    let b = (c & 0xFF) / 255.0
    return new Color4f(r.toFloat(), g.toFloat(), b.toFloat(), a.toFloat())
}

export function main(): void {
    suite("Shader") {
        test("Create with color filter") {
            // Linear horizontal gradient shader
            let width = 6
            let height = 6
            let colorsArray = new Int32Array([0xFF101010, 0xFFBBBBBB])
            let shader = Shader.makeLinearGradient(
                2, 2, 5, 2,
                colorsArray.buffer,
                undefined,
                new GradientStyle(FilterTileMode.CLAMP, false, identityMatrix33())
            )

            // Filter to replace all pixels with color
            let color = rgbColor(0xDD, 0xDD, 0xDD)
            let filter = ColorFilter.makeBlend(color, BlendMode.SRC)
            let filterShader = shader.makeWithColorFilter(filter)

            let checkFilterColors = (pixels: Pixmap, x: int, y: int): void => {
                Assert.equal(pixels.getColor(x, y), color)
            }

            let surface = Surface.makeRaster(new ImageInfo(new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), width, height), width, undefined)
            drawAndCheckColors(filterShader, surface, checkFilterColors)
        }

        test("Create linear gradient") {
            let width = 6
            let height = 6
            let grayStart = 0x10
            let grayMid = 0xBB
            let grayEnd = 0xCC
            let grayRGBStart = rgbColor(grayStart, grayStart, grayStart)
            let grayMidRGB = rgbColor(grayMid, grayMid, grayMid)
            let grayRGBEnd = rgbColor(grayEnd, grayEnd, grayEnd)

            let colors = new Int32Array([grayRGBStart, grayMidRGB, grayRGBEnd])
            let pos = new Float32Array([0.0, 0.3, 1.0])

            // Linear horizontal gradient
            let pStartX = 2
            let pStartY = 2
            let pEndX = 5
            let pEndY = 2

            let checkGrayHorizontalLinearGradientColors = (pixels: Pixmap, x: int, y: int): void => {
                let pixelColor = pixels.getColor(x, y)
                if (x < pStartX) {
                    Assert.equal(pixelColor, grayRGBStart)
                } else if (x >= pEndX) {
                    Assert.equal(pixelColor, grayRGBEnd)
                } else {
                    Assert.isTrue(checkColorInRange(pixelColor, pixels.getColor(x - 1, y), pixels.getColor(x + 1, y)))
                }
            }

            let style = new GradientStyle(FilterTileMode.CLAMP, false, identityMatrix33())

            // with undefined positions
            let shader = Shader.makeLinearGradient(pStartX.toFloat(), pStartY.toFloat(), pEndX.toFloat(), pEndY.toFloat(), colors.buffer, undefined, style)
            let surface = Surface.makeRaster(new ImageInfo(new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), width, height), width, undefined)
            drawAndCheckColors(shader, surface, checkGrayHorizontalLinearGradientColors)

            // with set positions
            shader = Shader.makeLinearGradient(pStartX.toFloat(), pStartY.toFloat(), pEndX.toFloat(), pEndY.toFloat(), colors.buffer, pos.buffer, style)
            surface = Surface.makeRaster(new ImageInfo(new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), width, height), width, undefined)
            drawAndCheckColors(shader, surface, checkGrayHorizontalLinearGradientColors)
        }

        test("Create linear gradient with ColorSpace") {
            let width = 6
            let height = 6
            let grayStart = 0x10
            let grayMid = 0xBB
            let grayEnd = 0xCC
            let grayRGBStart = rgbColor(grayStart, grayStart, grayStart)
            let grayMidRGB = rgbColor(grayMid, grayMid, grayMid)
            let grayRGBEnd = rgbColor(grayEnd, grayEnd, grayEnd)

            let colors: Color4f[] = [
                makeColor4fFromColor(grayRGBStart),
                makeColor4fFromColor(grayMidRGB),
                makeColor4fFromColor(grayRGBEnd)
            ]
            let pos = new Float32Array([0.0, 0.3, 1.0])
            let colorSpace = ColorSpace.makeSRGB()

            // Linear vertical gradient
            let pStartX = 2
            let pStartY = 2
            let pEndX = 2
            let pEndY = 5

            let checkGrayVerticalLinearGradientColors = (pixels: Pixmap, x: int, y: int): void => {
                let pixelColor = pixels.getColor(x, y)
                if (y < pStartY) {
                    Assert.equal(pixelColor, grayRGBStart)
                } else if (y >= pEndY) {
                    Assert.equal(pixelColor, grayRGBEnd)
                } else {
                    Assert.isTrue(checkColorInRange(pixelColor, pixels.getColor(x, y - 1), pixels.getColor(x, y + 1)))
                }
            }

            let style = new GradientStyle(FilterTileMode.CLAMP, false, identityMatrix33())

            // with undefined positions and undefined ColorSpace
            let shader = Shader.makeLinearGradientCS(pStartX.toFloat(), pStartY.toFloat(), pEndX.toFloat(), pEndY.toFloat(), colors, undefined, undefined, style)
            let surface = Surface.makeRaster(new ImageInfo(new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), width, height), width, undefined)
            drawAndCheckColors(shader, surface, checkGrayVerticalLinearGradientColors)

            // with set positions and ColorSpace
            shader = Shader.makeLinearGradientCS(pStartX.toFloat(), pStartY.toFloat(), pEndX.toFloat(), pEndY.toFloat(), colors, colorSpace, pos.buffer, style)
            surface = Surface.makeRaster(new ImageInfo(new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), width, height), width, undefined)
            drawAndCheckColors(shader, surface, checkGrayVerticalLinearGradientColors)
        }

        test("Create radial gradient") {
            let width = 30
            let height = 30
            let centerX = width / 2
            let centerY = height / 2
            let radius = width / 2 - 1

            let colorStart = 0xFFFFCCCC.toInt()
            let colorMid = 0xFFFF0000.toInt()
            let colorEnd = 0xFF330000.toInt()

            let colors = new Int32Array([colorStart, colorMid, colorEnd])
            let colors4F: Color4f[] = [
                makeColor4fFromColor(colorStart),
                makeColor4fFromColor(colorMid),
                makeColor4fFromColor(colorEnd)
            ]
            let colorSpace = ColorSpace.makeSRGB()
            let pos = new Float32Array([0.0, 0.3, 1.0])

            let checkRadialGradientColors = (pixels: Pixmap, x: int, y: int): void => {
                const centerIX = Math.floor(centerX)
                const centerIY = Math.floor(centerY)
                const radiusI = Math.floor(radius)
                let pixelColor = pixels.getColor(x, y)
                if (x < centerIX - radiusI || x > centerIX + radiusI || y < centerIY - radiusI || y > centerIY + radiusI) {
                    // border with colorEnd as FilterTileMode.CLAMP
                    Assert.equal(pixelColor >> 0, colorEnd)
                }
                let neighborDiagCX = clamp(x < centerIX ? x + 1 : (x > centerIX ? x - 1 : x), 0, width - 1)
                let neighborDiagCY = clamp(y < centerIY ? y + 1 : (y > centerIY ? y - 1 : y), 0, height - 1)
                let neighborDiagBX = clamp(x < centerIX ? x - 1 : (x > centerIX ? x + 1 : x), 0, width - 1)
                let neighborDiagBY = clamp(y < centerIY ? y - 1 : (y > centerIY ? y + 1 : y), 0, height - 1)
                Assert.isTrue(checkColorInRange(pixelColor,
                    pixels.getColor(neighborDiagBX, neighborDiagBY),
                    pixels.getColor(neighborDiagCX, neighborDiagCY))
                )
            }

            let style = new GradientStyle(FilterTileMode.CLAMP, false, identityMatrix33())

            // with undefined positions
            let shader = Shader.makeRadialGradient(centerX.toFloat(), centerY.toFloat(), radius.toFloat(), colors.buffer, undefined, style)
            let surface = Surface.makeRasterN32Premul(width, height)
            drawAndCheckColors(shader, surface, checkRadialGradientColors)

            // with set positions
            centerX = 0
            centerY = 0
            radius = 20
            shader = Shader.makeRadialGradient(centerX.toFloat(), centerY.toFloat(), radius.toFloat(), colors.buffer, pos.buffer, style)
            surface = Surface.makeRasterN32Premul(width, height)
            drawAndCheckColors(shader, surface, checkRadialGradientColors)

            // with undefined positions and undefined ColorSpace
            shader = Shader.makeRadialGradientCS(centerX.toFloat(), centerY.toFloat(), radius.toFloat(), colors4F, undefined, undefined, style)
            surface = Surface.makeRasterN32Premul(width, height)
            drawAndCheckColors(shader, surface, checkRadialGradientColors)

            // with set positions and ColorSpace
            shader = Shader.makeRadialGradientCS(centerX.toFloat(), centerY.toFloat(), radius.toFloat(), colors4F, colorSpace, pos.buffer, style)
            surface = Surface.makeRasterN32Premul(width, height)
            drawAndCheckColors(shader, surface, checkRadialGradientColors)
        }

        test("Create empty shader") {
            let shader = Shader.makeEmpty()
            Assert.isNotNull(shader)

            let surface = Surface.makeRasterN32Premul(10, 10)
            let canvas = surface.getCanvas()
            let paint = Paint.make()
            paint.shader = shader
            canvas.drawPaint(paint)
            surface.flushAndSubmit(false)
        }

        test("Create color shader") {
            let color = rgbColor(0xAA, 0xBB, 0xCC)
            let shader = Shader.makeColor(color)
            Assert.isNotNull(shader)

            let checkColor = (pixels: Pixmap, x: int, y: int): void => {
                Assert.equal(pixels.getColor(x, y), color)
            }

            let surface = Surface.makeRasterN32Premul(10, 10)
            drawAndCheckColors(shader, surface, checkColor)
        }

        test("Create color shader with ColorSpace") {
            let r = 0.5f
            let g = 0.6f
            let b = 0.7f
            let a = 1.0f
            let color4f = new Color4f(r, g, b, a)
            let colorSpace = ColorSpace.makeSRGB()
            let shader = Shader.makeColorCS(color4f, colorSpace)
            Assert.isNotNull(shader)

            let surface = Surface.makeRasterN32Premul(10, 10)
            let canvas = surface.getCanvas()
            let paint = Paint.make()
            paint.shader = shader
            canvas.drawPaint(paint)
            surface.flushAndSubmit(false)
        }

        test("Create blend shader") {
            let color1 = rgbColor(0xFF, 0x00, 0x00)
            let color2 = rgbColor(0x00, 0x00, 0xFF)
            let shader1 = Shader.makeColor(color1)
            let shader2 = Shader.makeColor(color2)
            let blendShader = Shader.makeBlend(BlendMode.SRC_OVER, shader1, shader2)
            Assert.isNotNull(blendShader)

            let surface = Surface.makeRasterN32Premul(10, 10)
            let canvas = surface.getCanvas()
            let paint = Paint.make()
            paint.shader = blendShader
            canvas.drawPaint(paint)
            surface.flushAndSubmit(false)
        }

        test("Create fractal noise shader") {
            let shader = Shader.makeFractalNoise(0.1f, 0.1f, 2, 0, 100, 100)
            Assert.isNotNull(shader)

            let surface = Surface.makeRasterN32Premul(100, 100)
            let canvas = surface.getCanvas()
            let paint = Paint.make()
            paint.shader = shader
            canvas.drawPaint(paint)
            surface.flushAndSubmit(false)
        }

        test("Create turbulence shader") {
            let shader = Shader.makeTurbulence(0.1f, 0.1f, 2, 0, 100, 100)
            Assert.isNotNull(shader)

            let surface = Surface.makeRasterN32Premul(100, 100)
            let canvas = surface.getCanvas()
            let paint = Paint.make()
            paint.shader = shader
            canvas.drawPaint(paint)
            surface.flushAndSubmit(false)
        }

        test("Create empty shader") {
            let shader = Shader.makeEmpty()
            Assert.isNotNull(shader)
        }

        test("Create color shader with ColorSpace") {
            let color4f = new Color4f(0.5f, 0.6f, 0.7f, 1.0f)
            let colorSpace = ColorSpace.makeSRGB()
            let shader = Shader.makeColorCS(color4f, colorSpace)
            Assert.isNotNull(shader)
        }
    }
}
