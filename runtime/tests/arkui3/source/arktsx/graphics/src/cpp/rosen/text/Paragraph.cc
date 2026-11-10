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
#include <info/application_target_sdk_version.h>
#include "rosen-interop.h"

namespace Typography {
KReturnArray<KFloat> convertTextBoxes(OH_Drawing_TextBox* rects) {
    std::vector<TextBox> result;
    auto size = OH_Drawing_GetSizeOfTextBox(rects);

    for (int i = 0; i < size; i++) {
        auto left = OH_Drawing_GetLeftFromTextBox(rects, i);
        auto right = OH_Drawing_GetRightFromTextBox(rects, i);
        auto top = OH_Drawing_GetTopFromTextBox(rects, i);
        auto bottom = OH_Drawing_GetBottomFromTextBox(rects, i);
        auto direction = OH_Drawing_GetTextDirectionFromTextBox(rects, i);
        if (!isnan(left) && !isnan(right) && !isnan(top) && !isnan(bottom)) {
            result.push_back(Typography::TextBox(left, right, top, bottom, direction));
        }
    }

    OH_Drawing_TypographyDestroyTextBox(rects);
    return convertTextBoxes(result);
}

KReturnArray<KFloat> convertTextBoxes(const std::vector<TextBox> &textBoxes) {
    size_t size = textBoxes.size();
    KFloat* returnBuffer = new KFloat[size * 5 + 1];
    returnBuffer[0] = static_cast<KFloat>(size);
    for (size_t i = 0; i < size; ++i) {
        const TextBox& box = textBoxes[i];
        size_t baseIndex = i * 5 + 1;
        returnBuffer[baseIndex + 0] = box.left;
        returnBuffer[baseIndex + 1] = box.top;
        returnBuffer[baseIndex + 2] = box.right;
        returnBuffer[baseIndex + 3] = box.bottom;
        returnBuffer[baseIndex + 4] = static_cast<KFloat>(box.direction);
    }
    return KReturnArray<KFloat> {
        returnBuffer,
        size * 5 + 1,
        [](KFloat* ptr) {
            if (ptr != nullptr) {
                delete[] ptr;
            }
        }
    };
}

KReturnArray<KNativePointer> convertLineMetrics(OH_Drawing_LineMetrics* lineMetrics) {
    size_t size = OH_Drawing_LineMetricsGetSize(lineMetrics);

    KNativePointer* returnBuffer = new KNativePointer[size + 1];
    returnBuffer[0] = reinterpret_cast<KNativePointer>(size);
    for (size_t i = 0; i < size; i++) {
        auto item = new OH_Drawing_LineMetrics();
        *item = lineMetrics[i];
        returnBuffer[i + 1] = reinterpret_cast<KNativePointer>(item);
    }
    OH_Drawing_DestroyLineMetrics(lineMetrics);
    
    return KReturnArray<KNativePointer> {
        returnBuffer,
        size + 1,
        [](KNativePointer* ptr) {
            if (ptr) {
                delete[] ptr;
            }
        }
    };
}
}

static void deleteParagraph(OH_Drawing_Typography* instance) {
    graphics_unregister_ptr(instance);
    OH_Drawing_DestroyTypography(instance);
}

