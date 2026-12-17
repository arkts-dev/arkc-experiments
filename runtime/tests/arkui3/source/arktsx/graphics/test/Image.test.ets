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

import { Assert, suite, test } from "@koalaui/harness"
import {
    Bitmap,
    Codec,
    ColorAlphaType,
    ColorType,
    Data,
    DirectContext,
    FilterTileMode,
    Image,
    ImageInfo,
    Paint,
    Rect,
    Surface,
    TextureCompressionType,
    Matrix33,
    EncodedImageFormat,
    OS,
    Platform,
    PictureRecorder,
    Picture
} from "arktsx.graphics"
import { ImageInfoExt, SamplingModeExt, drawImage } from "arktsx.graphics/extensions"
import {
    loadTestResource,
    bytesPerPixel,
    peekPixels_,
} from "./test-utils"

function getImageFromResource(relativePath: string): Image {
    const data = loadTestResource(relativePath)
    const image = Image.makeFromEncoded(data.bytes(0, data.size))
    return image
}

function assertImageInfoEqual(actual: ImageInfo, expected: ImageInfo, message?: string): void {
    const prefix = message !== undefined && message.length > 0 ? `${message}: ` : ""
    Assert.equal(actual.width, expected.width, `${prefix}width mismatch`)
    Assert.equal(actual.height, expected.height, `${prefix}height mismatch`)
    Assert.equal(actual.colorInfo.colorType, expected.colorInfo.colorType, `${prefix}colorType mismatch`)
    Assert.equal(actual.colorInfo.alphaType, expected.colorInfo.alphaType, `${prefix}alphaType mismatch`)
}

