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
import { MaskFilter, FilterBlurMode, Paint, Shader, Surface } from "arktsx.graphics"
import { toUnsigned, peekPixels_ } from "./test-utils"

function rgbaColor(r: int, g: int, b: int, a: int = 0xFF): int {
    return (((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)).toInt()
}

export function main(): void {
    suite("MaskFilter") {
        test("can create all kinds") {
            MaskFilter.makeBlur(FilterBlurMode.NORMAL, 0.5f, false)
            MaskFilter.makeClip(100, 200)
            MaskFilter.makeGamma(1.2f)

            const table = new Uint8Array(256)
            table.fill(127)
            MaskFilter.makeTable(table.buffer)
            MaskFilter.makeShader(Shader.makeColor(rgbaColor(0, 0xFF, 0)))
        }

        test("blur works") {
            const surface = Surface.makeRasterN32Premul(20, 20)
            const canvas = surface.canvas
            const bgColor = rgbaColor(0xFF, 0xFF, 0xFF)
            canvas.clear(bgColor)

            const paint = Paint.make()
            paint.maskFilter = MaskFilter.makeBlur(FilterBlurMode.NORMAL, 4f, false)
            const fgColor = rgbaColor(0xFF, 0, 0)
            paint.color = fgColor

            canvas.drawRect(0, 0, 10, 10, paint)

            const image = surface.makeImageSnapshot()
            const pixels = image.peekPixels_()
            Assert.isDefined(pixels)

            const fg = toUnsigned(fgColor)
            const a = toUnsigned(pixels!.getColor(9, 9))
            const b = toUnsigned(pixels!.getColor(11, 11))
            const c = toUnsigned(pixels!.getColor(12, 12))
            const bg = toUnsigned(bgColor)

            Assert.isTrue(fg < a && a < b && b < c && c < bg)
        }
    }
}
