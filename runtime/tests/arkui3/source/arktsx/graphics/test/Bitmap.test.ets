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

import { Assert, suite, test, Async } from "@koalaui/harness"
import {
    Bitmap,
    Color4f,
    ColorAlphaType,
    ColorType,
    Data,
    FilterTileMode,
    ImageInfo,
    Paint,
    PixelRef,
    SamplingMode,
    SamplingModeKind,
    FilterMode,
    MipmapMode,
    Surface,
    IRect,
    IPoint,
    Matrix33
} from "arktsx.graphics"
import {
    Color4fExt,
    ImageInfoExt,
    PixmapExt,
    computeByteSize,
    minRowBytes,
    toUnsigned
} from "arktsx.graphics/extensions"
import {
    assertBufferEqualArray,
    assertCloseTo,
    peekPixels_,
} from "./test-utils"

class Info {
    w: int = 10
    h: int = 5
    ct: ColorType = ColorType.RGBA_8888
    cat: ColorAlphaType = ColorAlphaType.OPAQUE
    row?: int
}

function getInfo(i?: Info): Info {
    return i ?? new Info()
}

function makeImageInfo(w: int, h: int, ct: ColorType, cat: ColorAlphaType): ImageInfo {
    return ImageInfoExt.make(w, h, ct, cat)
}

function makeInfo(i?: Info): ImageInfo {
    const info = getInfo(i)
    return makeImageInfo(info.w, info.h, info.ct, info.cat)
}

class BitmapData {
    bitmap: Bitmap
    data: Data
    constructor(bitmap: Bitmap, data: Data) {
        this.bitmap = bitmap
        this.data = data
    }
}

function makeBitmapData(i?: Info): BitmapData {
    const bitmap = Bitmap.make()
    const info = makeInfo(i)
    const row = i?.row ?? info.minRowBytes()
    const data = Data.makeZeroInitialized(info.computeByteSize(row))
    bitmap.installPixels(info, data, row)
    return new BitmapData(bitmap, data)
}

function makeBitmap(i?: Info): Bitmap {
    return makeBitmapData(i).bitmap
}

function makeFill(): Bitmap {
    const bitmap = makeBitmap()
    bitmap.eraseColor(0xff000000.toInt())
    bitmap.erase(0xff123456.toInt(), new IRect(0, 0, 3, 2))
    bitmap.erase(0xffabcdef.toInt(), new IRect(3, 2, 10, 5))
    return bitmap
}

function checkBitmapInfo(bitmap: Bitmap, i?: Info) {
    const info = getInfo(i)
    const imageInfo = bitmap.imageInfo
    Assert.equal(imageInfo.width, info.w)
    Assert.equal(imageInfo.height, info.h)
    // @SuppressWarnings("redundant-non-null-assertion")
    Assert.equal(imageInfo.colorInfo!.colorType, info.ct)
    // @SuppressWarnings("redundant-non-null-assertion")
    Assert.equal(imageInfo.colorInfo!.alphaType, info.cat)
    if (i?.row === undefined) {
        Assert.isTrue(bitmap.rowBytes >= imageInfo.minRowBytes())
    } else {
        Assert.equal(bitmap.rowBytes, i.row!)
    }
}

function assertRectEqual(r1: IRect, r2: IRect) {
    Assert.equal(r1.left, r2.left)
    Assert.equal(r1.top, r2.top)
    Assert.equal(r1.right, r2.right)
    Assert.equal(r1.bottom, r2.bottom)
}

function assertPointEqual(p1: IPoint, p2: IPoint) {
    Assert.equal(p1.x, p2.x)
    Assert.equal(p1.y, p2.y)
}

function makeFromColor(c: int): Color4f {
    return Color4fExt.makeFromColor(c)
}

function goodBytes(this: Data, offset: int, length: int): ArrayBuffer {
    return this.bytes(offset, length)
}