export function main(): void {
    suite("Image") {
        test("Can drawImage on Canvas") {
            let image = getImageFromResource("image_16x16.png")
            drawAndCheckImageColors(image)
        }

        test("Nonexisting Image fails gracefully") {
            let error: Throwable | undefined
            try {
                getImageFromResource("Nonexistent.png")
                Assert.fail("Should have thrown an error")
            } catch (err) {
                error = err
            }

            Assert.isDefined(error)
            Assert.isTrue(error?.message.includes("Failed to load"))
        }

        test("Can create dummy Image with makeRaster") {
            let imageInfo = ImageInfoExt.make(1, 1, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
            let image = Image.makeRaster(imageInfo, new Uint8Array([0, 0, 0, 0]).buffer, 4)

            assertImageInfoEqual(image.imageInfo, imageInfo)
            drawAndCheckDummyImageColors(image)
        }

        test("Can create dummy Image with makeRasterData") {
            let imageInfo = ImageInfoExt.make(1, 1, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
            let bytes = new Uint8Array([0, 0, 0, 0])
            let data = Data.makeFromBytes(bytes.buffer, 0, bytes.length)
            let image = Image.makeRasterData(imageInfo, data, 4)

            assertImageInfoEqual(image.imageInfo, imageInfo)
            drawAndCheckDummyImageColors(image)
        }

        test("Can reuse DirectBuffer with makeWithoutCopy for multiple frames") {
            let imageInfo = ImageInfoExt.make(4, 4, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
            let rowBytes = 4 * 4
            let frameSize = rowBytes * 4 // 64 bytes

            // Pre-allocate two DirectBuffer-backed frame buffers
            let buf0 = Data.makeUninitialized(frameSize)
            let buf1 = Data.makeUninitialized(frameSize)

            // Simulate double-buffered frame writing: create images from same buffers multiple times
            for (let i: int = 0; i < 10; i++) {
                let srcData = i % 2 === 0 ? buf0 : buf1
                // Create image from existing buffer data (no copy)
                let data = Data.makeWithoutCopy(srcData.writableData(), frameSize)
                let image = Image.makeRasterData(imageInfo, data, rowBytes)
                Assert.isDefined(image)
                assertImageInfoEqual(image.imageInfo, imageInfo)
                // Close the image (but not the underlying buffer)
                image.close()
            }

            buf0.close()
            buf1.close()
        }

        test("Can create Image with makeFromBitmap") {
            let data = loadTestResource("image_16x16.png")
            let codec = Codec.makeFromData(data)
            let bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
            codec.readPixels(bitmap, 0, 0)

            let image = Image.makeFromBitmap(bitmap)
            assertImageInfoEqual(image.imageInfo, bitmap.imageInfo)
            drawAndCheckImageColors(image)
        }

        test("Can create Image with makeFromPixmap") {
            let image = getImageFromResource("image_16x16.png")
            let pixmap = image.peekPixels_()

            if (pixmap) {
                let imageFromPixmap = Image.makeFromPixmap(pixmap)
                assertImageInfoEqual(imageFromPixmap.imageInfo, image.imageInfo)
                drawAndCheckImageColors(imageFromPixmap)
            } else {
                Assert.fail("Failed to peek pixels")
            }
        }

        test("Can create Image with makeFromEncoded") {
            let data = loadTestResource("image_16x16.png")
            let image = Image.makeFromEncoded(data.bytes(0, data.size))

            // makeFromEncoded() calls SkData::MakeWithCopy() and creates a copy, so the objects won't be equal
            Assert.isFalse(image.encodeToData(EncodedImageFormat.PNG, 100)!.equals(data))
            drawAndCheckImageColors(image)
        }

        test("Can get ImageInfo from Image") {
            let imageInfo = ImageInfoExt.make(1, 1, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
            let image = Image.makeRaster(imageInfo, new Uint8Array([0, 0, 0, 0]).buffer, 4)

            Assert.equal(image.imageInfo.width, 1)
            Assert.equal(image.imageInfo.height, 1)
            Assert.equal(image.imageInfo.colorInfo.colorType, ColorType.RGBA_8888)
            Assert.equal(image.imageInfo.colorInfo.alphaType, ColorAlphaType.UNPREMUL)
            // ColorSpace defaults to sRGB when not specified, so it's defined
            Assert.isDefined(image.imageInfo.colorInfo.colorSpace)
            Assert.equal(image.imageInfo.width * bytesPerPixel(image.imageInfo.colorInfo.colorType), 4)
            Assert.equal(bytesPerPixel(image.imageInfo.colorInfo.colorType), 4)
        }

        test("Can encode Image pixels") {
            let image = getImageFromResource("image_16x16.png")

            let data = image.encodeToData(EncodedImageFormat.PNG, 100)!
            let codec = Codec.makeFromData(data)
            let bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
            codec.readPixels(bitmap, 0, 0)
            let imageFromEncoded = Image.makeFromBitmap(bitmap)

            Assert.isTrue(data.equals(imageFromEncoded.encodeToData(EncodedImageFormat.PNG, 100)!))
            drawAndCheckImageColors(imageFromEncoded)
        }

        test("Can make a shader from Image") {
            let image = getImageFromResource("image_16x16.png")

            // Generated API signature: makeShader(localMatrix: Matrix33, tmx, tmy, sampling)
            // Identity matrix for localMatrix since the original TS code used undefined
            let shader = image.makeShader(Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1), FilterTileMode.MIRROR, FilterTileMode.MIRROR, SamplingModeExt.linear())
            let paint = Paint.make()
            paint.shader = shader

            drawAndCheckPaintColors(paint)
        }

        test("Can make from picture") {
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, 16, 16)
            const paint = Paint.make()
            paint.color = 0xffff0000.toInt()
            canvas.drawRect(0, 0, 16, 16, paint)
            const picture = recorder.finishRecordingAsPicture()

            const matrix = Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1)
            const image = Image.makeFromPicture(picture, 16, 16, matrix)
            Assert.isDefined(image)
            Assert.equal(image.imageInfo.width, 16)
            Assert.equal(image.imageInfo.height, 16)
        }

        test("Can make raster image") {
            let image = getImageFromResource("image_16x16.png")
            let rasterImage = image.makeRasterImage()
            Assert.isDefined(rasterImage)
            Assert.equal(rasterImage.imageInfo.width, 16)
        }

        test("Can make shader from image") {
            let image = getImageFromResource("image_16x16.png")
            let shader = image.makeShader(
                Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1),
                FilterTileMode.CLAMP,
                FilterTileMode.CLAMP,
                SamplingModeExt.linear()
            )
            Assert.isDefined(shader)
        }

        test("Can copy Image pixel address, bytes and info") {
            let image = getImageFromResource("image_16x16.png")

            Assert.isDefined(image.peekPixels_())
        }

        test("Can copy Image pixel address, bytes and info to Pixmap with peekPixels") {
            let image = getImageFromResource("image_16x16.png")

            let pixmap = image.peekPixels_()
            if (pixmap) {
                Assert.equal(pixmap.info.width, 16)
                Assert.equal(pixmap.info.height, 16)
                let imageFromPixmap = Image.makeFromPixmap(pixmap)
                drawAndCheckImageColors(imageFromPixmap)
            } else {
                Assert.fail("Failed to peek pixels")
            }
        }

        test("Can copy Image pixel address, bytes and info to Bitmap") {
            let image = getImageFromResource("image_16x16.png")

            let data = image.encodeToData(EncodedImageFormat.PNG, 100)
            if (!data) {
                Assert.fail("Failed to encode image")
            }

            let codec = Codec.makeFromData(data)
            let bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
            codec.readPixels(bitmap, 0, 0)

            let directContext = DirectContext.makeMock()
            let success = image.readPixelsBitmap(directContext, bitmap, 0, 0, false)
            Assert.isTrue(success)

            let imageFromBitmap = Image.makeFromBitmap(bitmap)
            drawAndCheckModifiedImageColors(imageFromBitmap, bitmap)
        }

        test("Can copy Image pixel address, bytes and info to Pixmap with readPixels") {
            let image = getImageFromResource("image_16x16.png")

            let bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(image.imageInfo, image.imageInfo.width * 4)
            let pixmap = bitmap.peekPixels()

            if (pixmap) {
                let success = image.readPixelsPixmap(pixmap, 0, 0, false)
                Assert.isTrue(success)
                let imageFromPixmap = Image.makeFromPixmap(pixmap)
                drawAndCheckImageColors(imageFromPixmap)
            }
        }

        test("Can copy Image to Pixmap and scale pixels") {
            let image = getImageFromResource("image_16x16.png")

            let bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(image.imageInfo, image.imageInfo.width * 4)
            let pixmap = bitmap.peekPixels()

            if (pixmap) {
                let success = image.scalePixels(pixmap, SamplingModeExt.linear(), false)
                Assert.isTrue(success)
                let imageFromPixmap = Image.makeFromPixmap(pixmap)
                drawAndCheckImageColors(imageFromPixmap)
            }
        }

        test("can make raster from compressed DXT1 rgb data") {
            let d = 128
            let clearColor = rgbColor(0x00.toByte(), 0xFF.toByte(), 0x00.toByte())
            let surface = Surface.makeRasterN32Premul(d, d)

            try {
                let data = loadTestResource("image_red_alpha_128_dxt1_rgb.dds")
                let image = Image.makeRasterFromCompressed(data, d, d, TextureCompressionType.BC1_RGB8_UNORM)
                let canvas = surface.canvas
                canvas.clear(clearColor)
                let paint = Paint.make()
                canvas.drawImageRect(image, new Rect(0, 0, d.toFloat(), d.toFloat()), new Rect(0, 0, d.toFloat(), d.toFloat()), SamplingModeExt.linear(), paint, false)

                let pixels = surface.makeImageSnapshot().peekPixels_()
                if (pixels) {
                    Assert.equal(pixels.getColor(64, 64), rgbColor(0xFF.toByte(), 0x00.toByte(), 0x00.toByte()))
                    Assert.equal(pixels.getColor(124, 124), rgbColor(0x00.toByte(), 0x00.toByte(), 0x00.toByte()))
                }
            } catch (err) {
                Assert.isFalse(checkSupportBC1())
            }
        }

        test("can make raster from compressed DXT1 rgba data") {
            let d = 128
            let clearColor = rgbColor(0x00.toByte(), 0xFF.toByte(), 0x00.toByte())
            let surface = Surface.makeRasterN32Premul(d, d)

            try {
                let data = loadTestResource("image_red_alpha_128_dxt1_rgba.dds")
                let image = Image.makeRasterFromCompressed(data, d, d, TextureCompressionType.BC1_RGBA8_UNORM)
                let canvas = surface.canvas
                canvas.clear(clearColor)
                let paint = Paint.make()
                canvas.drawImageRect(image, new Rect(0, 0, d.toFloat(), d.toFloat()), new Rect(0, 0, d.toFloat(), d.toFloat()), SamplingModeExt.linear(), paint, false)

                let pixels = surface.makeImageSnapshot().peekPixels_()
                if (pixels) {
                    Assert.equal(pixels.getColor(64, 64), rgbColor(0xFF.toByte(), 0x00.toByte(), 0x00.toByte()))
                    Assert.equal(pixels.getColor(124, 124), clearColor)
                }
            } catch (err) {
                Assert.isFalse(checkSupportBC1())
            }
        }

        test("can make raster from compressed ETC data") {
            let d = 128
            let clearColor = rgbColor(0x00.toByte(), 0xFF.toByte(), 0x00.toByte())
            let surface = Surface.makeRasterN32Premul(d, d)

            try {
                let data = loadTestResource("image_red_alpha_128.pkm")
                let image = Image.makeRasterFromCompressed(data, d, d, TextureCompressionType.ETC2_RGB8_UNORM)
                let canvas = surface.canvas
                canvas.clear(clearColor)
                let paint = Paint.make()
                canvas.drawImageRect(image, new Rect(0, 0, d.toFloat(), d.toFloat()), new Rect(0, 0, d.toFloat(), d.toFloat()), SamplingModeExt.linear(), paint, false)

                let pixels = surface.makeImageSnapshot().peekPixels_()
                if (pixels) {
                    Assert.isTrue(getRed(pixels.getColor(64, 64)) > 0)
                    Assert.isTrue(getGreen(pixels.getColor(64, 64)) == 0)
                    Assert.isTrue(getBlue(pixels.getColor(64, 64)) == 0)
                    Assert.equal(pixels.getColor(124, 124), rgbColor(0x00.toByte(), 0x00.toByte(), 0x00.toByte()))
                }
            } catch (err) {
                Assert.isFalse(checkSupportETC())
            }
        }

        test("can make raster from compressed data") {
            let clearColor = rgbColor(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte())
            let surface = Surface.makeRasterN32Premul(16, 16)
            let d = 8
            let pkm = new Uint8Array([
                0x50, 0x4B, 0x4D, 0x20, 0x31, 0x30, 0x00, 0x00, 0x00, 0x08, 0x00, 0x08, 0x00, 0x08, 0x00, 0x08,
                0x44, 0x06, 0x00, 0x94, 0x37, 0x77, 0xCF, 0xFF, 0x33, 0xBB, 0x5B, 0xFC, 0x88, 0x03, 0x88, 0x03,
                0xF8, 0x08, 0x00, 0x10, 0xCC, 0xFF, 0xCC, 0x00, 0x44, 0x60, 0x6B, 0x98, 0xEE, 0xEC, 0x00, 0xF3,
            ])
            const data = Data.makeFromBytes(pkm.buffer, 0, pkm.length)

            try {
                let image = Image.makeRasterFromCompressed(data, d, d, TextureCompressionType.ETC2_RGB8_UNORM)
                let canvas = surface.canvas
                canvas.clear(clearColor)
                let paint = Paint.make()
                canvas.drawImageRect(image, new Rect(0, 0, d.toFloat(), d.toFloat()), new Rect(0, 0, d.toFloat(), d.toFloat()), SamplingModeExt.linear(), paint, false)

                let pixels = surface.makeImageSnapshot().peekPixels_()
                if (pixels) {
                    Assert.notEqual(pixels.getColor(6, 6), clearColor)
                    Assert.equal(pixels.getColor(12, 12), clearColor)
                }
            } catch (err) {
                Assert.isFalse(checkSupportETC())
            }
        }

        test("can make from big PNG data") {
            let data = loadTestResource("image_big.png")
            measureCompressed("big PNG", data, 3648, 2736, TextureCompressionType.NONE)
        }

        test("can make raster from big compressed DXT1 data") {
            try {
                let data = loadTestResource("image_big_dxt1_rgb.dds")
                measureCompressed("big DXT1", data, 3648, 2736, TextureCompressionType.BC1_RGB8_UNORM)
            } catch (err) {
                Assert.isFalse(checkSupportBC1())
            }
        }

        test("can make raster from big compressed ETC data") {
            try {
                let data = loadTestResource("image_big.pkm")
                measureCompressed("big ETC1", data, 3648, 2736, TextureCompressionType.ETC2_RGB8_UNORM)
            } catch (err) {
                Assert.isFalse(checkSupportETC())
            }
        }
    }
}

