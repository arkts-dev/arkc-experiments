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
import {
    ImageFilter,
    ColorFilter,
    BlendMode,
    TileMode,
    Surface,
    Paint,
    IRect,
    Rect,
    SamplingMode,
    SamplingModeKind,
    FilterMode,
    Matrix33,
} from "arktsx.graphics"
import { peekPixels_ } from "./test-utils"

function rgbaColor(r: int, g: int, b: int, a: int = 0xFF): int {
    return (((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)).toInt()
}

function drawRect(filter: ImageFilter | undefined, fgColor: int, clearColor: int, sampleX: int = 11, sampleY: int = 11): int {
    const surface = Surface.makeRasterN32Premul(20, 20)
    const canvas = surface.canvas
    canvas.clear(clearColor)

    const paint = Paint.make()
    paint.color = fgColor
    paint.imageFilter = filter

    canvas.drawRect(0, 0, 10, 10, paint)

    const image = surface.makeImageSnapshot()
    const pixels = image.peekPixels_()
    Assert.isDefined(pixels)

    return pixels!.getColor(sampleX, sampleY)
}

function makeBaseFilter(): ImageFilter {
    const crop = new IRect(0, 0, 20, 20)
    return ImageFilter.makeArithmetic(0f, 1f, 0f, 0f, false, undefined, undefined, crop)
}

export function main(): void {
    suite("ImageFilter") {
        test("arithmetic filter changes color") {
            const clearColor = rgbaColor(0xFF, 0xFF, 0xFF)
            const fgColor = rgbaColor(0x00, 0xFF, 0x00)
            const crop = new IRect(0, 0, 20, 20)

            const base = ImageFilter.makeArithmetic(0, 0.2f, 0, 0, false, undefined, undefined, crop)
            const noFilterColor = drawRect(undefined, fgColor, clearColor, 5, 5)
            const filteredColor = drawRect(base, fgColor, clearColor, 5, 5)

            Assert.notEqual(filteredColor, noFilterColor)
        }

        test("blur filter affects edges") {
            const clearColor = rgbaColor(0xFF, 0xFF, 0xFF)
            const fgColor = rgbaColor(0x00, 0xFF, 0x00)
            const crop = new IRect(0, 0, 20, 20)

            const base = makeBaseFilter()
            const blur = ImageFilter.makeBlur(3f, 3f, TileMode.CLAMP, base, crop)

            const noFilterColor = drawRect(undefined, fgColor, clearColor)
            const blurColor = drawRect(blur, fgColor, clearColor)

            Assert.equal(noFilterColor, clearColor)
            Assert.notEqual(blurColor, clearColor)
        }

        test("color filter integrates") {
            const clearColor = rgbaColor(0xFF, 0xFF, 0xFF)
            const fgColor = rgbaColor(0x00, 0xFF, 0x00)
            const filterColor = rgbaColor(0xFF, 0x00, 0x00)
            const crop = new IRect(0, 0, 20, 20)

            const base = makeBaseFilter()
            const cfilter = ColorFilter.makeBlend(filterColor, BlendMode.SRC_IN)
            const filter = ImageFilter.makeColorFilter(cfilter, base, crop)

            const filteredColor = drawRect(filter, fgColor, clearColor)
            Assert.notEqual(filteredColor, fgColor)
        }

        test("blur filter factory") {
            const crop = new IRect(0, 0, 20, 20)
            const filter = ImageFilter.makeBlur(5f, 5f, TileMode.CLAMP, undefined, crop)
            Assert.isDefined(filter)
        }

        test("offset filter") {
            const crop = new IRect(0, 0, 20, 20)
            const base = makeBaseFilter()
            const filter = ImageFilter.makeOffset(10, 10, base, crop)
            Assert.isDefined(filter)
        }

        test("dilate filter") {
            const crop = new IRect(0, 0, 20, 20)
            const base = makeBaseFilter()
            const filter = ImageFilter.makeDilate(2f, 2f, base, crop)
            Assert.isDefined(filter)
        }

        test("erode filter") {
            const crop = new IRect(0, 0, 20, 20)
            const base = makeBaseFilter()
            const filter = ImageFilter.makeErode(2f, 2f, base, crop)
            Assert.isDefined(filter)
        }

        test("compose filter") {
            const outer = makeBaseFilter()
            const inner = makeBaseFilter()
            const filter = ImageFilter.makeCompose(outer, inner)
            Assert.isDefined(filter)
        }

        test("matrix transform filter") {
            const matrix = Matrix33.create(2, 0, 0, 0, 2, 0, 0, 0, 1)
            const sampling = new SamplingMode(SamplingModeKind.FILTER_MIPMAP, FilterMode.LINEAR.valueOf().toFloat(), 0)
            const base = makeBaseFilter()
            const filter = ImageFilter.makeMatrixTransform(matrix, sampling, base)
            Assert.isDefined(filter)
        }

        test("offset filter") {
            const crop = new IRect(0, 0, 20, 20)
            const base = makeBaseFilter()
            const filter = ImageFilter.makeOffset(10, 10, base, crop)
            Assert.isDefined(filter)
        }

        test("image source filter") {
            const fgColor = rgbaColor(0x00, 0xFF, 0x00)
            const surface = Surface.makeRasterN32Premul(10, 10)
            surface.canvas.clear(fgColor)
            const image = surface.makeImageSnapshot()

            const sampling = new SamplingMode(SamplingModeKind.FILTER_MIPMAP, FilterMode.LINEAR.valueOf().toFloat(), 0)
            const filter = ImageFilter.makeImage(image, new Rect(0, 0, 10, 10), new Rect(0, 0, 20, 20), sampling)
            Assert.isDefined(filter)
        }
    }
}
