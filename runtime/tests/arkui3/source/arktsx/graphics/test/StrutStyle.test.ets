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
    StrutStyle,
    FontWeight,
    FontWidth,
    FontSlant,
    FontStyleBase,
} from "arktsx.graphics"

function defaultFontStyle(): FontStyleBase {
    return FontStyleBase.create(
        FontWeight.NORMAL.valueOf(),
        FontWidth.NORMAL.valueOf(),
        FontSlant.UPRIGHT
    )
}

export function main(): void {
    suite("StrutStyle") {
        test("StrutStyle can be created") {
            const strutStyle = StrutStyle.make()
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(strutStyle instanceof StrutStyle)
            Assert.equal(strutStyle.fontFamilies.length, 0)
            Assert.equal(strutStyle.fontStyle.weight, defaultFontStyle().weight)
            Assert.equal(strutStyle.fontStyle.width, defaultFontStyle().width)
            Assert.equal(strutStyle.fontStyle.slant, defaultFontStyle().slant)
            Assert.equal(strutStyle.fontSize, 14)
            Assert.equal(strutStyle.height, 1)
            Assert.equal(strutStyle.leading, -1)
            Assert.isFalse(strutStyle.enabled)
            Assert.isFalse(strutStyle.heightForced)
            Assert.isFalse(strutStyle.heightOverridden)

            const strutStyle2 = StrutStyle.make()
            Assert.isTrue(strutStyle.equals(strutStyle2))
            strutStyle.fontSize = strutStyle.fontSize + 10f
            Assert.isFalse(strutStyle.equals(strutStyle2))
        }

        test("Getters and setters test") {
            const strutStyle = StrutStyle.make()
            strutStyle.fontFamilies = []
            Assert.equal(strutStyle.fontFamilies.length, 0)
            strutStyle.fontFamilies = ["я🙂", "cursive"]
            Assert.deepEqual(strutStyle.fontFamilies, ["я🙂", "cursive"])
            strutStyle.fontFamilies = ["Georgia", "serif"]
            Assert.deepEqual(strutStyle.fontFamilies, ["Georgia", "serif"])

            strutStyle.fontStyle = FontStyleBase.create(FontWeight.BOLD.valueOf(), FontWidth.NORMAL.valueOf(), FontSlant.UPRIGHT)
            Assert.equal(strutStyle.fontStyle.weight, FontWeight.BOLD.valueOf())
            strutStyle.fontStyle = FontStyleBase.create(FontWeight.NORMAL.valueOf(), FontWidth.NORMAL.valueOf(), FontSlant.ITALIC)
            Assert.equal(strutStyle.fontStyle.slant, FontSlant.ITALIC)
            const customFontStyle = FontStyleBase.create(FontWeight.EXTRA_BOLD.valueOf(), 9, FontSlant.OBLIQUE)
            strutStyle.fontStyle = customFontStyle
            Assert.equal(strutStyle.fontStyle.weight, customFontStyle.weight)
            Assert.equal(strutStyle.fontStyle.width, customFontStyle.width)
            Assert.equal(strutStyle.fontStyle.slant, customFontStyle.slant)

            strutStyle.fontSize = 0f
            Assert.equal(strutStyle.fontSize, 0f)
            strutStyle.fontSize = 78f
            Assert.equal(strutStyle.fontSize, 78f)

            strutStyle.height = 0f
            Assert.equal(strutStyle.height, 0f)
            strutStyle.height = 456f
            Assert.equal(strutStyle.height, 456f)

            strutStyle.leading = 0f
            Assert.equal(strutStyle.leading, 0f)
            strutStyle.leading = 123f
            Assert.equal(strutStyle.leading, 123f)

            Assert.isFalse(strutStyle.enabled)
            strutStyle.enabled = !strutStyle.enabled
            Assert.isTrue(strutStyle.enabled)

            Assert.isFalse(strutStyle.heightForced)
            strutStyle.heightForced = !strutStyle.heightForced
            Assert.isTrue(strutStyle.heightForced)

            Assert.isFalse(strutStyle.heightOverridden)
            strutStyle.heightOverridden = !strutStyle.heightOverridden
            Assert.isTrue(strutStyle.heightOverridden)

            const model = StrutStyle.make()
            model.heightOverridden = true
            model.heightForced = true
            model.enabled = true
            model.leading = 123f
            model.height = 456f
            model.fontSize = 78f
            model.fontStyle = customFontStyle
            model.fontFamilies = ["Georgia", "serif"]
            Assert.isTrue(model.equals(strutStyle))
        }
    }
}