function checkSupportETC(): boolean {
    return (Platform.os == OS.Android || Platform.os == OS.OpenHarmony || Platform.os == OS.Harmony)
}

function checkSupportBC1(): boolean {
    // BC1 (DXT1) is not supported on Android, OpenHarmony, Harmony, or Linux
    return (Platform.os != OS.Android && Platform.os != OS.OpenHarmony && Platform.os != OS.Harmony && Platform.os != OS.Linux)
}

function measureCompressed(description: string, data: Data, w: int, h: int, type: TextureCompressionType): void {
    const enablePerfTest = false

    let cnt = enablePerfTest ? 3 : 1
    let avrMakeImage = 0.0
    let avrDraw = 0.0

    for (let i = 0; i < cnt; i++) {
        let image: Image
        let surface = Surface.makeRasterN32Premul(w, h)
        let canvas = surface.canvas
        let timeMakeImage = 0.0
        let timeDraw = 0.0
        let startTime = 0.0 // performance.now() equivalent

        if (type == TextureCompressionType.NONE) {
            image = Image.makeFromEncoded(data.bytes(0, data.size))
        } else {
            image = Image.makeRasterFromCompressed(data, w, h, type)
        }
        // timeMakeImage = performance.now() - startTime
        avrMakeImage += timeMakeImage

        // startTime = performance.now()
        let paint = Paint.make()
        canvas.drawImageRect(image, new Rect(0, 0, w.toFloat(), h.toFloat()), new Rect(0, 0, w.toFloat(), h.toFloat()), SamplingModeExt.linear(), paint, false)
        // timeDraw = performance.now() - startTime
        avrDraw += timeDraw
    }
    avrMakeImage /= cnt
    avrDraw /= cnt
}

