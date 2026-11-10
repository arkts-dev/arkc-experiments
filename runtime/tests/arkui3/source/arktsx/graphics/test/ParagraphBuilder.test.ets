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
import { ParagraphBuilder, ParagraphStyle, FontCollection, FontMgr, TextStyle } from "arktsx.graphics"

function createFontCollection(): FontCollection {
    const fc = FontCollection.make()
    fc.setDefaultFontManager_(FontMgr.defaultMgr())
    return fc
}

export function main(): void {
    suite("ParagraphBuilder") {
        test("make") {
            const fc = createFontCollection()
            const builder = ParagraphBuilder.make(ParagraphStyle.make(), fc)
            Assert.isDefined(builder)
        }

        test("pushStyle and addText") {
            const fc = createFontCollection()
            const builder = ParagraphBuilder.make(ParagraphStyle.make(), fc)
            const style = TextStyle.make()
            style.fontSize = 20
            builder.pushStyle(style)
            builder.addText("Hello world")
            const paragraph = builder.build()
            Assert.isDefined(paragraph)
        }

        test("build returns Paragraph") {
            const fc = createFontCollection()
            const builder = ParagraphBuilder.make(ParagraphStyle.make(), fc)
            builder.addText("Test paragraph text")
            const paragraph = builder.build()
            Assert.isDefined(paragraph)
            paragraph.layout(200)
            Assert.isTrue(paragraph.height > 0)
        }
    }
}
