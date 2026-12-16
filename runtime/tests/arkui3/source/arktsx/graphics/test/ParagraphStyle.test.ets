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
    Alignment,
    Direction,
    ParagraphStyle,
    StrutStyle,
    TextIndent,
    TextStyle,
    HeightMode,
} from "arktsx.graphics"

export function main(): void {
    suite("ParagraphStyle") {
        test("Default ParagraphStyle") {
            const style = ParagraphStyle.make()

            const strutStyle = style.strutStyle
            const defaultStrutStyle = StrutStyle.make()
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(strutStyle instanceof StrutStyle)
            Assert.isTrue(strutStyle.equals(defaultStrutStyle))

            const textStyle = style.textStyle
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(textStyle instanceof TextStyle)
            const defaultTextStyle = TextStyle.make()
            Assert.isTrue(textStyle.equals(defaultTextStyle))

            Assert.equal(style.direction, Direction.LTR)
            Assert.equal(style.alignment, Alignment.START)
            Assert.equal(style.effectiveAlignment, Alignment.LEFT)
            Assert.equal(style.maxLinesCount, 0xffffffff.toInt())
            Assert.isTrue(style.unlimitedLines)
            Assert.equal(style.ellipsis, "")
            Assert.isFalse(style.ellipsized)
            Assert.equal(style.height, 1f)
            Assert.equal(style.heightMode, HeightMode.ALL)
            Assert.isTrue(style.hintingEnabled)
            Assert.equal(style.textIndent.firstLine, 0f)
            Assert.equal(style.textIndent.restLine, 0f)
        }

        test("Equals test") {
            const style = ParagraphStyle.make()
            Assert.isTrue(style.equals(style))
            const style2 = ParagraphStyle.make()
            Assert.isTrue(style.equals(style2))
            style2.height = style2.height + 1f
            Assert.isFalse(style.equals(style2))
            style.height = style.height + 1f
            Assert.isTrue(style2.equals(style))
        }

        test("Getters and setters test") {
            const style = ParagraphStyle.make()

            const makeStrutStyle1 = () => makeStrutStyle(15.1f, ["Georgia"], 1.5f)
            const makeStrutStyle2 = () => makeStrutStyle(25f, ["serif", "cursive"], 5f)
            style.strutStyle = makeStrutStyle1()
            Assert.isTrue(style.strutStyle.equals(makeStrutStyle1()))
            style.strutStyle = makeStrutStyle2()
            Assert.isTrue(style.strutStyle.equals(makeStrutStyle2()))

            const makeTextStyle1 = () => makeTextStyle(45.5f, 5.1f, 10.3f, 6.9f)
            const makeTextStyle2 = () => makeTextStyle(100f, 15f, 1f, 20f)
            Assert.isTrue(makeTextStyle1().equals(makeTextStyle1()))
            style.textStyle = makeTextStyle1()
            Assert.isTrue(style.textStyle.equals(style.textStyle))
            style.textStyle = makeTextStyle2()
            Assert.isTrue(style.textStyle.equals(makeTextStyle2()))

            style.direction = Direction.RTL
            Assert.equal(style.direction, Direction.RTL)
            style.direction = Direction.LTR
            Assert.equal(style.direction, Direction.LTR)

            style.alignment = Alignment.CENTER
            Assert.equal(style.alignment, Alignment.CENTER)
            style.alignment = Alignment.END
            Assert.equal(style.alignment, Alignment.END)

            style.maxLinesCount = 1
            Assert.equal(style.maxLinesCount, 1)
            style.maxLinesCount = 5
            Assert.equal(style.maxLinesCount, 5)
            Assert.isFalse(style.unlimitedLines)

            style.ellipsis = "ы🙂"
            Assert.equal(style.ellipsis, "ы🙂")
            style.ellipsis = "..."
            Assert.equal(style.ellipsis, "...")
            Assert.isTrue(style.ellipsized)

            style.height = 45.5f
            Assert.equal(style.height, 45.5f)
            style.height = 100f
            Assert.equal(style.height, 100f)

            style.heightMode = HeightMode.DISABLE_FIRST_ASCENT
            Assert.equal(style.heightMode, HeightMode.DISABLE_FIRST_ASCENT)
            style.heightMode = HeightMode.DISABLE_ALL
            Assert.equal(style.heightMode, HeightMode.DISABLE_ALL)

            style.disableHinting()
            Assert.isFalse(style.hintingEnabled)

            /* TextIndent was deleted in Skia 152
            const makeIndent1 = () => new TextIndent(0.5f, 2.5f)
            const makeIndent2 = () => new TextIndent(10f, 5f)
            style.textIndent = makeIndent1()
            Assert.equal(style.textIndent.firstLine, makeIndent1().firstLine)
            Assert.equal(style.textIndent.restLine, makeIndent1().restLine)
            style.textIndent = makeIndent2()
            Assert.equal(style.textIndent.firstLine, makeIndent2().firstLine)
            Assert.equal(style.textIndent.restLine, makeIndent2().restLine)

            const model = ParagraphStyle.make()
            model.textIndent = new TextIndent(10f, 5f)
            model.disableHinting()
            model.heightMode = HeightMode.DISABLE_ALL
            model.height = 100f
            model.ellipsis = "..."
            model.maxLinesCount = 5
            model.alignment = Alignment.END
            model.direction = Direction.LTR
            model.textStyle = makeTextStyle2()
            model.strutStyle = makeStrutStyle2()
            Assert.isTrue(model.equals(style))
            */
        }
    }
}

function makeStrutStyle(fontSize: float, fontFamilies: Array<string>, height: float): StrutStyle {
    const strutStyle = StrutStyle.make()
    strutStyle.fontSize = fontSize
    strutStyle.fontFamilies = fontFamilies
    strutStyle.height = height
    return strutStyle
}

function makeTextStyle(fontSize: float, letterSpacing: float, baselineShift: float, wordSpacing: float): TextStyle {
    const textStyle = TextStyle.make()
    textStyle.fontSize = fontSize
    textStyle.letterSpacing = letterSpacing
    textStyle.baselineShift = baselineShift
    textStyle.wordSpacing = wordSpacing
    return textStyle
}
