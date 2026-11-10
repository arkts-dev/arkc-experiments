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
import { Bitmap, ColorAlphaType, ColorType, Data, ImageInfo, PixelRef } from "arktsx.graphics"
import { ImageInfoExt, computeByteSize, minRowBytes } from "arktsx.graphics/extensions"

export function main(): void {
    suite("Pixelref", () => {
        test("Set bitmap pixelRef", () => {
            // undefined pixelRef
            const bitmap: Bitmap = Bitmap.make()
            Assert.isUndefined(bitmap.pixelRef)

            // create image params
            const info: ImageInfo = ImageInfoExt.make(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
            // create bitmap data
            const minRowBytes_: int = info.minRowBytes()
            const pixelRef: Data = Data.makeZeroInitialized(info.computeByteSize(minRowBytes_))
            bitmap.installPixels(info, pixelRef, minRowBytes_)
            // now - defined pixelRef
            Assert.isDefined(bitmap.pixelRef)
        })

        test("Check pixelsRef params", () => {
            // create image params
            const info: ImageInfo = ImageInfoExt.make(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)

            // create bitmap data
            const bitmap: Bitmap = Bitmap.make()
            const minRowBytes_: int = info.minRowBytes()
            const pixelRef: Data = Data.makeZeroInitialized(info.computeByteSize(minRowBytes_))
            bitmap.installPixels(info, pixelRef, minRowBytes_)

            // check pixelRef params
            const ref: PixelRef | null | undefined = bitmap.pixelRef
            checkRef(ref, info.width, info.height, minRowBytes_, false)

            // set immutable and check pixelref
            Assert.isFalse(bitmap.immutable)
            ref!.setImmutable()
            checkRef(ref, info.width, info.height, minRowBytes_, true)
            Assert.isTrue(bitmap.immutable)
        })

        test("Check notifyPixelsChanged method", () => {
            // create image params
            const info: ImageInfo = ImageInfoExt.make(10, 5, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)

            // create bitmap data
            const bitmap: Bitmap = Bitmap.make()
            const minRowBytes_: int = info.minRowBytes()
            const pixelRef: Data = Data.makeZeroInitialized(info.computeByteSize(minRowBytes_))
            bitmap.installPixels(info, pixelRef, minRowBytes_)

            // check generationID
            const ref: PixelRef | null | undefined = bitmap.pixelRef
            const id1: int = ref!.generationId
            Assert.equal(bitmap.generationId, id1)

            ref?.notifyPixelsChanged()
            const id2: int = ref!.generationId
            Assert.equal(bitmap.generationId, id2)
            Assert.notEqual(id1, id2)
        })
    })
}

const checkRef = (ref: PixelRef | null | undefined, w: int, h: int, rowBytes: int, immutable: boolean): void => {
    Assert.isDefined(ref)
    Assert.equal(ref!.width, w)
    Assert.equal(ref!.height, h)
    Assert.equal(ref!.rowBytes, rowBytes)
    Assert.equal(ref!.immutable, immutable)
}