function drawAndCheckDummyImageColors(image: Image): void {
    const surface = Surface.makeRasterN32Premul(1, 1)
    const canvas = surface.canvas

    let paint = Paint.make()
    canvas.drawImageRect(image, new Rect(0, 0, 1, 1), new Rect(0, 0, 1, 1), SamplingModeExt.linear(), paint, false)

    const surfaceImage = surface.makeImageSnapshot()
    const pixels = surfaceImage.peekPixels_()
    if (!pixels) {
        Assert.fail("Failed to peek pixels")
    }
    Assert.equal(0, pixels.getColor(0, 0))
}

function drawAndCheckImageColors(image: Image): void {
    const diagonal: int[] = [
        0xff00ff00.toInt(),
        0xff00ff00.toInt(),
        0xffff0000.toInt(),
        0xffff0000.toInt(),
        0xff0000ff.toInt(),
        0xff0000ff.toInt(),
        0xffffff00.toInt(),
        0xff969696.toInt(),
        0xff969696.toInt(),
        0xff00ffff.toInt(),
        0xffff00ff.toInt(),
        0xffff00ff.toInt(),
        0xffffffff.toInt(),
        0xffffffff.toInt(),
        0xff000000.toInt(),
        0xff000000.toInt()
    ]

    const surface = Surface.makeRasterN32Premul(16, 16)
    const canvas = surface.canvas

    let paint = Paint.make()
    canvas.drawImage(image, 0, 0, paint)

    const surfaceImage = surface.makeImageSnapshot()
    const pixels = surfaceImage.peekPixels_()

    if (!pixels) {
        Assert.fail("Failed to peek pixels")
    }
    for (let x = 0; x < 16; x++) {
        const actualColor = pixels.getColor(x, x)
        const actualUnsigned = actualColor
        const expectedUnsigned = diagonal[x]

        Assert.equal(actualUnsigned, expectedUnsigned)
    }
}

