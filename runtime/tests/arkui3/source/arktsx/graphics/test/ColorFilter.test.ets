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
import { ColorFilter, BlendMode, InversionMode } from "arktsx.graphics"

export function main(): void {
    suite("ColorFilter") {
        test("ColorFilter FilterColor member function") {
            const colorFilter = ColorFilter.makeBlend(0x00ff00fa.toInt(), BlendMode.COLOR)
            const expColor = 0xff00fffa.toInt()
            Assert.equal(expColor, colorFilter.FilterColor(expColor))
        }


        test("ColorFilter AsColorMatrix") {
            const matrix = new Float32Array([1,0,0,0,0,
                                             0,1,0,0,0,
                                             0,0,1,0,0,
                                             0,0,0,1,0])
            const wrongMatrix = new Float32Array([0,0,0,1,1,
                                                  0,0,1,0,1,
                                                  0,1,0,0,1,
                                                  1,0,0,0,1])
            const colorFilter = ColorFilter.makeMatrix(matrix.buffer)
            const colorFilter1 = ColorFilter.makeMatrix(wrongMatrix.buffer)
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            Assert.isTrue(colorFilter.AsAColorMatrix(matrix.buffer))
            Assert.isFalse(colorFilter1.IsAlphaUnchanged())
        }



        test("ColorFilter AsAColorMode") {
            const expColor = 0xff00fffa.toInt()
            const expMode = BlendMode.MODULATE
            const colorFilter = ColorFilter.makeBlend(expColor, expMode)
            const values = new Int32Array(2)
            Assert.isTrue(colorFilter.AsAColorMode(values.buffer))
            Assert.equal(values[0], expColor)
            Assert.equal(values[1], expMode.valueOf())
        }


        test("ColorFilter Composed") {
            const expColor = 0xff00ff00.toInt()
            const color = 0xff00fffa.toInt()
            const colorFilter1 = ColorFilter.makeBlend(expColor, BlendMode.SRC)
            const colorFilter2 = ColorFilter.makeBlend(0xFFFF00FF.toInt(), BlendMode.XOR)
            const composedFilter = ColorFilter.makeComposed(colorFilter1, colorFilter2)

            if (composedFilter) {
                Assert.isFalse(composedFilter.IsAlphaUnchanged())
                Assert.equal(composedFilter.FilterColor(color), expColor)
            }
        }

        test("ColorFilter Overdraw") {
            const expColor = 0x80800000.toInt()
            const expColor1 = 0x80008000.toInt()
            const expColor2 = 0x80000080.toInt()
            const expColor5 = 0x80800080.toInt()
            const colorFilter = ColorFilter.makeOverdraw(expColor, expColor1, expColor2, 0x80808000.toInt(), 0x80008080.toInt(), expColor5)
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(0), expColor)
            Assert.equal(colorFilter.FilterColor(0x01ffffff.toInt()), expColor1)
            Assert.equal(colorFilter.FilterColor(0x02ffffff.toInt()), expColor2)
            Assert.equal(colorFilter.FilterColor(0xffffffff.toInt()), expColor5)
        }

        test("ColorFilter Blend") {
            const color = 0xff00fffa.toInt()
            const colorFilter = ColorFilter.makeBlend(color, BlendMode.SRC)
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(~color), color)
        }


        test("ColorFilter Matrix") {
            const matrix = new Float32Array([1,0,0,0,0,
                                             0,1,0,0,0,
                                             0,0,1,0,0,
                                             0,0,0,1,0])
            const colorFilter = ColorFilter.makeMatrix(matrix.buffer)
            const expColor = 0xff00fffa.toInt()
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(expColor), expColor)
        }



        test("ColorFilter HSLAMatrix") {
            const matrix: ValueArray<float> = [1,0,0,0,0,
                                 0,1,0,0,0,
                                 0,0,1,0,0,
                                 0,0,0,1,0]
            const colorFilter = ColorFilter.makeHSLAMatrix(matrix)
            const expColor = 0xff00fffa.toInt()
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(expColor), expColor)
        }


        test("ColorFilter Lerp") {
            const srcColor = 0xffff0000.toInt()
            const dstColor = 0xffffffff.toInt()
            const src = ColorFilter.makeBlend(srcColor, BlendMode.CLEAR)
            const dst = ColorFilter.makeBlend(dstColor, BlendMode.COLOR)
            const colorFilter = ColorFilter.makeLerp(1.0f, src, dst)
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(0xaaaaaaaa.toInt()), 0xFFC6C6C6.toInt())
            const colorFilter2 = ColorFilter.makeLerp(0.0f, src, dst)
            Assert.equal(colorFilter2.FilterColor(0xaaaaaaaa.toInt()), 0)
            const colorFilter3 = ColorFilter.makeLerp(0.5f, src, dst)
            Assert.equal(colorFilter3.FilterColor(0xaaaaaaaa.toInt()), 0x80C6C6C6.toInt())
        }

        test("ColorFilter Lighting") {
            const mul = 0xff00ff00.toInt()
            const add = 0xff0000ff.toInt()
            const colorFilter = ColorFilter.makeLighting(mul, add)
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            const expColor = 0x11223344.toInt()
            const alphaMask = 0xff000000.toInt()
            const res = ((expColor & mul | add) | alphaMask) & (expColor | (~alphaMask))
            Assert.equal(colorFilter.FilterColor(expColor), res)
        }

        test("ColorFilter HighContrast") {
            const colorFilter = ColorFilter.makeHighContrast(false, InversionMode.BRIGHTNESS, 1.0)
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            const expColor = 0xff00ff00.toInt()
            Assert.equal(colorFilter.FilterColor(expColor), 0xFFFF00FF.toInt())
        }


        test("ColorFilter Table") {
            const table = new Uint8Array(256)
            table.fill(0)
            const colorFilter = ColorFilter.makeTable(table.buffer)
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(0xff00fffa.toInt()), 0)

            const table2 = new Uint8Array(256)
            table2.fill(0xFF00FF00)
            const colorFilter2 = ColorFilter.makeTable(table2.buffer)
            Assert.equal(colorFilter.FilterColor(0xff00fffa.toInt()), 0)
        }


        test("ColorFilter TableARGB") {
            const a = new Uint8Array(256)
            a.fill(0)
            const r = new Uint8Array(256)
            r.fill(0)
            const g = new Uint8Array(256)
            g.fill(0)
            const b = new Uint8Array(256)
            b.fill(0)

            const colorFilter = ColorFilter.makeTableARGB(a.buffer, r.buffer, g.buffer, b.buffer)
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            Assert.equal(colorFilter.FilterColor(0xff00fffa.toInt()), 0)
        }


        test("getLinearToSRGBGamma") {
            const colorFilter = ColorFilter.getLinearToSRGBGamma()
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            const expColor = 0xff00ff00.toInt()
            Assert.equal(colorFilter.FilterColor(expColor), expColor)
            Assert.equal(colorFilter.FilterColor(0xfffafafa.toInt()), 0xfffdfdfd.toInt())
        }

        test("getSRGBToLinearGamma") {
            const colorFilter = ColorFilter.getSRGBToLinearGamma()
            Assert.isTrue(colorFilter.IsAlphaUnchanged())
            const expColor = 0xff00ff00.toInt()
            Assert.equal(colorFilter.FilterColor(expColor), expColor)
            Assert.equal(colorFilter.FilterColor(0xfffafafa.toInt()), 0xfff4f4f4.toInt())
        }

        test("getLuma") {
            const colorFilter = ColorFilter.getLuma()
            Assert.isFalse(colorFilter.IsAlphaUnchanged())
            let expColor = 0x00ffff00.toInt()
            Assert.equal(0, colorFilter.FilterColor(expColor))
            expColor = 0xffffffff.toInt()
            Assert.equal(colorFilter.FilterColor(expColor), 0xFF000000.toInt())
        }
    }
}
