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
    FontWeight,
    FontWidth,
    FontSlant,
    FontStyleBase,
} from "arktsx.graphics"

export function main(): void {
    suite("FontStyle") {
        test("FontStyle pieces") {
            const normal = TextStyle.make()
                .setFontStyle(FontStyleBase.create(
                    FontWeight.NORMAL.valueOf(),
                    FontWidth.NORMAL.valueOf(),
                    FontSlant.UPRIGHT
                ))

            const boldItalic = TextStyle.make()
                .setFontStyle(FontStyleBase.create(
                    FontWeight.BOLD.valueOf(),
                    FontWidth.NORMAL.valueOf(),
                    FontSlant.ITALIC
                ))

            Assert.equal(normal.fontStyle.weight, FontWeight.NORMAL.valueOf())
            Assert.equal(normal.fontStyle.width, FontWidth.NORMAL.valueOf())
            Assert.equal(normal.fontStyle.slant, FontSlant.UPRIGHT)

            Assert.equal(boldItalic.fontStyle.weight, FontWeight.BOLD.valueOf())
            Assert.equal(boldItalic.fontStyle.width, FontWidth.NORMAL.valueOf())
            Assert.equal(boldItalic.fontStyle.slant, FontSlant.ITALIC)
        }
    }
}