function drawAndCheckModifiedImageColors(image: Image, bitmap: Bitmap): void {
    const diagonal: int[] = [
        0xff01ff01.toInt(),
        0xff01ff01.toInt(),
        0xffff0200.toInt(),
        0xffff0200.toInt(),
        0xff0001ff.toInt(),
        0xff0001ff.toInt(),
        0xffffff00.toInt(),
        0xff969696.toInt(),
        0xff969696.toInt(),
        0xff00ffff.toInt(),
        0xffff02ff.toInt(),
        0xffff02ff.toInt(),
        0xffffffff.toInt(),
        0xffffffff.toInt(),
        0xff000000.toInt(),
        0xff000000.toInt()
    ]
    for (let x = 0; x < 16; x++) {
        Assert.equal(bitmap.getColor(x, x), diagonal[x])
    }
    const surface = Surface.makeRasterN32Premul(16, 16)
    const canvas = surface.canvas

    let paint = Paint.make()
    canvas.drawImageRect(image, new Rect(0, 0, 16, 16), new Rect(0, 0, 16, 16), SamplingModeExt.linear(), paint, false)

    const surfaceImage = surface.makeImageSnapshot()
    const pixels = surfaceImage.peekPixels_()
    if (!pixels) {
        Assert.fail("Failed to peek pixels")
    }
    for (let x = 0; x < 16; x++) {
        Assert.equal(pixels.getColor(x, x), diagonal[x])
    }
}