KNativePointer impl_paragraph_Paragraph_GetFinalizer() {
    return fnPtr<OH_Drawing_Typography>(&deleteParagraph);
}
KOALA_INTEROP_DIRECT_0(paragraph_Paragraph_GetFinalizer, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxWidth(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetMaxWidth(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetHeight(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetHeight(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetHeight, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMinIntrinsicWidth(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetMinIntrinsicWidth(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMinIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxIntrinsicWidth(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetMaxIntrinsicWidth(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetAlphabeticBaseline(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetAlphabeticBaseline(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetAlphabeticBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetIdeographicBaseline(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetIdeographicBaseline(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetIdeographicBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetLongestLine(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetLongestLine(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLongestLine, KFloat, KNativePointer)

KBoolean impl_paragraph_Paragraph_GetDidExceedMaxLines(KNativePointer parPtr) {
    return OH_Drawing_TypographyDidExceedMaxLines(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetDidExceedMaxLines, KBoolean, KNativePointer)

void impl_paragraph_Paragraph_Layout(KNativePointer parPtr, KFloat width) {
    OH_Drawing_TypographyLayout(graphics_ptr<OH_Drawing_Typography>(parPtr), width);
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_Layout, KNativePointer, KFloat)

void impl_paragraph_Paragraph_Paint(KNativePointer parPtr, KNativePointer canvasPtr, KFloat x, KFloat y) {
    OH_Drawing_TypographyPaint(graphics_ptr<OH_Drawing_Typography>(parPtr), graphics_ptr<OH_Drawing_Canvas>(canvasPtr),
                               x, y);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_Paint, KNativePointer, KNativePointer, KFloat, KFloat)

KReturnArray<KFloat> impl_paragraph_Paragraph_GetRectsForRange(KNativePointer parPtr, KInt start, KInt end,
                                                               KInt rectHeightStyle, KInt rectWidthStyle) {
    auto rects = OH_Drawing_TypographyGetRectsForRange(graphics_ptr<OH_Drawing_Typography>(parPtr),
                                                               start, end,
                                                          static_cast<OH_Drawing_RectHeightStyle>(rectHeightStyle),
                                                          static_cast<OH_Drawing_RectWidthStyle>(rectWidthStyle));
    return Typography::convertTextBoxes(rects);
}
KOALA_INTEROP_5(paragraph_Paragraph_GetRectsForRange, KReturnArray<KFloat>, KNativePointer, KInt, KInt, KInt, KInt)

KReturnArray<KFloat> impl_paragraph_Paragraph_GetRectsForPlaceholders(KNativePointer parPtr) {
    auto rects = OH_Drawing_TypographyGetRectsForPlaceholders(graphics_ptr<OH_Drawing_Typography>(parPtr));
    return Typography::convertTextBoxes(rects);
}
KOALA_INTEROP_1(paragraph_Paragraph_GetRectsForPlaceholders, KReturnArray<KFloat>, KNativePointer)

KInt impl_paragraph_Paragraph_GetGlyphPositionAtCoordinate(KNativePointer parPtr, KFloat dx, KFloat dy) {
#ifdef OH_API_VERSION_26
    auto p = OH_Drawing_TypographyGetGlyphPositionAtCoordinate(graphics_ptr<OH_Drawing_Typography>(parPtr), dx, dy);

    auto affinity = OH_Drawing_GetAffinityFromPositionAndAffinity(p); // 0 - Prev, 1 - Next, no enum available
    auto position = OH_Drawing_GetPositionFromPositionAndAffinity(p);

    OH_Drawing_DestroyPositionAndAffinity(p);

    return (affinity == 1) ? position : -position;
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_3(paragraph_Paragraph_GetGlyphPositionAtCoordinate, KInt, KNativePointer, KFloat, KFloat)

void impl_paragraph_Paragraph_GetWordBoundary(KNativePointer parPtr, KInt offset, KInt result[2]) {
#ifdef OH_API_VERSION_26
    auto range = OH_Drawing_TypographyGetWordBoundary(graphics_ptr<OH_Drawing_Typography>(parPtr), offset);

    result[0] = OH_Drawing_GetStartFromRange(range) & 0xFFFFFFFF;
    result[1] = OH_Drawing_GetEndFromRange(range) & 0xFFFFFFFF;

    OH_Drawing_ReleaseRangeBuffer(range);
#else
    result[0] = offset;
    result[1] = offset;
#endif
}
KOALA_INTEROP_V3(paragraph_Paragraph_GetWordBoundary, KNativePointer, KInt, KInt*)

KReturnArray<KNativePointer> impl_paragraph_Paragraph_GetLineMetrics(KNativePointer parPtr) {
    auto metrics = OH_Drawing_TypographyGetLineMetrics(graphics_ptr<OH_Drawing_Typography>(parPtr));

    return Typography::convertLineMetrics(metrics);
}
KOALA_INTEROP_1(paragraph_Paragraph_GetLineMetrics, KReturnArray<KNativePointer>, KNativePointer)

KInt impl_paragraph_Paragraph_GetLineNumber(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetLineCount(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLineNumber, KInt, KNativePointer)

void impl_paragraph_Paragraph_MarkDirty(KNativePointer parPtr) {
    OH_Drawing_TypographyMarkDirty(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_V1(paragraph_Paragraph_MarkDirty, KNativePointer)

KInt impl_paragraph_Paragraph_GetUnresolvedGlyphsCount(KNativePointer parPtr) {
    return OH_Drawing_TypographyGetUnresolvedGlyphsCount(graphics_ptr<OH_Drawing_Typography>(parPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetUnresolvedGlyphsCount, KInt, KNativePointer)

void impl_paragraph_Paragraph_UpdateAlignment(KNativePointer parPtr, KInt textAlignment) {
    LOGI("OHOS Rosen, Paragraph_UpdateAlignment is not implemented");
    // OH_Drawing_SetTypographyTextAlign(graphics_ptr<OH_Drawing_Typography>(parPtr), textAlignment);
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_UpdateAlignment, KNativePointer, KInt)

void impl_paragraph_Paragraph_UpdateFontSize(KNativePointer parPtr, KInt from, KInt to, KFloat fontSize) {
    OH_Drawing_TypographyUpdateFontSize(graphics_ptr<OH_Drawing_Typography>(parPtr), from, to, fontSize);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateFontSize, KNativePointer, KInt, KInt, KFloat)

void impl_paragraph_Paragraph_UpdateForegroundPaint(KNativePointer parPtr, KInt from, KInt to, KNativePointer paintPtr) {
    LOGI("OHOS Rosen, Paragraph_UpdateForegroundPaint is not implemented");
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateForegroundPaint, KNativePointer, KInt, KInt, KNativePointer)

void impl_paragraph_Paragraph_UpdateBackgroundPaint(KNativePointer parPtr, KInt from, KInt to, KNativePointer paintPtr) {
    LOGI("OHOS Rosen, Paragraph_UpdateBackgroundPaint is not implemented");
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateBackgroundPaint, KNativePointer, KInt, KInt, KNativePointer)
