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
import {
    ParagraphBuilder,
    Paragraph,
    ParagraphStyle,
    FontCollection,
    FontMgr,
} from "arktsx.graphics"

function createFontCollection(): FontCollection {
    const fc = FontCollection.make()
    fc.setDefaultFontManager_(FontMgr.defaultMgr())
    return fc
}

function makeParagraph(text: string): Paragraph {
    const fc = createFontCollection()
    const builder = ParagraphBuilder.make(ParagraphStyle.make(), fc)
    builder.addText(text)
    return builder.build()
}

export function main(): void {
    suite("LineMetrics") {
        test("lineMetrics from single line paragraph") {
            const paragraph = makeParagraph("Hello world")
            paragraph.layout(1000)
            const lines = paragraph.lineMetrics
            Assert.equal(lines.length, 1)
            const line = lines[0]
            Assert.isTrue(line.startIndex >= 0)
            Assert.isTrue(line.endIndex > 0)
            Assert.isTrue(line.endIndex <= 11)
            Assert.isTrue(line.width > 0)
            Assert.isTrue(line.height > 0)
            Assert.isTrue(line.baseline > 0)
        }

        test("lineMetrics from multiline paragraph") {
            const paragraph = makeParagraph("First line\nSecond line\nThird line")
            paragraph.layout(1000)
            const lines = paragraph.lineMetrics
            Assert.equal(lines.length, 3)

            // First line should start at 0
            Assert.equal(lines[0].startIndex, 0)
            Assert.isTrue(lines[0].isHardBreak)

            // Each subsequent line should start after the previous one
            Assert.isTrue(lines[1].startIndex > lines[0].startIndex)
            Assert.isTrue(lines[2].startIndex > lines[1].startIndex)

            // Lines should be in order
            Assert.isTrue(lines[1].startIndex >= lines[0].endIndex)
            Assert.isTrue(lines[2].startIndex >= lines[1].endIndex)
        }

        test("lineMetrics attributes accessible") {
            const paragraph = makeParagraph("Test")
            paragraph.layout(1000)
            const line = paragraph.lineMetrics[0]
            Assert.isDefined(line.startIndex)
            Assert.isDefined(line.endIndex)
            Assert.isDefined(line.endExcludingWhitespaces)
            Assert.isDefined(line.endIncludingNewline)
            Assert.isDefined(line.height)
            Assert.isDefined(line.width)
            Assert.isDefined(line.left)
            Assert.isDefined(line.baseline)
            Assert.isDefined(line.lineNumber)
        }
    }
}
