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
    Bitmap,
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    ColorType,
    ContentChangeMode,
    Data,
    DirectContext,
    ImageInfo,
    IRect,
    Paint,
    PaintMode,
    Pixmap,
    Surface,
    SurfaceOrigin,
    SurfaceProps
} from "arktsx.graphics"
import {
    computeByteSize_,
    minRowBytes,
    peekPixels_,
    ColorTypeExt,
    ImageInfoExt,
    SurfacePropsExt,
} from "./test-utils"

function toUnsigned(value: int): int {
    return value >>> 0
}

function checkPixels(surface: Surface, width: int, height: int, x: int[], y: int[], colors: int[]): void {
    let pixels = surface.makeImageSnapshot().peekPixels_()
    if (!pixels) {
        Assert.fail("Failed to peek pixels")
        return
    }
    Assert.equal(pixels.info.width, width)
    Assert.equal(pixels.info.height, height)
    for (let i = 0; i < colors.length; i++) {
        Assert.equal(toUnsigned(pixels.getColor(x[i], y[i])), colors[i], `iter=${i}`)
    }
}

export function main(): void {
    suite("Surface") {
        test("Can be created with makeRasterDirect") {
            let imageInfo = new ImageInfo(new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), 3, 4)
            let storageLength = imageInfo.computeByteSize_(imageInfo.minRowBytes)
            Assert.equal(storageLength, 48)
            let storage = new Uint8Array(storageLength)
            storage[0] = 0xdd
            storage[1] = 0xcc
            storage[2] = 0xbb
            storage[3] = 0xaa
            storage[36] = 0x01
            storage[37] = 0x02
            storage[38] = 0x03
            storage[39] = 0xff
            storage[44] = 0xf1
            storage[45] = 0xf2
            storage[46] = 0xf3
            storage[47] = 0xff
            let data = Data.makeFromBytes(storage.buffer, 0, storageLength)
            let surface = Surface.makeRasterDirect(imageInfo, data, imageInfo.minRowBytes, SurfacePropsExt.Default)
            Assert.isNotNull(surface)
            checkPixels(
                surface, 3, 4,
                [0, 0, 2, 2],
                [0, 3, 2, 3],
                [0xaaddccbb.toInt(), 0xff010203.toInt(), 0x00000000.toInt(), 0xfff1f2f3.toInt()]
            )
            let getByte = (): int => {
                let bytes = new Uint8Array(data.bytes(0, 1))
                return bytes[0].toInt()
            }
            Assert.equal(getByte(), 0xdd)
            surface.canvas.clear(0xff123456.toInt())
            let pixmap = surface.peekPixels()
            Assert.equal(getByte(), 0x12)
            surface.canvas.clear(0)
            surface.flush()
            if (!pixmap) {
                Assert.fail("No pixmap")
                return
            }
            Assert.equal(toUnsigned(pixmap.getColor(0, 0)), 0)
            Assert.equal(getByte(), 0)

            imageInfo = new ImageInfo(new ColorInfo(ColorType.ARGB_4444, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()), 5, 2)
            storageLength = imageInfo.computeByteSize_(imageInfo.minRowBytes)
            Assert.equal(storageLength, 20)
            storage = new Uint8Array(storageLength)
            storage[0] = 0xae
            storage[1] = 0xcb
            storage[16] = 0x3f
            storage[17] = 0x12
            storage[18] = 0x6f
            storage[19] = 0x45
            checkPixels(
                Surface.makeRasterDirect(imageInfo, Data.makeFromBytes(storage.buffer, 0, storageLength), imageInfo.minRowBytes, SurfacePropsExt.Default),
                5, 2,
                [0, 1, 3, 4],
                [0, 1, 1, 1],
                [0xeedbc8b6.toInt(), 0x00000000.toInt(), 0xff112233.toInt(), 0xff445566.toInt()]
            )
        }

        test("Can be created with makeRasterDirectWithPixmap") {
            let imageInfo = new ImageInfo(new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), 3, 4)
            let storageLength = imageInfo.computeByteSize_(imageInfo.minRowBytes)
            Assert.equal(storageLength, 48)
            let storage = new Uint8Array(storageLength)
            storage[0] = 0xdd
            storage[1] = 0xcc
            storage[2] = 0xbb
            storage[3] = 0xaa
            storage[36] = 0x01
            storage[37] = 0x02
            storage[38] = 0x03
            storage[39] = 0xff
            storage[44] = 0xf1
            storage[45] = 0xf2
            storage[46] = 0xf3
            storage[47] = 0xff
            let pixmap = Pixmap.make(imageInfo.width, imageInfo.height, imageInfo.colorInfo.colorType, imageInfo.colorInfo.alphaType, imageInfo.colorInfo.colorSpace, storage.buffer, imageInfo.minRowBytes)
            let surface = Surface.makeRasterDirectWithPixmap(pixmap, SurfacePropsExt.Default)
            Assert.isNotNull(surface)
            checkPixels(
                surface, 3, 4,
                [0, 0, 2, 2],
                [0, 3, 2, 3],
                [0xaaddccbb.toInt(), 0xff010203.toInt(), 0x00000000.toInt(), 0xfff1f2f3.toInt()]
            )

            imageInfo = new ImageInfo(new ColorInfo(ColorType.ARGB_4444, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()), 5, 2)
            storageLength = imageInfo.computeByteSize_(imageInfo.minRowBytes)
            Assert.equal(storageLength, 20)
            storage = new Uint8Array(storageLength)
            storage[0] = 0xae
            storage[1] = 0xcb
            storage[16] = 0x3f
            storage[17] = 0x12
            storage[18] = 0x6f
            storage[19] = 0x45
            pixmap = Pixmap.make(imageInfo.width, imageInfo.height, imageInfo.colorInfo.colorType, imageInfo.colorInfo.alphaType, imageInfo.colorInfo.colorSpace, storage.buffer, imageInfo.minRowBytes)
            checkPixels(
                Surface.makeRasterDirectWithPixmap(pixmap, SurfacePropsExt.Default),
                5, 2,
                [0, 1, 3, 4],
                [0, 1, 1, 1],
                [0xeedbc8b6.toInt(), 0x00000000.toInt(), 0xff112233.toInt(), 0xff445566.toInt()]
            )
        }

        test("Can be created with makeRaster") {
            let imageInfo = new ImageInfo(new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()), 4, 5)
            let surface = Surface.makeRaster(imageInfo, imageInfo.computeByteSize_(imageInfo.minRowBytes), SurfacePropsExt.Default)
            Assert.isNotNull(surface)
            let paint = Paint.make()
            paint.mode = PaintMode.FILL
            paint.color = 0x7faabbcc.toInt()
            surface.canvas.drawRect(1, 1, 3, 4, paint)
            checkPixels(
                surface, 4, 5,
                [0, 1, 2, 3],
                [0, 1, 2, 3],
                [0x00000000.toInt(), 0x7fabbbcd.toInt(), 0x7fabbbcd.toInt(), 0x00000000.toInt()]
            )

            imageInfo = new ImageInfo(new ColorInfo(ColorType.ARGB_4444, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()), 5, 4)
            surface = Surface.makeRaster(imageInfo, imageInfo.computeByteSize_(imageInfo.minRowBytes), undefined)
            Assert.isNotNull(surface)
            surface.canvas.drawRect(1, 1, 4, 3, paint)
            checkPixels(
                surface, 5, 4,
                [0, 1, 2, 3],
                [0, 1, 2, 3],
                [0x00000000.toInt(), 0x77555566.toInt(), 0x77555566.toInt(), 0x00000000.toInt()]
            )
        }

        test("Can be created with makeRasterN32Premul") {
            let check = (w: int, h: int): void => {
                let surface = Surface.makeRasterN32Premul(w, h)
                Assert.isNotNull(surface)
                let paint = Paint.make()
                paint.mode = PaintMode.FILL
                paint.color = 0x7faabbcc.toInt()
                surface.canvas.drawRect(1, 1, w - 1, h - 1, paint)
                let diagonal: int[] = []
                let minDim = Math.min(w, h)
                for (let i = 0; i < minDim; i++) {
                    diagonal.push(i)
                }
                let colors: int[] = []
                for (let i = 0; i < diagonal.length - 1; i++) {
                    colors.push(0x7fabbbcd.toInt())
                }
                colors[0] = 0x00000000.toInt()
                colors.push(0x00000000.toInt())
                checkPixels(surface, w, h, diagonal, diagonal, colors)
            }
            check(4, 5)
            check(15, 10)
        }

        test("Can be created with makeRenderTarget") {
            let check = (width: int, height: int, alphaType: ColorAlphaType,
                budgeted: boolean, sampleCount: int,
                surfaceOrigin: SurfaceOrigin, surfaceProps: SurfaceProps | undefined,
                shouldCreateWithMips: boolean): void => {
                let imageInfo = ImageInfoExt.makeN32(width, height, alphaType)
                let surface = Surface.makeRenderTarget(
                    DirectContext.makeMock(), budgeted, imageInfo, sampleCount,
                    surfaceOrigin, surfaceProps, shouldCreateWithMips
                )
                Assert.isNotNull(surface)
                let info = surface.makeImageSnapshot().imageInfo
                Assert.equal(surface.width, width)
                Assert.equal(surface.height, height)
                Assert.equal(info.width, width)
                Assert.equal(info.height, height)
                Assert.equal(info.colorInfo.alphaType, alphaType)
            }
            check(16, 8, ColorAlphaType.OPAQUE, false, 0, SurfaceOrigin.TOP_LEFT, undefined, false)
            check(10, 20, ColorAlphaType.PREMUL, true, 1, SurfaceOrigin.BOTTOM_LEFT, SurfacePropsExt.Default, true)
        }

        test("Can be created with makeNull") {
            let check = (w: int, h: int): void => {
                let surface = Surface.makeNull(w, h)
                Assert.equal(surface.width, w)
                Assert.equal(surface.height, h)
                // makeImageSnapshot should throw for null surfaces
                try {
                    surface.makeImageSnapshot()
                    Assert.fail("Should have thrown")
                } catch (e) {
                    // Expected
                }
            }
            check(20, 10)
            check(5, 15)
        }

        test("Checking info") {
            let check = (w: int, h: int): void => {
                let imageInfo = new ImageInfo(new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()), w, h)
                let surface = Surface.makeRaster(imageInfo, imageInfo.minRowBytes, undefined)
                // width
                Assert.equal(surface.width, w)
                // height
                Assert.equal(surface.height, h)
                // generationId
                // Checking that all ID are unique.
                let surfaceArr: Surface[] = []
                for (let i = 0; i < 20; i++) {
                    surfaceArr.push(Surface.makeRasterN32Premul(w, h))
                }
                let idSet = new Set<int>()
                for (let s of surfaceArr) {
                    idSet.add(s.generationId())
                }
                Assert.equal(idSet.size, surfaceArr.length)
                // notifyContentWillChange
                let id = surface.generationId()
                surface.notifyContentWillChange(ContentChangeMode.DISCARD)
                Assert.notEqual(surface.generationId(), id)
                // imageInfo
                let info = surface.imageInfo
                Assert.equal(info.width, w)
                Assert.equal(info.height, h)
                Assert.equal(info.colorInfo.alphaType, ColorAlphaType.PREMUL)
                Assert.equal(info.colorInfo.colorType, ColorType.RGBA_8888)
                // unique
                Assert.isTrue(surface.unique)
            }
            check(32, 64)
            check(50, 5)
        }

        test("Checking canvas") {
            let check = (w: int, h: int): void => {
                let surface = Surface.makeRasterN32Premul(w, h)
                // canvas.
                // The pixels are checking on the next step (makeImageSnapshot).
                let canvas = surface.canvas
                let frontColor = 0xffabcdef.toInt()
                let backColor = 0xff123456.toInt()
                let paint = Paint.make()
                paint.mode = PaintMode.FILL
                paint.color = frontColor
                canvas.clear(backColor)
                canvas.drawRect(1, 1, w - 1, h - 1, paint)
                // makeImageSnapshot
                let pixels = surface.makeImageSnapshot().peekPixels_()
                if (!pixels) {
                    Assert.fail("No pixels")
                    return
                }
                Assert.equal(pixels.info.width, w)
                Assert.equal(pixels.info.height, h)
                Assert.equal(toUnsigned(pixels.getColor(0, 0)), backColor)
                Assert.equal(toUnsigned(pixels.getColor(1, 1)), frontColor)
                Assert.equal(toUnsigned(pixels.getColor(w - 1, h - 1)), backColor)
                // makeImageSnapshotR
                pixels = surface.makeImageSnapshotR(new IRect(1, 1, w - 1, h - 1)).peekPixels_()
                if (!pixels) {
                    Assert.fail("No pixels from rect")
                    return
                }
                Assert.equal(pixels.info.width, w - 2)
                Assert.equal(pixels.info.height, h - 2)
                Assert.equal(toUnsigned(pixels.getColor(0, 0)), frontColor)
                Assert.equal(toUnsigned(pixels.getColor(w - 3, h - 3)), frontColor)
            }
            check(20, 10)
            check(5, 15)
        }

        test("Checking pixels reading/writing") {
            let check = (w: int, h: int): void => {
                let surface = Surface.makeRasterN32Premul(w, h)
                // readPixelsToPixmap
                let pixmapNull = Pixmap.makeNull()
                Assert.isFalse(surface.readPixelsToPixmap(pixmapNull, 0, 0))
                let imageInfo = surface.imageInfo
                let storage = new Uint8Array(imageInfo.computeByteSize_(imageInfo.minRowBytes))
                let pixmap = Pixmap.make(imageInfo.width, imageInfo.height, imageInfo.colorInfo.colorType, imageInfo.colorInfo.alphaType, imageInfo.colorInfo.colorSpace, storage.buffer, imageInfo.minRowBytes)
                let color1 = 0xff123456.toInt()
                surface.canvas.clear(color1)
                Assert.isTrue(surface.readPixelsToPixmap(pixmap, 0, 0))
                Assert.equal(toUnsigned(pixmap.getColor(0, 0)), color1)
                Assert.equal(toUnsigned(pixmap.getColor(w - 1, h - 1)), color1)
                // readPixels
                let color2 = 0xffabcdef.toInt()
                surface.canvas.clear(color2)
                let bitmap = Bitmap.make()
                Assert.isFalse(surface.readPixels(bitmap, 0, 0))
                bitmap.allocPixelsRowBytes(imageInfo, imageInfo.minRowBytes)
                Assert.isTrue(surface.readPixels(bitmap, 0, 0))
                Assert.equal(toUnsigned(bitmap.getColor(0, 0)), color2)
                Assert.equal(toUnsigned(bitmap.getColor(w - 1, h - 1)), color2)
                // writePixelsFromPixmap
                surface.canvas.clear(0)
                surface.writePixelsFromPixmap(pixmap, 0, 0)
                checkPixels(
                    surface, w, h, [0, 1, w - 2, w - 1], [0, 1, h - 2, h - 1],
                    [color1, color1, color1, color1]
                )
                // writePixels
                surface.canvas.clear(0)
                surface.writePixels(bitmap, 0, 0)
                checkPixels(
                    surface, w, h, [0, 1, w - 2, w - 1], [0, 1, h - 2, h - 1],
                    [color2, color2, color2, color2]
                )
                // peekPixels
                let pixmap2 = surface.peekPixels()
                if (!pixmap2) {
                    Assert.fail("No pixmap2")
                    return
                }
                Assert.equal(toUnsigned(pixmap2.getColor(0, 0)), color2)
                Assert.equal(toUnsigned(pixmap2.getColor(w - 1, h - 1)), color2)
            }
            check(16, 8)
            check(20, 5)
        }

        test("Can copy") {
            let check = (w: int, h: int): void => {
                let imageInfo = new ImageInfo(new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.PREMUL, ColorSpace.makeSRGB()), w, h)
                let surface = Surface.makeRaster(imageInfo, imageInfo.minRowBytes, undefined)
                surface.canvas.clear(0xffffffff.toInt())
                let surfaceCopy1 = surface.makeSurface(w - 1, h - 1)
                let info = surfaceCopy1.imageInfo
                Assert.equal(info.width, w - 1)
                Assert.equal(info.height, h - 1)
                Assert.equal(info.colorInfo.alphaType, ColorAlphaType.PREMUL)
                Assert.equal(info.colorInfo.colorType, ColorType.RGBA_8888)
                let surfaceCopy2 = surface.makeSurfaceI(ImageInfoExt.makeN32(w - 2, h - 2, ColorAlphaType.OPAQUE))
                info = surfaceCopy2.imageInfo
                Assert.equal(info.width, w - 2)
                Assert.equal(info.height, h - 2)
                Assert.equal(info.colorInfo.alphaType, ColorAlphaType.OPAQUE)
                Assert.equal(info.colorInfo.colorType, ColorType.RGBA_8888)
            }
            check(10, 20)
            check(15, 5)
        }

        test("Can draw") {
            let check = (w: int, h: int): void => {
                let surface1 = Surface.makeRasterN32Premul(w, h)
                surface1.canvas.clear(0xffff0000.toInt())
                let surface2 = Surface.makeRasterN32Premul(Math.trunc(w / 2).toInt(), Math.trunc(h / 2).toInt())
                surface2.canvas.clear(0xff00ff00.toInt())
                surface2.draw(surface1.canvas, 1, 1, Paint.make())
                checkPixels(
                    surface1, w, h,
                    [0, 1, Math.trunc(w / 2).toInt(), w - 1],
                    [0, 1, Math.trunc(h / 2).toInt(), h - 1],
                    [0xffff0000.toInt(), 0xff00ff00.toInt(), 0xff00ff00.toInt(), 0xffff0000.toInt()]
                )
            }
            check(10, 20)
            check(6, 6)
        }

        test("Can peekPixels") {
            let surface = Surface.makeRasterN32Premul(10, 10)
            surface.canvas.clear(0xff123456.toInt())
            let pixmap = surface.peekPixels()
            Assert.isDefined(pixmap)
            Assert.equal(pixmap!.info.width, 10)
            Assert.equal(pixmap!.info.height, 10)
            Assert.equal(toUnsigned(pixmap!.getColor(0, 0)), 0xff123456.toInt())
        }
    }
}