function drawAndCheckPaintColors(paint: Paint): void {
    const diagonal: int[] = [
        0xff00ff00.toInt(),
        0xff00ff00.toInt(),
        0xffff0000.toInt(),
        0xffff0000.toInt(),
        0xff0000ff.toInt(),
        0xff0000ff.toInt(),
        0xffffff00.toInt(),
        0xff969696.toInt(),
        0xff969696.toInt(),
        0xff00ffff.toInt(),
        0xffff00ff.toInt(),
        0xffff00ff.toInt(),
        0xffffffff.toInt(),
        0xffffffff.toInt(),
        0xff000000.toInt(),
        0xff000000.toInt()
    ]
    const surface = Surface.makeRasterN32Premul(16, 16)
    const canvas = surface.canvas

    canvas.drawPaint(paint)

    const surfacePaint = surface.makeImageSnapshot()
    const pixels = surfacePaint.peekPixels_()
    if (!pixels) {
        Assert.fail("Failed to peek pixels")
    }
    for (let x = 0; x < 16; x++) {
        Assert.equal(pixels.getColor(x, x), diagonal[x])
    }
}

// Helper functions for color manipulation
function rgbColor(r: byte, g: byte, b: byte, a?: byte): int {
    let alpha: int = (a ?? 0xFF.toByte()).toInt()
    let red: int = r.toInt()
    let green: int = g.toInt()
    let blue: int = b.toInt()
    return ((alpha & 0xFF) << 24
        | (red & 0xFF) << 16
        | (green & 0xFF) << 8
        | (blue & 0xFF) << 0).toInt()
}

function getRed(argb: int): byte {
    return ((argb >>> 16) & 0xFF).toByte()
}

function getGreen(argb: int): byte {
    return ((argb >>> 8) & 0xFF).toByte()
}

function getBlue(argb: int): byte {
    return ((argb >>> 0) & 0xFF).toByte()
}


