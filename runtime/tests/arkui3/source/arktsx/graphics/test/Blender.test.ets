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
import { Blender, BlendMode, Paint, Surface } from "arktsx.graphics"
import { peekPixels_, toUnsigned } from "./test-utils"

export function main(): void {
    suite("Blender") {
        test("makeComposed with SRC_OVER") {
            const blender = Blender.makeComposed(BlendMode.SRC_OVER)
            Assert.isDefined(blender)
        }

        test("makeComposed with different modes") {
            const modes = [
                BlendMode.CLEAR,
                BlendMode.SRC,
                BlendMode.DST,
                BlendMode.SRC_OVER,
                BlendMode.DST_OVER,
                BlendMode.SRC_IN,
                BlendMode.MULTIPLY,
                BlendMode.SCREEN,
            ]
            for (let i = 0; i < modes.length; i++) {
                const blender = Blender.makeComposed(modes[i])
                Assert.isDefined(blender, `Failed for mode index ${i}`)
            }
        }

        test("blender can be set on paint") {
            const blender = Blender.makeComposed(BlendMode.SRC_OVER)
            const paint = Paint.make()
            paint.blender = blender
            Assert.isDefined(paint.blender)
        }

        test("blender affects rendering") {
            const surface = Surface.makeRasterN32Premul(10, 10)
            const canvas = surface.canvas
            canvas.clear(0xffffffff.toInt())

            const paint = Paint.make()
            paint.blender = Blender.makeComposed(BlendMode.CLEAR)
            paint.color = 0xff000000.toInt()
            canvas.drawRect(0, 0, 5, 5, paint)

            const image = surface.makeImageSnapshot()
            const pixels = image.peekPixels_()
            Assert.isDefined(pixels)
            // CLEAR blend mode should produce transparent pixels
            Assert.equal(toUnsigned(pixels!.getColor(2, 2)), 0x00000000.toInt())
        }
    }
}
