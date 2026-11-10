/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { Pixmap, ImageInfo, ColorInfo, ColorType, ColorAlphaType, ColorSpace, IRect } from "arktsx.graphics"
import { bytesPerPixel, computeByteSize_, assertBufferEqualArray, minRowBytes } from "./test-utils"

interface PixmapInfo {
    pixmap: Pixmap
    imageInfo: ImageInfo
    pixelBytes: Uint8Array
    rowSize: int
}

function createGrayPixels(width: int, height: int): Uint8Array {
    let pixelBytes = new Uint8Array(width * height)
    pixelBytes.fill(127)
    for (let i = 0; i < width; i++) {
        pixelBytes[i] = 10
    }
    for (let i = width; i < 2 * width; i++) {
        pixelBytes[i] = 50
    }
    return pixelBytes
}

function createGrayImageInfo(width: int, height: int, colorSpace: ColorSpace | undefined = undefined): ImageInfo {
    if (!colorSpace) {
        colorSpace = ColorSpace.makeSRGB()
    }
    let colorInfo = new ColorInfo(ColorType.GRAY_8, ColorAlphaType.OPAQUE, colorSpace)
    return new ImageInfo(colorInfo, width, height)
}

function createGrayPixmap(width: int = 5, height: int = 5, colorSpace: ColorSpace | undefined = undefined): PixmapInfo {
    if (!colorSpace) {
        colorSpace = ColorSpace.makeSRGB()
    }
    let imageInfo = createGrayImageInfo(width, height, colorSpace)
    let pixelBytes = createGrayPixels(width, height)
    let rowSize = width * bytesPerPixel(ColorType.GRAY_8)
    let pixmap = Pixmap.make(width, height, ColorType.GRAY_8, ColorAlphaType.OPAQUE, colorSpace, pixelBytes.buffer, rowSize)
    return { pixmap, imageInfo, pixelBytes, rowSize }
}

function createRGBAPixels(width: int, height: int): Uint8Array {
    let pixelBytes = new Uint8Array(width * height * 4)
    let view = new Uint32Array(pixelBytes.buffer)
    for (let i = 0; i < view.length; i++) {
        view[i] = 0xFFCCBBAA
    }
    return pixelBytes
}

function createRGBAImageInfo(width: int, height: int, colorSpace: ColorSpace | undefined = undefined): ImageInfo {
    if (!colorSpace) {
        colorSpace = ColorSpace.makeSRGB()
    }
    let colorInfo = new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.PREMUL, colorSpace)
    return new ImageInfo(colorInfo, width, height)
}