export function testBitmapAsync(): void {
    suite("Bitmap-async") {
        Async.test("Colors can be changed", async () => {
             const checkErase = (w: int, h: int, ct: ColorType, samples: int[]) => {
                const bitmap = Bitmap.make()

                const info = makeImageInfo(w, h, ct, ColorAlphaType.OPAQUE)
                const rowBytes = info.minRowBytes()
                const data = Data.makeZeroInitialized(info.computeByteSize(rowBytes))

                const pixelsInstalled = bitmap.installPixels(info, data, rowBytes)
                Assert.isTrue(pixelsInstalled)

                // eraseColor
                bitmap.eraseColor(0xff123456.toInt())
                let bytes = new Uint8Array(data.goodBytes(0, data.size))
                for (let i = 0; i < bytes.length; ++i) {
                    Assert.equal(bytes[i], samples[i % samples.length])
                }

                // erase
                bitmap.erase(0, new IRect(0, 0, w, h))
                bytes = new Uint8Array(data.goodBytes(0, data.size))
                for (let i = 0; i < bytes.length; ++i) {
                    Assert.equal(bytes[i], 0)
                }
                bitmap.erase(0xff123456.toInt(), new IRect(1, 1, w - 1, h - 1))
                bytes = new Uint8Array(data.goodBytes(0, data.size))
                const zeroSamples = new Uint8Array(samples.length)
                for (let y = 0; y < h; ++y) {
                    for (let x = 0; x < w; ++x) {
                        const idx = y * rowBytes + x * samples.length
                        const color = (x > 0 && x < w - 1 && y > 0 && y < h - 1) ?
                            new Uint8Array(samples.map((s: int): number => s.toDouble())) : zeroSamples
                        for (let i = 0; i < samples.length; ++i) {
                            Assert.equal(bytes[idx + i], color[i])
                        }
                    }
                }
            }

            checkErase(10, 5, ColorType.RGBA_8888, [0x12, 0x34, 0x56, 0xff])
            checkErase(8, 16, ColorType.ARGB_4444, [0x5f, 0x13])

            const checkColor = (w: int, h: int, ct: ColorType, samples: int[]) => {
                const bitmap = Bitmap.make()
                const info = makeImageInfo(w, h, ct, ColorAlphaType.OPAQUE)
                Assert.isTrue(bitmap.allocPixelsRowBytes(info, info.minRowBytes()))
                bitmap.eraseColor(0xff123456.toInt())
                bitmap.erase(0x70abcdef.toInt(), new IRect(1, 1, w, h))
                // getColor
                Assert.equal(toUnsigned(bitmap.getColor(0, 0)), samples[0])
                Assert.equal(toUnsigned(bitmap.getColor(w - 1, h - 1)), samples[1])

                // getAlphaf
                assertCloseTo(bitmap.getAlphaf(0, 0), makeFromColor(samples[0]).a, 0.001)
                assertCloseTo(bitmap.getAlphaf(w - 1, h - 1), makeFromColor(samples[1]).a, 0.001)
            }
            checkColor(10, 5, ColorType.RGBA_8888, [0xff123456.toInt(), 0x704b5a69.toInt()])
            checkColor(8, 16, ColorType.ARGB_4444, [0xff113355.toInt(), 0x77445566.toInt()])
        })
    }
}

