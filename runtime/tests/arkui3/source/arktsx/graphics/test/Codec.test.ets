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
import { Codec, Bitmap } from "arktsx.graphics"
import { loadTestResource } from "./test-utils"

export function main(): void {
    suite("Codec") {
        test("makeFromData with PNG") {
            const data = loadTestResource("image_16x16.png")
            const codec = Codec.makeFromData(data)
            Assert.isDefined(codec)
        }

        test("imageInfo returns valid info") {
            const data = loadTestResource("image_16x16.png")
            const codec = Codec.makeFromData(data)
            const info = codec.imageInfo
            Assert.equal(info.width, 16)
            Assert.equal(info.height, 16)
        }

        test("size returns dimensions") {
            const data = loadTestResource("image_16x16.png")
            const codec = Codec.makeFromData(data)
            const sz = codec.size
            Assert.equal(sz.x, 16)
            Assert.equal(sz.y, 16)
        }

        test("frameCount") {
            const data = loadTestResource("image_16x16.png")
            const codec = Codec.makeFromData(data)
            Assert.isTrue(codec.frameCount >= 1)
        }

        test("readPixels") {
            const data = loadTestResource("image_16x16.png")
            const codec = Codec.makeFromData(data)
            const info = codec.imageInfo
            const bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(info, info.width * 4)
            // readPixels returns void — just verify it doesn't crash
            codec.readPixels(bitmap, 0, 0)
        }
    }
}