export function main(): void {
    suite("Pixmap") {
        test("Default pixmap") {
            let pixmap = Pixmap.makeNull()
            let imageInfo = pixmap.info
            Assert.equal(imageInfo.width, 0)
            Assert.equal(imageInfo.height, 0)
            Assert.equal(imageInfo.colorInfo.colorType, ColorType.UNKNOWN)
            Assert.equal(imageInfo.colorInfo.alphaType, ColorAlphaType.UNKNOWN)
            Assert.equal(pixmap.rowBytes, 0)
            Assert.equal(pixmap.rowBytesAsPixels, 0)
            Assert.equal(pixmap.computeByteSize(), 0)
            Assert.isFalse(pixmap.computeIsOpaque())
        }

        test("Make pixmap") {
            let width = 5
            let height = 3
            let colorSpace = ColorSpace.makeSRGB()
            let pixelBytes = createGrayPixels(width, height)
            let rowSize = width * bytesPerPixel(ColorType.GRAY_8)
            let fullSize = rowSize * height
            let pixmap = Pixmap.make(width, height, ColorType.GRAY_8, ColorAlphaType.OPAQUE, colorSpace, pixelBytes.buffer, rowSize)
            let imageInfo = pixmap.info
            Assert.equal(imageInfo.width, width)
            Assert.equal(imageInfo.height, height)
            Assert.equal(imageInfo.colorInfo.colorType, ColorType.GRAY_8)
            Assert.equal(imageInfo.colorInfo.alphaType, ColorAlphaType.OPAQUE)
            Assert.equal(pixmap.rowBytes, rowSize)
            Assert.equal(pixmap.rowBytesAsPixels, width)
            Assert.equal(pixmap.computeByteSize(), fullSize)
            Assert.isTrue(pixmap.computeIsOpaque())
        }

        test("Make pixmap with ImageInfo") {
            let width = 5
            let height = 3
            let colorSpace = ColorSpace.makeSRGB()
            let info = createGrayPixmap(width, height, colorSpace)
            let pixmap = info.pixmap
            let fromImageInfo = info.imageInfo
            let rowSize = info.rowSize
            Assert.equal(bytesPerPixel(fromImageInfo.colorInfo.colorType), bytesPerPixel(ColorType.GRAY_8))
            let imageInfo = pixmap.info
            Assert.equal(imageInfo.width, width)
            Assert.equal(imageInfo.height, height)
            Assert.equal(imageInfo.colorInfo.colorType, ColorType.GRAY_8)
            Assert.equal(imageInfo.colorInfo.alphaType, ColorAlphaType.OPAQUE)
            Assert.equal(pixmap.rowBytes, rowSize)
            Assert.equal(pixmap.rowBytesAsPixels, width)
            Assert.isTrue(pixmap.computeIsOpaque())
        }

        test("Check pixmap pixels") {
            let width = 5
            let height = 3
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let pixelBytes = info.pixelBytes
            for (let i = 0; i < height; i++) {
                for (let j = 0; j < width; j++) {
                    let gray = pixelBytes[i * width + j]
                    let color = pixmap.getColor(j, i)
                    Assert.isDefined(color)
                }
            }
        }

        test("Reset pixmap") {
            let info = createGrayPixmap(5, 5)
            let pixmap = info.pixmap
            pixmap.reset()
            Assert.equal(pixmap.info.width, 0)
            Assert.equal(pixmap.info.height, 0)
            Assert.equal(pixmap.info.colorInfo.colorType, ColorType.UNKNOWN)
            Assert.equal(pixmap.info.colorInfo.alphaType, ColorAlphaType.UNKNOWN)
            Assert.equal(pixmap.rowBytes, 0)
            Assert.equal(pixmap.rowBytesAsPixels, 0)
            Assert.equal(pixmap.computeByteSize(), 0)
        }

        test("Reset pixmap with info") {
            let info = createGrayPixmap(5, 5)
            let pixmap = info.pixmap

            let imageInfo = createRGBAImageInfo(3, 3)
            let pixelBytes = createRGBAPixels(3, 3)
            pixmap.resetWithInfo(imageInfo, pixelBytes.buffer, 3 * bytesPerPixel(ColorType.RGBA_8888))

            Assert.equal(pixmap.info.width, 3)
            Assert.equal(pixmap.info.height, 3)
            Assert.equal(pixmap.info.colorInfo.colorType, ColorType.RGBA_8888)
            Assert.equal(pixmap.rowBytes, 3 * bytesPerPixel(ColorType.RGBA_8888))
            Assert.equal(pixmap.rowBytesAsPixels, 3)
        }

        test("Extract subset") {
            let width = 6
            let height = 3
            let rect = new IRect(2, 1, width, height)
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let subset = Pixmap.makeNull()

            Assert.isTrue(pixmap.extractSubset(subset, rect))
            Assert.equal(subset.info.width, 4)
            Assert.equal(subset.info.height, 2)
            Assert.equal(subset.info.colorInfo.colorType, ColorType.GRAY_8)
            Assert.equal(subset.info.colorInfo.alphaType, ColorAlphaType.OPAQUE)
        }

        test("Extract subset out of bounds") {
            let info = createGrayPixmap(6, 3)
            let pixmap = info.pixmap
            let subset = Pixmap.makeNull()
            let rectOutOfBounds = new IRect(10, 10, 20, 20)

            Assert.isFalse(pixmap.extractSubset(subset, rectOutOfBounds))
        }

        test("Compute byte size") {
            let width = 6
            let height = 4
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let imageInfo = info.imageInfo
            let rowSize = info.rowSize
            let expectedSize = imageInfo.computeByteSize_(rowSize)

            Assert.equal(pixmap.computeByteSize(), expectedSize)
        }

        test("Read pixels to array") {
            let width = 6
            let height = 3
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let rgbaImageInfo = createRGBAImageInfo(width, height)
            let bytesRGBA = createRGBAPixels(width, height)

            Assert.isTrue(pixmap.readPixels(rgbaImageInfo, bytesRGBA.buffer, width * bytesPerPixel(ColorType.RGBA_8888)))
        }

        test("Read pixels from point") {
            let width = 6
            let height = 3
            let srcX = 2
            let srcY = 1
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap

            let widthFromPoint = width - srcX
            let heightFromPoint = height - srcY
            let rgbaInfo = createRGBAImageInfo(widthFromPoint, heightFromPoint)
            let bytesRGBA = createRGBAPixels(widthFromPoint, heightFromPoint)

            Assert.isTrue(pixmap.readPixelsFromPoint(rgbaInfo, bytesRGBA.buffer, widthFromPoint * bytesPerPixel(ColorType.RGBA_8888), srcX, srcY))
        }

        test("Erase pixmap") {
            let width = 6
            let height = 4
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let color = 0xFFAAAAAA.toInt()

            Assert.isTrue(pixmap.erase(color))
            for (let i = 0; i < height; i++) {
                for (let j = 0; j < width; j++) {
                    Assert.equal(pixmap.getColor(j, i), color)
                }
            }
        }

        test("Erase subset") {
            let width = 6
            let height = 4
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let color = 0xFFAAAAAA.toInt()
            pixmap.erase(color)

            let rect = new IRect(2, 1, 4, 3)
            let colorSub = 0xFFEEEEEE.toInt()

            Assert.isTrue(pixmap.eraseSubset(colorSub, rect))
        }

        test("Erase subset out of bounds") {
            let width = 6
            let height = 4
            let info = createGrayPixmap(width, height)
            let pixmap = info.pixmap
            let rectOutOfBounds = new IRect(10, 1, 15, 3)
            let colorSub = 0xFFEEEEEE.toInt()

            Assert.isFalse(pixmap.eraseSubset(colorSub, rectOutOfBounds))
        }

        test("Get alpha") {
            let info = createGrayPixmap(5, 5)
            let pixmap = info.pixmap
            let alpha = pixmap.getAlphaF(2, 2)
            Assert.isDefined(alpha)
        }

        test("Get address at") {
            let info = createGrayPixmap(5, 5)
            let pixmap = info.pixmap
            let addr = pixmap.getAddrAt(2, 2)
            Assert.isDefined(addr)
        }
    }
}
