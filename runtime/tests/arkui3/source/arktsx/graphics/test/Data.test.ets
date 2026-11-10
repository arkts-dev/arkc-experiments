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
import { Bitmap, ColorAlphaType, ColorInfo, ColorSpace, ColorType, Data, ImageInfo } from "arktsx.graphics"
import { assertBufferEqualArray, assertBuffersEqual, assertBuffersNotEqual } from "./test-utils"
import { ImageInfoExt, computeByteSize, minRowBytes } from "arktsx.graphics/extensions"

export function main(): void {
    suite("Data") {
        test("Make empty") {
            const data = Data.makeEmpty()
            Assert.isDefined(data)
            Assert.isTrue(data.size == 0)
        }

        test("Make uninitialized, copy bytes, get size, check equals.") {
            const data = Data.makeUninitialized(10)

            // copyBytes
            data.copyBytes(new Uint8Array([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]).buffer, 0) // FIXME: default
            Assert.equal(data.size, 10)
            assertBufferEqualArray(data.bytes(0, data.size), new Uint8Array([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]))

            // not equal
            const otherData = Data.makeUninitialized(10);
            otherData.copyBytes(new Uint8Array([0, 1, 2, 3, 4]).buffer, 0);
            Assert.isFalse(otherData.equals(data));

            // equal
            otherData.copyBytes(new Uint8Array([5, 6, 7, 8, 9]).buffer, 5)
            Assert.isTrue(otherData.equals(data))
        }

        test("Make zero initialized") {
            const data = Data.makeZeroInitialized(1000)
            const bytes = new Uint8Array(data.bytes(0, data.size))
            for (let i=0; i < 1000; i++) {
                Assert.equal(bytes[i], 0)
            }
        }

        test("Make from bytes") {
            const dataBytes = new Uint8Array(10)
            dataBytes.set([0, 1, 2, 3, 4, 5, 6, 7, 8, 9])

            let data = Data.makeFromBytes(dataBytes.buffer, 0, dataBytes.length)
            assertBufferEqualArray(data.bytes(0, data.size), new Uint8Array([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]))

            data = Data.makeFromBytes(dataBytes.buffer, 3, dataBytes.length - 3)
            assertBufferEqualArray(data.bytes(0, data.size), new Uint8Array([3, 4, 5, 6, 7, 8, 9]))

            data = Data.makeFromBytes(dataBytes.buffer, 0, dataBytes.length + 1)
            Assert.equal(dataBytes.length + 1, data.size)
        }

        test("Make subset") {
            const dataBytes = new Uint8Array(10)
            dataBytes.set([0, 1, 2, 3, 4, 5, 6, 7, 8, 9])

            const data = Data.makeFromBytes(dataBytes.buffer, 0, dataBytes.length)
            const subset = data.makeSubset(0, 5)
            assertBufferEqualArray(subset.bytes(0, subset.size), dataBytes.slice(0, 5))
        }

        test("Writable pointer for data") {
            let colorInfo = new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB())
            let info = new ImageInfo(colorInfo, 256, 128)
            const bitmap = Bitmap.make()

            const minRowBytes_ = info.minRowBytes()
            const pixelRef = Data.makeZeroInitialized(info.computeByteSize(minRowBytes_))
            bitmap.installPixels(info, pixelRef, minRowBytes_)

            // set some test data to pixels
            pixelRef.copyBytes(new Uint8Array([0xf1, 0xf2, 0xf3, 0xf4]).buffer, 0)

            // check Bitmap::pixels and Data instance pixelRef - reference to Bitmap::pixels
            Assert.strictEqual(pixelRef.writableData(), bitmap.pixels!.writableData())
            assertBuffersEqual(pixelRef.bytes(0, pixelRef.size), bitmap.pixels!.bytes(0, bitmap.pixels!.size), "check bytes")

            // check Bitmap::pixels and Data instance pixelsDataCopy - copy of Bitmap::pixels with different writableData() ptr
            const pixelsDataCopy = Data.makeZeroInitialized(info.computeByteSize(minRowBytes_))
            bitmap.readPixelsToData(info, minRowBytes_, 2, 1, pixelsDataCopy)

            const pixelsDataCopyBytes = pixelsDataCopy.writableData()
            const bitmapPixels = bitmap.pixels!.writableData()

            Assert.notEqual(pixelsDataCopyBytes, bitmapPixels)
        }

        test("Make without copy") {
            const data = Data.makeZeroInitialized(5)
            const copy = Data.makeWithoutCopy(data.writableData(), 5)
            Assert.equal(copy.writableData(), data.writableData())
        }
    }
}
