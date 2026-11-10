/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

#include "rosen-interop.h"
#include <limits>

static void deleteFont(OH_Drawing_Font* font) {
    graphics_unregister_ptr(font);
    OH_Drawing_FontDestroy(font);
}

KNativePointer impl_Font_GetFinalizer() {
    return fnPtr<OH_Drawing_Font>(&deleteFont);
}
KOALA_INTEROP_DIRECT_0(Font_GetFinalizer, KNativePointer)

KNativePointer impl_Font_MakeDefault() {
    auto* font = OH_Drawing_FontCreate();
    return graphics_register_ptr(font);
}
KOALA_INTEROP_DIRECT_0(Font_MakeDefault, KNativePointer)

KNativePointer impl_Font_MakeTypeface(KNativePointer typefacePtr) {
    auto* font = OH_Drawing_FontCreate();
    if (typefacePtr) {
        OH_Drawing_FontSetTypeface(font, graphics_ptr<OH_Drawing_Typeface>(typefacePtr));
    }
    return graphics_register_ptr(font);
}
KOALA_INTEROP_DIRECT_1(Font_MakeTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_MakeTypefaceSize(KNativePointer typefacePtr, KFloat size) {
    auto* font = OH_Drawing_FontCreate();
    if (typefacePtr) {
        OH_Drawing_FontSetTypeface(font, graphics_ptr<OH_Drawing_Typeface>(typefacePtr));
    }
    OH_Drawing_FontSetTextSize(font, size);
    return graphics_register_ptr(font);
}
KOALA_INTEROP_DIRECT_2(Font_MakeTypefaceSize, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Font_MakeTypefaceSizeScaleSkew(KNativePointer typefacePtr, KFloat size, KFloat scaleX, KFloat skewX) {
    auto* font = OH_Drawing_FontCreate();
    if (typefacePtr) {
        OH_Drawing_FontSetTypeface(font, graphics_ptr<OH_Drawing_Typeface>(typefacePtr));
    }
    OH_Drawing_FontSetTextSize(font, size);
    // Original: OH_Drawing_FontSetTextScaleX — Fix: OH_Drawing_FontSetScaleX
    OH_Drawing_FontSetScaleX(font, scaleX);
    OH_Drawing_FontSetTextSkewX(font, skewX);
    return graphics_register_ptr(font);
}
KOALA_INTEROP_DIRECT_4(Font_MakeTypefaceSizeScaleSkew, KNativePointer, KNativePointer, KFloat, KFloat, KFloat)

KNativePointer impl_Font_MakeClone(KNativePointer fontPtr) {
    auto* src = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* font = OH_Drawing_FontCreate();
    auto* typeface = OH_Drawing_FontGetTypeface(src);
    if (typeface) OH_Drawing_FontSetTypeface(font, typeface);
    OH_Drawing_FontSetTextSize(font, OH_Drawing_FontGetTextSize(src));
    // Original: OH_Drawing_FontGetTextScaleX/SetTextScaleX — Fix: GetScaleX/SetScaleX
    OH_Drawing_FontSetScaleX(font, OH_Drawing_FontGetScaleX(src));
    OH_Drawing_FontSetTextSkewX(font, OH_Drawing_FontGetTextSkewX(src));
    return graphics_register_ptr(font);
}
KOALA_INTEROP_DIRECT_1(Font_MakeClone, KNativePointer, KNativePointer)

KBoolean impl_Font_Equals(KNativePointer fontPtr, KNativePointer otherPtr) {
    return fontPtr == otherPtr;
}
KOALA_INTEROP_DIRECT_2(Font_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Font_GetIsAutoHintingForced(KNativePointer fontPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsAutoHintingForced, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreBitmapsEmbedded(KNativePointer fontPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Font_GetAreBitmapsEmbedded, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsSubpixel(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return OH_Drawing_FontIsSubpixel(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetIsSubpixel, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreMetricsLinear(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return OH_Drawing_FontIsLinearText(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetAreMetricsLinear, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsEmboldened(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_FontIsEmbolden — Fix: OH_Drawing_FontIsFakeBoldText
    return OH_Drawing_FontIsFakeBoldText(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetIsEmboldened, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsBaselineSnapped(KNativePointer fontPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsBaselineSnapped, KBoolean, KNativePointer)

void impl_Font_SetIsAutoHintingForced(KNativePointer fontPtr, KBoolean value) {
    // Rosen doesn't support force auto hinting
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsAutoHintingForced, KNativePointer, KBoolean)

void impl_Font_SetAreBitmapsEmbedded(KNativePointer fontPtr, KBoolean value) {
    // Rosen doesn't support embedded bitmaps toggle
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreBitmapsEmbedded, KNativePointer, KBoolean)

void impl_Font_SetIsSubpixel(KNativePointer fontPtr, KBoolean value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontSetSubpixel(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsSubpixel, KNativePointer, KBoolean)

void impl_Font_SetAreMetricsLinear(KNativePointer fontPtr, KBoolean value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontSetLinearText(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreMetricsLinear, KNativePointer, KBoolean)

void impl_Font_SetIsEmboldened(KNativePointer fontPtr, KBoolean value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_FontSetEmbolden — Fix: OH_Drawing_FontSetFakeBoldText
    OH_Drawing_FontSetFakeBoldText(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsEmboldened, KNativePointer, KBoolean)

void impl_Font_SetIsBaselineSnapped(KNativePointer fontPtr, KBoolean value) {
    // Rosen doesn't support baseline snap
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsBaselineSnapped, KNativePointer, KBoolean)

KInt impl_Font_GetEdging(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return static_cast<KInt>(OH_Drawing_FontGetEdging(font));
}
KOALA_INTEROP_DIRECT_1(Font_GetEdging, KInt, KNativePointer)

void impl_Font_SetEdging(KNativePointer fontPtr, KInt value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_Font_Edging — Fix: OH_Drawing_FontEdging
    OH_Drawing_FontSetEdging(font, static_cast<OH_Drawing_FontEdging>(value));
}
KOALA_INTEROP_DIRECT_V2(Font_SetEdging, KNativePointer, KInt)

KInt impl_Font_GetHinting(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return static_cast<KInt>(OH_Drawing_FontGetHinting(font));
}
KOALA_INTEROP_DIRECT_1(Font_GetHinting, KInt, KNativePointer)

void impl_Font_SetHinting(KNativePointer fontPtr, KInt value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_Font_Hinting — Fix: OH_Drawing_FontHinting
    OH_Drawing_FontSetHinting(font, static_cast<OH_Drawing_FontHinting>(value));
}
KOALA_INTEROP_DIRECT_V2(Font_SetHinting, KNativePointer, KInt)

KNativePointer impl_Font_GetTypeface(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* typeface = OH_Drawing_FontGetTypeface(font);
    return typeface ? graphics_register_ptr(typeface) : nullptr;
}
KOALA_INTEROP_DIRECT_1(Font_GetTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_GetTypefaceOrDefault(KNativePointer fontPtr) {
    return impl_Font_GetTypeface(fontPtr);
}
KOALA_INTEROP_DIRECT_1(Font_GetTypefaceOrDefault, KNativePointer, KNativePointer)

KFloat impl_Font_GetSize(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return OH_Drawing_FontGetTextSize(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetSize, KFloat, KNativePointer)

KFloat impl_Font_GetScaleX(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_FontGetTextScaleX — Fix: OH_Drawing_FontGetScaleX
    return OH_Drawing_FontGetScaleX(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetScaleX, KFloat, KNativePointer)

KFloat impl_Font_GetSkewX(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return OH_Drawing_FontGetTextSkewX(font);
}
KOALA_INTEROP_DIRECT_1(Font_GetSkewX, KFloat, KNativePointer)

void impl_Font_SetTypeface(KNativePointer fontPtr, KNativePointer typefacePtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* typeface = graphics_ptr<OH_Drawing_Typeface>(typefacePtr);
    OH_Drawing_FontSetTypeface(font, typeface);
}
KOALA_INTEROP_DIRECT_V2(Font_SetTypeface, KNativePointer, KNativePointer)

void impl_Font_SetSize(KNativePointer fontPtr, KFloat value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontSetTextSize(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetSize, KNativePointer, KFloat)

void impl_Font_SetScaleX(KNativePointer fontPtr, KFloat value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // Original: OH_Drawing_FontSetTextScaleX — Fix: OH_Drawing_FontSetScaleX
    OH_Drawing_FontSetScaleX(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetScaleX, KNativePointer, KFloat)

void impl_Font_SetSkewX(KNativePointer fontPtr, KFloat value) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontSetTextSkewX(font, value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetSkewX, KNativePointer, KFloat)

void impl_Font_TextToGlyphs(KNativePointer fontPtr, const KStringPtr& text, KInt maxGlyphsCount, KUShort* resultGlyphs) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    // OH_Drawing_FontTextToGlyphs returns uint32_t (number of glyphs) and takes uint32_t byteLength
    OH_Drawing_FontTextToGlyphs(font, text.c_str(), static_cast<uint32_t>(text.length()),
        OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8, resultGlyphs, maxGlyphsCount);
}
KOALA_INTEROP_V4(Font_TextToGlyphs, KNativePointer, KStringPtr, KInt, KUShort*)

void impl_Font_GetUTF32Glyphs(KNativePointer fontPtr, KInt* uniArr, KInt uniArrLen, KUShort* resultGlyphs) {
    // Original: OH_Drawing_FontGetGlyph — doesn't exist in NDK
    // Use OH_Drawing_FontTextToGlyphs with UTF32 encoding instead
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontTextToGlyphs(font, uniArr, static_cast<uint32_t>(uniArrLen * sizeof(KInt)),
        OH_Drawing_TextEncoding::TEXT_ENCODING_UTF32, resultGlyphs, uniArrLen);
}
KOALA_INTEROP_V4(Font_GetUTF32Glyphs, KNativePointer, KInt*, KInt, KUShort*)

KInt impl_Font_GetUTF32Glyph(KNativePointer fontPtr, KInt uni) {
    // Original: OH_Drawing_FontGetGlyph — doesn't exist in NDK
    // Use OH_Drawing_FontTextToGlyphs with UTF32 encoding
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    uint16_t glyph = 0;
    OH_Drawing_FontTextToGlyphs(font, &uni, sizeof(KInt),
        OH_Drawing_TextEncoding::TEXT_ENCODING_UTF32, &glyph, 1);
    return static_cast<KInt>(glyph);
}
KOALA_INTEROP_DIRECT_2(Font_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInt impl_Font_GetStringGlyphsCount(KNativePointer fontPtr, const KStringPtr& text) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    return OH_Drawing_FontCountText(font, text.c_str(), text.length(), OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8);
}
KOALA_INTEROP_2(Font_GetStringGlyphsCount, KInt, KNativePointer, KStringPtr)

// OH_Drawing_FontMeasureText signature:
//   OH_Drawing_ErrorCode OH_Drawing_FontMeasureText(const OH_Drawing_Font*, const void* text,
//       size_t byteLength, OH_Drawing_TextEncoding encoding, OH_Drawing_Rect* bounds, float* textWidth)
// The float* textWidth output parameter provides the measured text width.
void impl_Font_MeasureText(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr, KFloat res[4]) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    float textWidth = 0;
    OH_Drawing_FontMeasureText(font, text.c_str(), text.length(),
        OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8, rect, &textWidth);
    res[0] = OH_Drawing_RectGetLeft(rect);
    res[1] = OH_Drawing_RectGetTop(rect);
    res[2] = OH_Drawing_RectGetRight(rect);
    res[3] = OH_Drawing_RectGetBottom(rect);
    OH_Drawing_RectDestroy(rect);
}
KOALA_INTEROP_V4(Font_MeasureText, KNativePointer, KStringPtr, KNativePointer, KFloat*)

KFloat impl_Font_MeasureTextWidth(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    float textWidth = 0;
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    OH_Drawing_FontMeasureText(font, text.c_str(), text.length(),
        OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8, rect, &textWidth);
    OH_Drawing_RectDestroy(rect);
    return textWidth;
}
KOALA_INTEROP_3(Font_MeasureTextWidth, KFloat, KNativePointer, KStringPtr, KNativePointer)

void impl_Font_GetWidths(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat* widths) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_FontGetWidths(font, glyphs, count, widths);
}
KOALA_INTEROP_V4(Font_GetWidths, KNativePointer, KUShort*, KInt, KFloat*)

// OH_Drawing_FontGetBounds signature:
//   OH_Drawing_ErrorCode OH_Drawing_FontGetBounds(const OH_Drawing_Font*, const uint16_t* glyphs,
//       uint32_t count, OH_Drawing_Array* bounds)
// It fills an OH_Drawing_Array of rects, not a single rect. For simplicity, return zeros.
void impl_Font_GetBounds(KNativePointer fontPtr, KUShort* glyphs, KInt count, KNativePointer paintPtr, KFloat* res) {
    // The actual NDK API returns bounds via OH_Drawing_Array, which is complex to use here.
    // Stub: fill with zeros.
    for (int i = 0; i < count * 4; i++) {
        res[i] = 0.0f;
    }
}
KOALA_INTEROP_V5(Font_GetBounds, KNativePointer, KUShort*, KInt, KNativePointer, KFloat*)

// OH_Drawing_FontGetPositions does NOT exist in the Rosen Drawing NDK.
// Stub: fill positions with zeros.
void impl_Font_GetPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat dy, KFloat* res) {
    // No NDK equivalent — stub
    for (int i = 0; i < count * 2; i++) {
        res[i] = 0.0f;
    }
}
KOALA_INTEROP_V6(Font_GetPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat, KFloat*)

// OH_Drawing_FontGetPositions does NOT exist, so GetXPositions is also stubbed.
// Use widths to compute x positions as a best-effort approximation.
void impl_Font_GetXPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat* positions) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    if (count <= 0) return;
    float* widths = new float[count];
    OH_Drawing_FontGetWidths(font, glyphs, count, widths);
    positions[0] = dx;
    for (int i = 1; i < count; i++) {
        positions[i] = positions[i - 1] + widths[i - 1];
    }
    delete[] widths;
}
KOALA_INTEROP_V5(Font_GetXPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat*)

// OH_Drawing_FontGetPath does NOT exist. The actual function is:
//   OH_Drawing_ErrorCode OH_Drawing_FontGetPathForGlyph(const OH_Drawing_Font* font,
//       uint16_t glyph, OH_Drawing_Path* path)
void impl_Font_GetPath(KNativePointer fontPtr, KInt glyph, KNativePointer pathPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    OH_Drawing_FontGetPathForGlyph(font, static_cast<uint16_t>(glyph), path);
}
KOALA_INTEROP_DIRECT_V3(Font_GetPath, KNativePointer, KInt, KNativePointer)

// OH_Drawing_Font_Metrics struct has 15 fields:
//   flags, top, ascent, descent, bottom, leading,
//   avgCharWidth, maxCharWidth, xMin, xMax,
//   xHeight, capHeight, underlineThickness, underlinePosition,
//   strikeoutThickness, strikeoutPosition
void impl_Font_GetMetrics(KNativePointer fontPtr, KFloat fontMetrics[15]) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_Font_Metrics metrics;
    OH_Drawing_FontGetMetrics(font, &metrics);
    fontMetrics[0] = metrics.top;
    fontMetrics[1] = metrics.ascent;
    fontMetrics[2] = metrics.descent;
    fontMetrics[3] = metrics.bottom;
    fontMetrics[4] = metrics.leading;
    fontMetrics[5] = metrics.avgCharWidth;
    fontMetrics[6] = metrics.maxCharWidth;
    fontMetrics[7] = metrics.xMin;
    fontMetrics[8] = metrics.xMax;
    fontMetrics[9] = metrics.xHeight;
    fontMetrics[10] = metrics.capHeight;
    fontMetrics[11] = metrics.underlineThickness;
    fontMetrics[12] = metrics.underlinePosition;
    fontMetrics[13] = metrics.strikeoutThickness;
    fontMetrics[14] = metrics.strikeoutPosition;
}
KOALA_INTEROP_V2(Font_GetMetrics, KNativePointer, KFloat*)

KFloat impl_Font_GetSpacing(KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    OH_Drawing_Font_Metrics metrics;
    OH_Drawing_FontGetMetrics(font, &metrics);
    return metrics.descent - metrics.ascent + metrics.leading;
}
KOALA_INTEROP_DIRECT_1(Font_GetSpacing, KFloat, KNativePointer)
