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
    Paragraph,
    ParagraphBuilder,
    ParagraphStyle,
    TextStyle,
    FontCollection,
    FontMgr,
    PlaceholderStyle,
    PlaceholderAlignment,
    BaselineMode,
    RectHeightMode,
    RectWidthMode,
    Direction,
    Alignment,
    Paint,
    Surface,
    IRange,
} from "arktsx.graphics"
import {
    assertCloseTo,
    peekPixels_,
} from "./test-utils"

interface ParagraphInit {
    // @SuppressWarnings("optional-interface-property")
    style?: ParagraphStyle
    // @SuppressWarnings("optional-interface-property")
    fonts?: FontCollection
}

type ParagraphComponents = Array<string | PlaceholderStyle>

const LAYOUT_INFINITY: float = Infinity.toFloat()

function createDefaultFontCollection(): FontCollection {
    const fc = FontCollection.make()
    fc.setDefaultFontManager_(FontMgr.defaultMgr())
    return fc
}

function createPlaceholder(width: float, height: float, baseline: float = 13): PlaceholderStyle {
    return PlaceholderStyle.create(
        width,
        height,
        PlaceholderAlignment.BASE_LINE,
        BaselineMode.ALPHABETIC,
        baseline
    )
}

function normalizeComponents(components: string | ParagraphComponents): ParagraphComponents {
    if (components instanceof string) {
        return [components]
    } else {
        return components
    }
}

function makeParagraph(components: string | ParagraphComponents, init?: ParagraphInit): Paragraph {
    const builder = ParagraphBuilder.make(
        init?.style ?? ParagraphStyle.make(),
        init?.fonts ?? createDefaultFontCollection()
    )
    const parts: ParagraphComponents = normalizeComponents(components)
    parts.forEach((c: string | PlaceholderStyle) => {
        if (c instanceof string) {
            builder.addText(c)
        } else {
            builder.addPlaceholder(c)
        }
    })
    return builder.build()
}

