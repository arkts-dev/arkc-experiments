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
import { Font, Typeface, FontEdging, FontHinting, Paint } from "arktsx.graphics"

export function main(): void {
    suite("Font") {
        test("Font can be created") {
            // makeDefault
            const font = Font.makeDefault()
            Assert.isDefined(font)
            Assert.equal(font.size, 12.0f)

            // makeTypeface
            const typeface = Typeface.makeDefault()
            const fontTypeface = Font.makeTypeface(typeface)
            Assert.isDefined(fontTypeface)

            // makeTypefaceSize
            const fontTypefaceSize = Font.makeTypefaceSize(typeface, 50.0f)
            Assert.isDefined(fontTypefaceSize)
            Assert.equal(fontTypefaceSize.size, 50.0f)

            // makeTypefaceSizeScaleSkew
            const fontTypefaceSizeScaleSkew = Font.makeTypefaceSizeScaleSkew(typeface, 10.0f, 3.0f, 2.0f)
            Assert.isDefined(fontTypefaceSizeScaleSkew)
            Assert.equal(fontTypefaceSizeScaleSkew.scaleX, 3.0f)
            Assert.equal(fontTypefaceSizeScaleSkew.skewX, 2.0f)

            // makeClone
            const clone = fontTypefaceSizeScaleSkew.makeClone()
            Assert.isDefined(clone)
            Assert.isTrue(fontTypefaceSizeScaleSkew.equals(clone))
            Assert.equal(clone.scaleX, 3.0f)
            Assert.equal(clone.skewX, 2.0f)
        }

        test("Getters and setters test") {
            const font = Font.makeDefault()

            font.areBitmapsEmbedded = true
            Assert.isTrue(font.areBitmapsEmbedded)
            font.areBitmapsEmbedded = false
            Assert.isFalse(font.areBitmapsEmbedded)

            font.areMetricsLinear = true
            Assert.isTrue(font.areMetricsLinear)
            font.areMetricsLinear = false
            Assert.isFalse(font.areMetricsLinear)

            font.edging = FontEdging.ALIAS
            Assert.equal(font.edging, FontEdging.ALIAS)
            font.edging = FontEdging.ANTI_ALIAS
            Assert.equal(font.edging, FontEdging.ANTI_ALIAS)

            font.hinting = FontHinting.NONE
            Assert.equal(font.hinting, FontHinting.NONE)
            font.hinting = FontHinting.NORMAL
            Assert.equal(font.hinting, FontHinting.NORMAL)
        }

        test("measureText") {
            const font = Font.makeDefault()
            const paint = Paint.make()
            const bounds = font.measureText("Hello", paint)
            Assert.isDefined(bounds)
            Assert.isTrue(bounds.right > bounds.left)
        }

        test("measureTextWidth") {
            const font = Font.makeDefault()
            const paint = Paint.make()
            const width = font.measureTextWidth("Hello", paint)
            Assert.isTrue(width > 0)
        }

        test("typeface getter") {
            const typeface = Typeface.makeDefault()
            const font = Font.makeTypeface(typeface)
            const tf = font.typeface
            Assert.isDefined(tf)
        }

        test("metrics") {
            const font = Font.makeDefault()
            const metrics = font.metrics
            Assert.isDefined(metrics)
            // Metrics should have non-zero ascent/descent for default font
            Assert.isTrue(metrics.ascent < 0)
            Assert.isTrue(metrics.descent > 0)
        }

        test("spacing") {
            const font = Font.makeDefault()
            const spacing = font.spacing
            Assert.isTrue(spacing > 0)
        }
    }
}
