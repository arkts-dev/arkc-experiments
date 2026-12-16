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
    TextStyle,
    ParagraphBuilder,
    ParagraphStyle,
    FontCollection,
    FontMgr,
    FontStyleBase,
    FontWeight,
    FontWidth,
    FontSlant,
    Paint,
    BaselineMode,
    TextDecorationStyle,
} from "arktsx.graphics"

const LAYOUT_INFINITY: float = Infinity.toFloat()

function createDefaultFontCollection(): FontCollection {
    const fontCollection = FontCollection.make()
    fontCollection.setDefaultFontManager_(FontMgr.defaultMgr())
    return fontCollection
}

export function main(): void {
    suite("TextStyle") {
        test("can set size") {
            const textStyle = TextStyle.make()
            textStyle.color = 0xFF008800.toInt()
            textStyle.fontSize = 14

            const paragraph1 = ParagraphBuilder
                .make(ParagraphStyle.make(), createDefaultFontCollection())
                .pushStyle(textStyle)
                .addText("Some text")
                .popStyle()
                .build()
            paragraph1.layout(LAYOUT_INFINITY)

            textStyle.fontSize = 20

            const paragraph2 = ParagraphBuilder
                .make(ParagraphStyle.make(), createDefaultFontCollection())
                .pushStyle(textStyle)
                .addText("Some text")
                .popStyle()
                .build()
            paragraph2.layout(LAYOUT_INFINITY)

            Assert.isTrue(paragraph2.height > paragraph1.height)
        }

        test("basic properties roundtrip") {
            const textStyle = TextStyle.make()

            textStyle.color = 0xFF112233.toInt()
            textStyle.fontSize = 18
            textStyle.baselineShift = 2.5f
            textStyle.letterSpacing = 1.25f
            textStyle.wordSpacing = 2.0f
            textStyle.locale = "en-US"
            textStyle.baselineMode = BaselineMode.IDEOGRAPHIC

            const fontStyle = FontStyleBase.create(
                FontWeight.BOLD.valueOf(),
                FontWidth.EXPANDED.valueOf(),
                FontSlant.ITALIC
            )
            textStyle.setFontStyle(fontStyle)

            Assert.equal(textStyle.color, 0xFF112233.toInt())
            Assert.equal(textStyle.fontSize, 18)
            Assert.equal(textStyle.baselineShift, 2.5)
            Assert.equal(textStyle.letterSpacing, 1.25)
            Assert.equal(textStyle.wordSpacing, 2.0)
            Assert.equal(textStyle.locale, "en-US")
            Assert.equal(textStyle.baselineMode, BaselineMode.IDEOGRAPHIC.valueOf())

            const gotStyle = textStyle.fontStyle
            Assert.equal(gotStyle.weight, FontWeight.BOLD.valueOf())
            Assert.equal(gotStyle.width, FontWidth.EXPANDED.valueOf())
            Assert.equal(gotStyle.slant, FontSlant.ITALIC)
        }

        test("foreground and background paints") {
            const textStyle = TextStyle.make()
            const fg = Paint.make()
            fg.color = 0xFF00FF00.toInt()
            const bg = Paint.make()
            bg.color = 0xFFFF0000.toInt()

            textStyle.foreground = fg
            textStyle.background = bg

            const gotFg = textStyle.foreground
            const gotBg = textStyle.background
            Assert.isDefined(gotFg)
            Assert.isDefined(gotBg)
            Assert.isTrue(Paint.equals(fg, gotFg!))
            Assert.isTrue(Paint.equals(bg, gotBg!))

            textStyle.foreground = undefined
            textStyle.background = undefined
            Assert.isTrue(textStyle.foreground == undefined)
            Assert.isTrue(textStyle.background == undefined)
        }

        test("font families and height override") {
            const textStyle = TextStyle.make()

            Assert.isTrue(Number.isNaN(textStyle.height))
            textStyle.setHeight(true, 1.4f)
            Assert.equal(textStyle.height, 1.4f)

            textStyle.setFontFamilies(["Roboto", "Sans"])
            const families = textStyle.fontFamilies
            Assert.equal(families.length, 2)
            Assert.equal(families[0], "Roboto")
            Assert.equal(families[1], "Sans")
        }

        test("shadows and font features") {
            const textStyle = TextStyle.make()

            Assert.equal(textStyle.shadowsCount, 0)
            textStyle.addShadow(0xFF0000FF.toInt(), 1, 2, 3)
            Assert.equal(textStyle.shadowsCount, 1)
            textStyle.clearShadows()
            Assert.equal(textStyle.shadowsCount, 0)

            Assert.equal(textStyle.fontFeaturesSize, 0)
            textStyle.addFontFeature("liga", 1)
            textStyle.addFontFeature("kern", 0)
            Assert.equal(textStyle.fontFeaturesSize, 2)
            textStyle.clearFontFeatures()
            Assert.equal(textStyle.fontFeaturesSize, 0)
        }

        test("decoration style and placeholder flag") {
            const textStyle = TextStyle.make()
            const intView = new Int32Array(4)

            textStyle.setDecorationStyle(
                true,
                false,
                true,
                true,
                0xFF123456.toInt(),
                TextDecorationStyle.DOTTED,
                1.25
            )
            textStyle.getDecorationStyle(intView.buffer)

            Assert.isTrue((intView[0].toInt() & (1 << 0)) != 0)
            Assert.isTrue((intView[0].toInt() & (1 << 2)) != 0)
            Assert.isTrue((intView[0].toInt() & (1 << 3)) != 0)
            Assert.equal(intView[1], 0xFF123456.toInt())
            Assert.equal(intView[2], TextDecorationStyle.DOTTED.valueOf())

            const floatView = new Float32Array(intView.buffer)
            Assert.equal(floatView[3], 1.25f)

            Assert.isFalse(textStyle.placeholder)
            textStyle.setPlaceholder()
            Assert.isTrue(textStyle.placeholder)
        }

        test("font metrics are available") {
            const textStyle = TextStyle.make()
            const metrics = textStyle.fontMetrics

            console.log("Font metrics:")
            console.log(" top:", metrics.top)
            console.log(" ascent:", metrics.ascent)
            console.log(" descent:", metrics.descent)
            console.log(" bottom:", metrics.bottom)

            Assert.isTrue(!Number.isNaN(metrics.top))
            Assert.isTrue(!Number.isNaN(metrics.ascent))
            Assert.isTrue(!Number.isNaN(metrics.descent))
            Assert.isTrue(!Number.isNaN(metrics.bottom))
            Assert.isTrue(metrics.top < 0, "top < 0")
            Assert.isTrue(metrics.bottom > 0, "bottom > 0")
            Assert.isTrue(metrics.ascent <= metrics.descent, "ascent <= descent")
        }
    }
}