export function main(): void {
    suite("Paragraph") {
        test("Paragraph can be created") {
            const paragraph = makeParagraph("Simple paragraph")
            Assert.isDefined(paragraph)
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(paragraph instanceof Paragraph)
        }

        test("Can layout Paragraph") {
            const getParagraph = () => makeParagraph(
                "Some other text\n Some much much much much much longer text"
            )
            let paragraph = getParagraph()

            paragraph.layout(LAYOUT_INFINITY)
            Assert.equal(paragraph.maxWidth, LAYOUT_INFINITY)
            Assert.isTrue(paragraph.height > 0)
            Assert.isTrue(paragraph.longestLine > 0)
            Assert.equal(paragraph.lineNumber, 2)

            paragraph = getParagraph()
            paragraph.layout(40)
            Assert.equal(paragraph.maxWidth, 40)
            Assert.isTrue(paragraph.height > 0)
            assertCloseTo(paragraph.longestLine, 30, 10) // 30 +- 10 due to font differences
            Assert.isTrue(paragraph.lineNumber > 2)

            const paragraph2 = getParagraph()
            paragraph2.layout(100)
            Assert.equal(paragraph2.maxWidth, 100)
            Assert.isTrue(paragraph2.height < paragraph.height)
            assertCloseTo(paragraph2.longestLine, 90, 10) // 90 +- 10 due to font differences
            Assert.isTrue(paragraph2.lineNumber < paragraph.lineNumber)
        }

        test("Word boundaries") {
            let paragraph = makeParagraph("First line\nSecond line")
            paragraph.layout(LAYOUT_INFINITY)
            let boundaries = paragraph.getWordBoundary(18)
            Assert.equal(boundaries.start, 18)
            Assert.equal(boundaries.end, 22)
            boundaries = paragraph.getWordBoundary(2)
            Assert.equal(boundaries.start, 0)
            Assert.equal(boundaries.end, 5)
            boundaries = paragraph.getWordBoundary(22)
            Assert.equal(boundaries.start, 22)
            Assert.equal(boundaries.end, 22)

            paragraph = makeParagraph("тест параграфа")
            paragraph.layout(LAYOUT_INFINITY)
            boundaries = paragraph.getWordBoundary(0)
            Assert.equal(boundaries.start, 0)
            Assert.equal(boundaries.end, 4)
            boundaries = paragraph.getWordBoundary(1)
            Assert.equal(boundaries.start, 0)
            Assert.equal(boundaries.end, 4)
            boundaries = paragraph.getWordBoundary(13)
            Assert.equal(boundaries.start, 5)
            Assert.equal(boundaries.end, 14)
        }

        test("TextBox is working") {
            let paragraph = makeParagraph("First line")
            paragraph.layout(LAYOUT_INFINITY)
            let rects = paragraph.getRectsForRange(1, 3, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            Assert.equal(rects.length, 1)
            Assert.isTrue(rects[0].rect.left > 0)
            Assert.isTrue(rects[0].rect.right > rects[0].rect.left)
            Assert.equal(rects[0].direction, Direction.LTR)
            Assert.equal(paragraph.rectsForPlaceholders.length, 0)

            paragraph = makeParagraph("Первая линия")
            paragraph.layout(LAYOUT_INFINITY)
            rects = paragraph.getRectsForRange(1, 3, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            Assert.equal(rects.length, 1)
            Assert.isTrue(rects[0].rect.left > 0)
            Assert.isTrue(rects[0].rect.right > rects[0].rect.left)
            Assert.equal(rects[0].direction, Direction.LTR)
            Assert.equal(paragraph.rectsForPlaceholders.length, 0)

            const placeholder = createPlaceholder(100, 20)
            paragraph = makeParagraph([placeholder, "\nFirst line\nSecond line"])
            paragraph.layout(LAYOUT_INFINITY)
            rects = paragraph.getRectsForRange(2, 24, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            Assert.equal(rects.length, 2)
            rects.forEach(range => {
                Assert.isTrue(range.rect.left < range.rect.right)
                Assert.isTrue(range.rect.top < range.rect.bottom)
            })
            const placeholderRects = paragraph.rectsForPlaceholders
            Assert.equal(placeholderRects.length, 1)
            const placeholderRect = placeholderRects[0].rect
            assertCloseTo(placeholderRect.right - placeholderRect.left, 100)
            assertCloseTo(placeholderRect.bottom - placeholderRect.top, 20)
            Assert.equal(placeholderRects[0].direction, Direction.LTR)
        }

        test("Paragraph measurement") {
            const paragraphL = makeParagraph("-")
            const style = ParagraphStyle.make()
            style.maxLinesCount = 2
            const paragraphH = makeParagraph("-\n--\u{ffff}\n hidden line", { style: style })
            paragraphL.layout(LAYOUT_INFINITY)
            paragraphH.layout(1000)
            Assert.equal(paragraphL.maxWidth, LAYOUT_INFINITY)
            Assert.equal(paragraphH.maxWidth, 1000)
            Assert.isTrue(paragraphH.height > paragraphL.height)
            Assert.isTrue(paragraphH.minIntrinsicWidth > paragraphL.minIntrinsicWidth)
            Assert.isTrue(paragraphH.maxIntrinsicWidth > paragraphL.maxIntrinsicWidth)
            Assert.equal(paragraphH.alphabeticBaseline, paragraphL.alphabeticBaseline)
            Assert.equal(paragraphH.ideographicBaseline, paragraphL.ideographicBaseline)
            Assert.isTrue(paragraphH.longestLine > paragraphL.longestLine)
            Assert.equal(paragraphL.unresolvedGlyphsCount, 0)
            Assert.equal(paragraphH.unresolvedGlyphsCount, 1)
            Assert.equal(paragraphL.lineNumber, 1)
            Assert.equal(paragraphH.lineNumber, 2)
            Assert.isFalse(paragraphL.didExceedMaxLines)
            Assert.isTrue(paragraphH.didExceedMaxLines)

            const linesL = paragraphL.lineMetrics
            const linesH = paragraphH.lineMetrics
            Assert.equal(linesL.length, 1)
            Assert.equal(linesH.length, 2)
            Assert.equal(linesH[0].endIncludingNewline, 2)
            Assert.equal(linesL[0].startIndex, linesH[0].startIndex)
            Assert.equal(linesL[0].endIndex, linesH[0].endIndex)
            Assert.equal(linesL[0].endExcludingWhitespaces, linesH[0].endExcludingWhitespaces)
            Assert.equal(linesL[0].isHardBreak, linesH[0].isHardBreak)
        }

        test("Paragraph can be updated") {
            const checkAlignment = (alignment: Alignment, pos: number) => {
                const paragraph = makeParagraph("|")
                paragraph.updateAlignment(alignment)
                paragraph.layout(50)
                const rect = paragraph.getRectsForRange(0, 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)[0].rect
                assertCloseTo(rect.left, pos, 5)
            }
            checkAlignment(Alignment.LEFT, 0)
            checkAlignment(Alignment.CENTER, 25)
            checkAlignment(Alignment.RIGHT, 45)

            const getParagraph = () => {
                const style = ParagraphStyle.make()
                const tStyle = TextStyle.make()
                tStyle.fontSize = 10
                style.textStyle = tStyle
                return makeParagraph("0", { style: style })
            }
            let paragraph = getParagraph()
            paragraph.updateFontSize(0, 1, 100)
            paragraph.layout(LAYOUT_INFINITY)
            let rect = paragraph.getRectsForRange(0, 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)[0].rect
            Assert.isTrue((rect.right - rect.left) > 50)
            paragraph = getParagraph()
            paragraph.updateFontSize(0, 1, 5)
            paragraph.layout(LAYOUT_INFINITY)
            rect = paragraph.getRectsForRange(0, 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)[0].rect
            Assert.isTrue((rect.right - rect.left) < 10)

            const foregroundPaint = Paint.make()
            foregroundPaint.color = 0xffff00ff.toInt()
            const backgroundPaint = Paint.make()
            backgroundPaint.color = 0xff000000.toInt()
            paragraph = makeParagraph("Test")
            paragraph.updateForegroundPaint(0, 4, foregroundPaint)
            paragraph.updateBackgroundPaint(0, 4, backgroundPaint)
            paragraph.layout(LAYOUT_INFINITY)
            let width: int = Math.trunc(paragraph.longestLine).toInt()
            let height: int = Math.trunc(paragraph.height).toInt()
            const surface = Surface.makeRasterN32Premul(width, height)
            paragraph.paint(surface.canvas, 0, 0)
            const image = surface.makeImageSnapshot()
            const pixmap = image.peekPixels_()
            Assert.isDefined(pixmap)
            const info = pixmap!.info
            let hasColor = false
            for (let y = 0; y < info.height; ++y) {
                for (let x = 0; x < info.width; ++x) {
                    const color = pixmap.getColor(x, y)
                    if (color != 0xff000000.toInt()) {
                        hasColor = true
                        break
                    }
                }
                if (hasColor) {
                    break
                }
            }
            Assert.isTrue(hasColor)
        }

        test("Paragraph primitives") {
            const paragraph = makeParagraph("Test string")
            paragraph.layout(60)
            Assert.equal(paragraph.getGlyphPositionAtCoordinate(17, 17), paragraph.getGlyphPositionAtCoordinate(17, 17))
            const boundary = paragraph.getWordBoundary(2)
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(boundary instanceof IRange)
            const range = paragraph.getRectsForRange(0, 3, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            Assert.equal(range.length, 1)
            Assert.equal(range[0].direction, Direction.LTR)
        }
    }
}
