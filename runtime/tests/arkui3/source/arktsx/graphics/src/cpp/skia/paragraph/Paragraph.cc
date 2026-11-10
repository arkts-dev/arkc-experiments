/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include <cmath>

#include "Paragraph.h"
#include "Metrics.h"
#include "DartTypes.h"

#include "graphics-interop.h"

using namespace skia::textlayout;
using std::isnan;

static void deleteParagraph(Paragraph* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_Paragraph_GetFinalizer() {
    return fnPtr<Paragraph>(&deleteParagraph);
}
KOALA_INTEROP_DIRECT_0(paragraph_Paragraph_GetFinalizer, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxWidth(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getMaxWidth();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetHeight(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getHeight();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetHeight, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMinIntrinsicWidth(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getMinIntrinsicWidth();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMinIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxIntrinsicWidth(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getMaxIntrinsicWidth();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetAlphabeticBaseline(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getAlphabeticBaseline();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetAlphabeticBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetIdeographicBaseline(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getIdeographicBaseline();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetIdeographicBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetLongestLine(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->getLongestLine();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLongestLine, KFloat, KNativePointer)

KBoolean impl_paragraph_Paragraph_GetDidExceedMaxLines(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->didExceedMaxLines();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetDidExceedMaxLines, KBoolean, KNativePointer)

void impl_paragraph_Paragraph_Layout(KNativePointer parPtr, KFloat width) {
    graphics_ptr<Paragraph>(parPtr)->layout(width);
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_Layout, KNativePointer, KFloat)

void impl_paragraph_Paragraph_Paint(KNativePointer parPtr, KNativePointer canvasPtr, KFloat x, KFloat y) {
    graphics_ptr<Paragraph>(parPtr)->paint(graphics_ptr<SkCanvas>(canvasPtr), x, y);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_Paint, KNativePointer, KNativePointer, KFloat, KFloat)

KReturnArray<KFloat> impl_paragraph_Paragraph_GetRectsForRange(KNativePointer parPtr, KInt start, KInt end,
                                                                       KInt rectHeightStyle, KInt rectWidthStyle) {
    auto originalRects = graphics_ptr<Paragraph>(parPtr)->getRectsForRange(start, end,
                                                          static_cast<RectHeightStyle>(rectHeightStyle),
                                                          static_cast<RectWidthStyle>(rectWidthStyle));
    std::vector<TextBox> rects;
    for (auto& rect : originalRects) {
        if (isnan(rect.rect.fLeft) || isnan(rect.rect.fTop) || isnan(rect.rect.fRight) || isnan(rect.rect.fBottom)) {
            continue;
        }
        rects.push_back(rect);
    }
    return graphics::paragraph::returnTextBoxes(rects);
}
KOALA_INTEROP_5(paragraph_Paragraph_GetRectsForRange, KReturnArray<KFloat>, KNativePointer, KInt, KInt, KInt, KInt)

KReturnArray<KFloat> impl_paragraph_Paragraph_GetRectsForPlaceholders(KNativePointer parPtr) {
    std::vector<TextBox> rects = graphics_ptr<Paragraph>(parPtr)->getRectsForPlaceholders();
    return graphics::paragraph::returnTextBoxes(rects);
}
KOALA_INTEROP_1(paragraph_Paragraph_GetRectsForPlaceholders, KReturnArray<KFloat>, KNativePointer)

KInt impl_paragraph_Paragraph_GetGlyphPositionAtCoordinate(KNativePointer parPtr, KFloat dx, KFloat dy) {
    PositionWithAffinity p = graphics_ptr<Paragraph>(parPtr)->getGlyphPositionAtCoordinate(dx, dy);
    if (p.affinity == Affinity::kDownstream)
        return p.position;
    else
        return -p.position;
}
KOALA_INTEROP_DIRECT_3(paragraph_Paragraph_GetGlyphPositionAtCoordinate, KInt, KNativePointer, KFloat, KFloat)

void impl_paragraph_Paragraph_GetWordBoundary(KNativePointer parPtr, KInt offset, KInt result[2]) {
    SkRange<size_t> range = graphics_ptr<Paragraph>(parPtr)->getWordBoundary(offset);
    result[0] = range.start & 0xFFFFFFFF;
    result[1] = range.end & 0xFFFFFFFF;
}
KOALA_INTEROP_V3(paragraph_Paragraph_GetWordBoundary, KNativePointer, KInt, KInt*)

KReturnArray<KNativePointer> impl_paragraph_Paragraph_GetLineMetrics(KNativePointer parPtr) {
    std::vector<LineMetrics> res;
    graphics_ptr<Paragraph>(parPtr)->getLineMetrics(res);
    return graphics::paragraph::returnLineMetrics(res);
}
KOALA_INTEROP_1(paragraph_Paragraph_GetLineMetrics, KReturnArray<KNativePointer>, KNativePointer)

KInt impl_paragraph_Paragraph_GetLineNumber(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->lineNumber();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLineNumber, KInt, KNativePointer)

void impl_paragraph_Paragraph_MarkDirty(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->markDirty();
}
KOALA_INTEROP_DIRECT_V1(paragraph_Paragraph_MarkDirty, KNativePointer)

KInt impl_paragraph_Paragraph_GetUnresolvedGlyphsCount(KNativePointer parPtr) {
    return graphics_ptr<Paragraph>(parPtr)->unresolvedGlyphs();
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetUnresolvedGlyphsCount, KInt, KNativePointer)

void impl_paragraph_Paragraph_UpdateAlignment(KNativePointer parPtr, KInt textAlignment) {
    return graphics_ptr<Paragraph>(parPtr)->updateTextAlign(static_cast<TextAlign>(textAlignment));
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_UpdateAlignment, KNativePointer, KInt)

void impl_paragraph_Paragraph_UpdateFontSize(KNativePointer parPtr, KInt from, KInt to, KFloat fontSize) {
    return graphics_ptr<Paragraph>(parPtr)->updateFontSize(from, to, fontSize);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateFontSize, KNativePointer, KInt, KInt, KFloat)

void impl_paragraph_Paragraph_UpdateForegroundPaint(KNativePointer parPtr, KInt from, KInt to, KNativePointer paintPtr) {
    return graphics_ptr<Paragraph>(parPtr)->updateForegroundPaint(from, to, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateForegroundPaint, KNativePointer, KInt, KInt, KNativePointer)

void impl_paragraph_Paragraph_UpdateBackgroundPaint(KNativePointer parPtr, KInt from, KInt to, KNativePointer paintPtr) {
    return graphics_ptr<Paragraph>(parPtr)->updateBackgroundPaint(from, to, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateBackgroundPaint, KNativePointer, KInt, KInt, KNativePointer)