export function main(): void {
    suite("Bitmap") {
        test("Can be created") {
            // make
            const bitmap = Bitmap.make()
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(bitmap instanceof Bitmap)
            const info = bitmap.imageInfo
            Assert.equal(info.width, 0)
            Assert.equal(info.height, 0)
            Assert.equal(info.colorInfo.colorType, ColorType.UNKNOWN)
            Assert.equal(info.colorInfo.alphaType, ColorAlphaType.UNKNOWN)
            Assert.equal(bitmap.rowBytesAsPixels, 0)
            Assert.isTrue(bitmap.isNull)
            Assert.equal(bitmap.rowBytes, 0)
            Assert.isFalse(bitmap.isReadyToDraw)
        }

        test("Can be cloned") {
            const bitmap = Bitmap.make()
            let info = makeImageInfo(256, 128, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
            const rowBytes = info.minRowBytes()
            const data = Data.makeZeroInitialized(info.computeByteSize(rowBytes))
            bitmap.installPixels(info, data, rowBytes)
            data.copyBytes(new Uint8Array([0xf1, 0xf2, 0xf3, 0xf4]).buffer, 0)
            // makeClone
            const clone = bitmap.makeClone()
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(clone instanceof Bitmap)
            info = clone.imageInfo
            Assert.equal(info.width, 256)
            Assert.equal(info.height, 128)
            Assert.equal(info.colorInfo.colorType, ColorType.RGBA_8888)
            Assert.equal(info.colorInfo.alphaType, ColorAlphaType.OPAQUE)
            Assert.equal(toUnsigned(bitmap.getColor(0, 0)), 0xf4f1f2f3.toInt())
            Assert.equal(toUnsigned(clone.getColor(0, 0)), 0xf4f1f2f3.toInt())
            data.copyBytes(new Uint8Array([0xf5, 0xf6, 0xf7, 0xf8]).buffer, 0)
            Assert.equal(toUnsigned(bitmap.getColor(0, 0)), 0xf8f5f6f7.toInt())
            Assert.equal(toUnsigned(clone.getColor(0, 0)), 0xf8f5f6f7.toInt())
        }

        test("Can be swapped") {
            const check = (bitmap: Bitmap, i: Info, x: int, y: int) => {
                checkBitmapInfo(bitmap, i)
                Assert.equal(toUnsigned(bitmap.getColor(x, y)), 0xffffffff.toInt())
            }

            const i1: Info = {w: 10, h: 5, ct: ColorType.RGBA_8888, cat: ColorAlphaType.OPAQUE}
            const i2: Info = {w: 20, h: 30, ct: ColorType.ARGB_4444, cat: ColorAlphaType.PREMUL}
            const res1 = makeBitmapData(i1)
            const bitmap1 = res1.bitmap
            const data1 = res1.data
            const res2 = makeBitmapData(i2)
            const bitmap2 = res2.bitmap
            const data2 = res2.data

            data1.copyBytes((new Uint8Array(4)).fill(0xff).buffer, 4)
            data2.copyBytes((new Uint8Array(2)).fill(0xff).buffer, 40)
            check(bitmap1, i1, 1, 0)
            check(bitmap2, i2, 0, 1)
            // swap
            bitmap1.swap(bitmap2)
            check(bitmap2, i1, 1, 0)
            check(bitmap1, i2, 0, 1)
            data1.copyBytes((new Uint8Array(4)).fill(0xff).buffer, 48)
            data2.copyBytes((new Uint8Array(2)).fill(0xff).buffer, 6)
            check(bitmap2, i1, 2, 1)
            check(bitmap1, i2, 3, 0)
        }

        test("Checking imageInfo") {
            const TEST_COLOR = 0xfff2f3f4
            const check = (
                bitmap: Bitmap, w: int, h: int, ct: ColorType, cat: ColorAlphaType, color: int
            ) => {
                bitmap.setImageInfo(makeImageInfo(w, h, ct, cat), w * ImageInfoExt.bytesPerPixel(ct))
                // allocPixels is checked here.
                Assert.isTrue(bitmap.allocPixels())
                bitmap.eraseColor(TEST_COLOR.toInt())
                let info = bitmap.imageInfo
                Assert.equal(info.width, w)
                Assert.equal(info.height, h)
                Assert.equal(info.colorInfo.colorType, ct)
                Assert.equal(info.colorInfo.alphaType, cat)
                Assert.equal(toUnsigned(bitmap.getColor(w - 1, h - 1)), color)
                const pixRef = bitmap.pixelRef
                Assert.equal(pixRef?.width, w)
                Assert.equal(pixRef?.height, h)
            }
            const bitmap = Bitmap.make()
            // imageInfo is set.
            check(bitmap, 10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE, TEST_COLOR.toInt())
            // imageInfo is changed.
            check(bitmap, 20, 50, ColorType.ARGB_4444, ColorAlphaType.PREMUL, 0xffeeeeee.toInt())
            // rowBytes and rowBytesAsPixels are checked here.
            bitmap.setImageInfo(makeImageInfo(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE), 40)
            Assert.isTrue(bitmap.allocPixels())
            Assert.equal(bitmap.rowBytes, 40)
            Assert.equal(bitmap.rowBytesAsPixels, 10)
            bitmap.setImageInfo(makeImageInfo(10, 5, ColorType.ARGB_4444, ColorAlphaType.OPAQUE), 80)
            Assert.isTrue(bitmap.allocPixels())
            Assert.equal(bitmap.rowBytes, 80)
            Assert.equal(bitmap.rowBytesAsPixels, 40)
        }

        test("Getters and setters test") {
            const bitmap = Bitmap.make()
            // isNull and isReadyToDraw
            Assert.isTrue(bitmap.isNull)
            Assert.isFalse(bitmap.isReadyToDraw)
            bitmap.setImageInfo(makeImageInfo(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE), 40)
            Assert.isTrue(bitmap.allocPixels())
            Assert.isFalse(bitmap.isNull)
            Assert.isTrue(bitmap.isReadyToDraw)
            // isOpaque
            Assert.isTrue(bitmap.isOpaque)
            bitmap.setImageInfo(makeImageInfo(10, 5, ColorType.RGBA_8888, ColorAlphaType.PREMUL), 40)
            Assert.isFalse(bitmap.isOpaque)
            // setAlphaType
            bitmap.setAlphaType(ColorAlphaType.OPAQUE)
            Assert.equal(bitmap.imageInfo.colorInfo.alphaType, ColorAlphaType.OPAQUE)
            bitmap.setAlphaType(ColorAlphaType.UNPREMUL)
            Assert.equal(bitmap.imageInfo.colorInfo.alphaType, ColorAlphaType.UNPREMUL)
            // bounds
            assertRectEqual(bitmap.bounds, new IRect(0, 0, 10, 5))
            bitmap.setImageInfo(makeImageInfo(8, 16, ColorType.RGBA_8888, ColorAlphaType.PREMUL), 32)
            assertRectEqual(bitmap.bounds, new IRect(0, 0, 8, 16))
            // computeByteSize
            Assert.equal(bitmap.imageInfo.computeByteSize(bitmap.rowBytes), 512)
            bitmap.setImageInfo(makeImageInfo(10, 10, ColorType.ARGB_4444, ColorAlphaType.PREMUL), 30)
            Assert.equal(bitmap.imageInfo.computeByteSize(bitmap.rowBytes), 290)
            // immutable and setImmutable
            Assert.isTrue(bitmap.allocPixels())
            Assert.isFalse(bitmap.immutable)
            bitmap.setImmutable()
            Assert.isTrue(bitmap.immutable)
            bitmap.setImageInfo(makeImageInfo(8, 16, ColorType.RGBA_8888, ColorAlphaType.PREMUL), 32)
            Assert.isFalse(bitmap.immutable)
            // computeIsOpaque
            const bitmap2 = Bitmap.make()
            const info = makeImageInfo(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
            const rowBytes = info.minRowBytes()
            const arrOpaque = new Uint8Array(info.computeByteSize(rowBytes)).fill(0xff)
            const dataOpaque = Data.makeFromBytes(arrOpaque.buffer, 0, arrOpaque.length)
            bitmap2.installPixels(info, dataOpaque, rowBytes)
            Assert.isTrue(bitmap2.computeIsOpaque())
            dataOpaque.copyBytes(new Uint8Array(1).buffer, 3)
            Assert.isFalse(bitmap2.computeIsOpaque())
            // generationId and notifyPixelsChanged
            const id1 = bitmap2.generationId
            bitmap2.notifyPixelsChanged()
            const id2 = bitmap2.generationId
            Assert.notEqual(id1, id2)
            const id3 = bitmap2.generationId
            Assert.equal(id2, id3)
            bitmap2.notifyPixelsChanged()
            const id4 = bitmap2.generationId
            Assert.notEqual(id3, id4)
        }

        test("Pixels can be allocated and installed") {
            const check = (bitmap: Bitmap, w: int, h: int, rowBytes: int, colors: int[]) => {
                Assert.equal(bitmap.imageInfo.width, w)
                Assert.equal(bitmap.imageInfo.height, h)
                Assert.equal(bitmap.rowBytes, rowBytes)
                Assert.equal(toUnsigned(bitmap.getColor(0, 0)), colors[0])
                Assert.equal(toUnsigned(bitmap.getColor(0, 1)), 0)
                Assert.equal(toUnsigned(bitmap.getColor(w - 1, h - 1)), colors[1])
            }
            const info1 = makeImageInfo(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
            const rowBytes1 = info1.minRowBytes()
            const data1 = Data.makeZeroInitialized(info1.computeByteSize(rowBytes1))
            Assert.equal(data1.size, 200)
            const addData1 = (data: Data) => {
                data.copyBytes(new Uint8Array([0x12, 0x34, 0x56, 0xff]).buffer, 0)
                data.copyBytes(new Uint8Array([0xab, 0xcd, 0xef, 0x78]).buffer, 196)
            }
            addData1(data1)
            const check1 = (bitmap: Bitmap) => check(bitmap, 10, 5, 40, [0xff123456.toInt(), 0x78abcdef.toInt()])
            const info2 = makeImageInfo(15, 20, ColorType.ARGB_4444, ColorAlphaType.PREMUL)
            const rowBytes2 = 50
            const data2 = Data.makeZeroInitialized(info2.computeByteSize(rowBytes2))
            Assert.equal(data2.size, 980)
            const addData2 = (data: Data) => {
                data.copyBytes(new Uint8Array([0x9f, 0x78]).buffer, 0)
                data.copyBytes(new Uint8Array([0xc7, 0xab]).buffer, 978)
            }
            addData2(data2)
            const check2 = (bitmap: Bitmap) => check(bitmap, 15, 20, rowBytes2, [0xff778899.toInt(), 0x776c91b5.toInt()])
            const infoBad = makeImageInfo(-10, 0, ColorType.UNKNOWN, ColorAlphaType.UNKNOWN)

            // installPixels
            let bitmap = Bitmap.make()
            Assert.isTrue(bitmap.installPixels(info1, data1, rowBytes1))
            check1(bitmap)
            Assert.isTrue(bitmap.installPixels(info2, data2, rowBytes2))
            check2(bitmap)
            Assert.isFalse(bitmap.installPixels(infoBad, data2, 0))
            // installPixmap
            bitmap = Bitmap.make()
            let pixmap = PixmapExt.makeWithInfo(info1, data1.bytes(0, data1.size), rowBytes1)
            Assert.isTrue(bitmap.installPixmap(pixmap))
            check1(bitmap)
            pixmap = PixmapExt.makeWithInfo(info2, data2.bytes(0, data2.size), rowBytes2)
            Assert.isTrue(bitmap.installPixmap(pixmap))
            check2(bitmap)
            pixmap = PixmapExt.makeWithInfo(infoBad, data2.bytes(0, data2.size), rowBytes2)
            Assert.isFalse(bitmap.installPixmap(pixmap))

            const checkAlloc = (
                bitmap: Bitmap, bufferSize: int, fill: (data: Data) => void, check: (bitmap: Bitmap) => void
            ) => {
                let pixels = bitmap.pixels
                if (!pixels) {
                    Assert.fail("pixels is undefined")
                }
                Assert.equal(pixels.size, bufferSize)
                fill(pixels)
                check(bitmap)
            }
            const checkAlloc1 = (bitmap: Bitmap) => checkAlloc(bitmap, 200, addData1, check1)
            const checkAlloc2 = (bitmap: Bitmap) => checkAlloc(bitmap, 980, addData2, check2)

            // allocPixels
            bitmap = Bitmap.make()
            bitmap.setImageInfo(info1, rowBytes1)
            Assert.isTrue(bitmap.allocPixels())
            checkAlloc1(bitmap)
            bitmap.setImageInfo(info2, rowBytes2)
            Assert.isTrue(bitmap.allocPixels())
            checkAlloc2(bitmap)
            bitmap.setImageInfo(infoBad, 0)
            Assert.isFalse(bitmap.allocPixels())
            // allocPixelsRowBytes
            bitmap = Bitmap.make()
            Assert.isTrue(bitmap.allocPixelsRowBytes(info1, rowBytes1))
            checkAlloc1(bitmap)
            Assert.isTrue(bitmap.allocPixelsRowBytes(info2, rowBytes2))
            checkAlloc2(bitmap)
            Assert.isFalse(bitmap.allocPixelsRowBytes(infoBad, 0))
            // allocPixelsFlags
            bitmap = Bitmap.make()
            Assert.isTrue(bitmap.allocPixelsFlags(info1, 1))
            checkAlloc1(bitmap)
            Assert.isFalse(bitmap.allocPixelsFlags(infoBad, 1))
            // allocN32Pixels
            const checkN32 = (bitmap: Bitmap, w: int, h: int, opaque: boolean, color: int) => {
                Assert.isTrue(bitmap.allocN32Pixels(w, h, opaque))
                Assert.equal(bitmap.imageInfo.width, w)
                Assert.equal(bitmap.imageInfo.height, h)
                Assert.equal(bitmap.imageInfo.colorInfo.alphaType, opaque ?
                    ColorAlphaType.OPAQUE : ColorAlphaType.PREMUL)
                bitmap.erase(0x70123456.toInt(), new IRect(0, 0, w / 2, h / 2))
                bitmap.erase(0xffabcdef.toInt(), new IRect(w / 2, 0, w, h))
                Assert.equal(toUnsigned(bitmap.getColor(0, 0)), color)
                Assert.equal(toUnsigned(bitmap.getColor(w - 1, h - 1)), 0xffabcdef.toInt())
            }
            bitmap = Bitmap.make()
            checkN32(bitmap, 10, 5 , false, 0x70123457.toInt())
            checkN32(bitmap, 16, 8, true, 0x70081726.toInt())
            Assert.isFalse(bitmap.allocN32Pixels(0, -3, false))
            // reset
            bitmap = makeBitmap()
            Assert.isTrue(bitmap.isReadyToDraw)
            bitmap.reset()
            Assert.isFalse(bitmap.isReadyToDraw)
            Assert.isUndefined(bitmap.pixels)
        }

        // TODO some asserts fail
        test("Storage can be changed") {
            // get pixels
            const samples = new Uint8Array([0, 1, 2, 3, 4, 5, 6, 7])
            const checkUint8Array = (actual: Uint8Array, expected: Uint8Array) => {
                Assert.equal(actual.length, expected.length)
                for (let i = 0; i < samples.length; ++i) {
                    Assert.equal(actual[i], expected[i], "iter=" + i)
                }
            }
            let res = makeBitmapData()
            let bitmap = res.bitmap
            let data = res.data
            bitmap.eraseColor(0xffabcdef.toInt())
            const pixels = bitmap.pixels
            if (!pixels) {
                Assert.fail("pixels is undefined")
            }

            data.copyBytes(samples.buffer, 0)
            checkUint8Array(new Uint8Array(pixels.bytes(0, 8)), samples)
            pixels.copyBytes(new Uint8Array([0x12, 0x34, 0x56, 0xff]).buffer, 0)
            Assert.equal(toUnsigned(bitmap.getColor(0, 0)), 0xff123456.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(1, 0)), 0x07040506.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 0)), 0xffabcdef.toInt())
            checkUint8Array(new Uint8Array(pixels.bytes(0, pixels.size)), new Uint8Array(data.bytes(0, data.size)))
            // set pixels
            data = Data.makeZeroInitialized(data.size)
            bitmap.pixels = data
            data.copyBytes(samples.buffer, 0)
            Assert.equal(toUnsigned(bitmap.getColor(0, 0)), 0x03000102.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(1, 0)), 0x07040506.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 0)), 0)
            // pixelRef
            const checkRef = (ref: PixelRef|undefined, w: int, h: int) => {
                Assert.isDefined(ref)
                Assert.equal(ref!.width, w)
                Assert.equal(ref.height, h)
                Assert.isFalse(ref.immutable)
            }
            let ref = bitmap.pixelRef
            checkRef(ref, 10, 5)
            ref!.setImmutable()
            Assert.isTrue(bitmap.immutable)
            Assert.isTrue(ref.immutable)
            // setPixelRef
            const bitmapSrc = makeBitmap({w: 16, h: 8})
            const bitmapDst = makeBitmap({w: 4, h: 6})
            ref = bitmapSrc.pixelRef
            if (!ref) {
                Assert.fail("ref is undefined")
            }
            bitmapDst.setPixelRef(ref, 2, 1)
            checkRef(bitmapDst.pixelRef, 16, 8)
            bitmapSrc.eraseColor(0xffffffff.toInt())
            bitmapSrc.erase(0xff123456.toInt(), new IRect(3, 3, 8, 4))
            bitmapSrc.erase(0xffabcdef.toInt(), new IRect(3, 4, 16, 8))
            Assert.equal(toUnsigned(bitmapDst.getColor(1, 1)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(bitmapDst.getColor(1, 2)), 0xff123456.toInt())
            Assert.equal(toUnsigned(bitmapDst.getColor(3, 5)), 0xffabcdef.toInt())
            Assert.equal(toUnsigned(bitmapSrc.getColor(3, 2)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(bitmapSrc.getColor(3, 3)), 0xff123456.toInt())
            Assert.equal(toUnsigned(bitmapSrc.getColor(15, 7)), 0xffabcdef.toInt())
            // pixelRefOrigin
            const point1 = bitmapSrc.pixelRefOrigin
            const point2 = bitmapDst.pixelRefOrigin
            assertPointEqual(point1, new IPoint(0, 0))
            assertPointEqual(point2, new IPoint(2, 1))
            // peekPixels
            let pixmap = bitmapSrc.peekPixels()
            if (!pixmap) {
                Assert.fail("pixmap is undefined")
            }
            Assert.equal(pixmap.info.width, 16)
            Assert.equal(pixmap.info.height, 8)
            Assert.equal(toUnsigned(pixmap.getColor(3, 2)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(3, 3)), 0xff123456.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(15, 7)), 0xffabcdef.toInt())
            pixmap = bitmapDst.peekPixels()
            if (!pixmap) {
                Assert.fail("pixmap is undefined")
            }
            Assert.equal(pixmap.info.width, 4)
            Assert.equal(pixmap.info.height, 6)
            Assert.equal(toUnsigned(pixmap.getColor(1, 1)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(1, 2)), 0xff123456.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(3, 5)), 0xffabcdef.toInt())
        }

        test("Pixels can be read and written") {
            // readPixelsToData
            let bitmap = makeBitmap()
            bitmap.erase(0xff123456.toInt(), new IRect(0, 0, 3, 2))
            bitmap.erase(0xffabcdef.toInt(), new IRect(3, 2, 10, 5))
            const info = makeImageInfo(8, 4, ColorType.BGRA_8888, ColorAlphaType.OPAQUE)
            let rowBytes = 40
            const dstData = Data.makeUninitialized(info.computeByteSize(rowBytes))
            Assert.isTrue(bitmap.readPixelsToData(info, rowBytes, 2, 1, dstData))
            assertBufferEqualArray(dstData.bytes(0, 8), new Uint8Array([0x56, 0x34, 0x12, 0xff, 0, 0, 0, 0]))
            assertBufferEqualArray(dstData.bytes(40, 8), new Uint8Array([0, 0, 0, 0, 0xef, 0xcd, 0xab, 0xff]))
            assertBufferEqualArray(dstData.bytes(148, 4), new Uint8Array([0xef, 0xcd, 0xab, 0xff]))
            // readPixels
            rowBytes = 20
            const pixmap = PixmapExt.makeWithInfo(
                makeImageInfo(3, 2, ColorType.ARGB_4444, ColorAlphaType.PREMUL),
                new Uint8Array(info.computeByteSize(rowBytes)).buffer, rowBytes
            )
            Assert.isTrue(bitmap.readPixels(pixmap, 2, 1))
            Assert.equal(toUnsigned(pixmap.getColor(0, 0)), 0xff113355.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(1, 0)), 0)
            Assert.equal(toUnsigned(pixmap.getColor(0, 1)), 0)
            Assert.equal(toUnsigned(pixmap.getColor(2, 1)), 0xffaaccee.toInt())
            // writePixels
            bitmap = makeBitmap()
            bitmap.eraseColor(0xffffffff.toInt())
            bitmap.writePixels(pixmap, 2, 3)
            Assert.equal(toUnsigned(bitmap.getColor(1, 2)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 3)), 0xff113355.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 4)), 0)
            Assert.equal(toUnsigned(bitmap.getColor(4, 4)), 0xffaaccee.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(9, 4)), 0xffffffff.toInt())
        }

        test("Pixels can be extracted") {
            // extractSubset
            const bitmap = makeFill()
            const dstBitmap = Bitmap.make()
            Assert.isTrue(bitmap.extractSubset(dstBitmap, new IRect(2, 1, 3, 2)))
            Assert.equal(toUnsigned(dstBitmap.getColor(0, 0)), 0xff123456.toInt())
            Assert.equal(toUnsigned(dstBitmap.getColor(1, 1)), 0xffabcdef.toInt())
            dstBitmap.eraseColor(0xffffffff.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 0)), 0xff123456.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(2, 1)), 0xffffffff.toInt())
            Assert.equal(toUnsigned(bitmap.getColor(4, 2)), 0xffabcdef.toInt())
            // extractAlpha
            bitmap.eraseColor(0x7055aaff.toInt())
            bitmap.erase(0xf0123456.toInt(), new IRect(0, 0, 3, 2))
            bitmap.erase(0x10abcdef.toInt(), new IRect(3, 2, 10, 5))
            const bitmapA = makeBitmap()
            const offset = bitmap.extractAlpha(bitmapA, Paint.make())
            Assert.isDefined(offset)
            assertPointEqual(offset!, new IPoint(0, 0))
            Assert.equal(toUnsigned(bitmapA.getColor(0, 0)), 0xf0000000.toInt())
            Assert.equal(toUnsigned(bitmapA.getColor(3, 0)), 0x70000000.toInt())
            Assert.equal(toUnsigned(bitmapA.getColor(3, 2)), 0x10000000.toInt())
        }

        test("Shader can be made") {
            const bitmap = makeBitmap({w: 3, h: 3})
            bitmap.eraseColor(0xff00ff00.toInt())
            bitmap.erase(0xffff0000.toInt(), new IRect(0, 0, 1, 1))
            const shader = bitmap.makeShader(FilterTileMode.MIRROR, FilterTileMode.REPEAT, new SamplingMode(SamplingModeKind.FILTER_MIPMAP, FilterMode.LINEAR.valueOf().toFloat(), MipmapMode.NONE.valueOf().toFloat()), Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1))
            const paint = Paint.make()
            paint.shader = shader
            const surface = Surface.makeRasterN32Premul(6, 6)
            const cc = surface.canvas
            cc.drawPaint(paint)
            const pixmap = surface.makeImageSnapshot().peekPixels_()
            Assert.isDefined(pixmap)
            Assert.equal(toUnsigned(pixmap!.getColor(0, 0)), 0xffff0000.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(3, 0)), 0xff00ff00.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(0, 3)), 0xffff0000.toInt())
            Assert.equal(toUnsigned(pixmap.getColor(0, 5)), 0xff00ff00.toInt())
        }

        test("Image can be made") {
            const bitmap = makeFill()
            // makeImage
            const image = bitmap.makeImage()
            const info = image.imageInfo
            Assert.equal(info.width, 10)
            Assert.equal(info.height, 5)
            Assert.equal(info.colorInfo.colorType, ColorType.RGBA_8888)
            const pixels = image.peekPixels_()
            if (!pixels) {
                Assert.fail("pixels is undefined")
            }
            Assert.equal(toUnsigned(pixels.getColor(2, 1)), 0xff123456.toInt())
            Assert.equal(toUnsigned(pixels.getColor(2, 2)), 0xff000000.toInt())
            Assert.equal(toUnsigned(pixels.getColor(3, 3)), 0xffabcdef.toInt())
        }

        test("extractAlpha") {
            const bitmap = makeBitmap()
            bitmap.eraseColor(0x7f55aaff.toInt())
            const bitmapA = makeBitmap()
            const offset = bitmap.extractAlpha(bitmapA, Paint.make())
            Assert.isDefined(offset)
            Assert.equal(offset!.x, 0)
            Assert.equal(offset.y, 0)
            Assert.isTrue(toUnsigned(bitmapA.getColor(0, 0)) > 0)
        }

        test("peekPixels") {
            const bitmap = makeBitmap()
            bitmap.eraseColor(0xff123456.toInt())
            const pixmap = bitmap.peekPixels()
            Assert.isDefined(pixmap)
            Assert.equal(pixmap!.info.width, 10)
            Assert.equal(pixmap.info.height, 5)
        }
    }
}

