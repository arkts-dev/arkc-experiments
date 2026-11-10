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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <cstdint>
#include <mutex>
#include <unordered_map>

#define LOG_TAG "GraphicsAndroidFont"

// Mock Font implementation.
//
// Android does not expose a public counterpart to Skia's SkFont; text rendering
// on Android goes through android.graphics.Paint + android.graphics.Typeface.
// Typefaces themselves are mocked in this backend (see Typeface.cc), so a Font
// here is also a lightweight mock backed by an integer handle.
//
// Each handle maps to a FontState entry that records the properties set by the
// ArkTS layer so that getters stay consistent with setters. Text measurement
// functions return reasonable placeholders, which is sufficient for the
// framework's layout hot-path that only needs non-null results.

namespace {
constexpr uintptr_t kFirstFontHandle = 21000; // does not collide with Typeface (11000+)

struct FontState {
    KNativePointer typeface = nullptr;  // mock typeface handle (or nullptr)
    KFloat size = 12.0f;
    KFloat scaleX = 1.0f;
    KFloat skewX = 0.0f;
    bool forceAutoHinting = false;
    bool embeddedBitmaps = false;
    bool subpixel = false;
    bool linearMetrics = false;
    bool emboldened = false;
    bool baselineSnap = false;
    KInt edging = 0;   // FontEdging.Alias
    KInt hinting = 2;  // FontHinting.Normal
};

std::mutex g_fontMutex;
std::unordered_map<uintptr_t, FontState> g_fontStates;
uintptr_t g_nextHandle = kFirstFontHandle;

inline uintptr_t handleValue(KNativePointer ptr) {
    return reinterpret_cast<uintptr_t>(ptr);
}

KNativePointer allocateFont(FontState state) {
    std::lock_guard<std::mutex> lock(g_fontMutex);
    uintptr_t handle = g_nextHandle++;
    g_fontStates[handle] = state;
    return reinterpret_cast<KNativePointer>(handle);
}

FontState* stateFor(KNativePointer fontPtr) {
    std::lock_guard<std::mutex> lock(g_fontMutex);
    auto it = g_fontStates.find(handleValue(fontPtr));
    return it == g_fontStates.end() ? nullptr : &it->second;
}
} // namespace

void deleteFont(KNativePointer handle) {
    std::lock_guard<std::mutex> lock(g_fontMutex);
    g_fontStates.erase(handleValue(handle));
}

KNativePointer impl_Font_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteFont);
}
KOALA_INTEROP_DIRECT_0(Font_GetFinalizer, KNativePointer)

KNativePointer impl_Font_MakeDefault() {
    return allocateFont(FontState{});
}
KOALA_INTEROP_DIRECT_0(Font_MakeDefault, KNativePointer)

KNativePointer impl_Font_MakeTypeface(KNativePointer typefacePtr) {
    FontState state{};
    state.typeface = typefacePtr;
    return allocateFont(state);
}
KOALA_INTEROP_DIRECT_1(Font_MakeTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_MakeTypefaceSize(KNativePointer typefacePtr, KFloat size) {
    FontState state{};
    state.typeface = typefacePtr;
    state.size = size;
    return allocateFont(state);
}
KOALA_INTEROP_DIRECT_2(Font_MakeTypefaceSize, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Font_MakeTypefaceSizeScaleSkew(KNativePointer typefacePtr, KFloat size, KFloat scaleX, KFloat skewX) {
    FontState state{};
    state.typeface = typefacePtr;
    state.size = size;
    state.scaleX = scaleX;
    state.skewX = skewX;
    return allocateFont(state);
}
KOALA_INTEROP_DIRECT_4(Font_MakeTypefaceSizeScaleSkew, KNativePointer, KNativePointer, KFloat, KFloat, KFloat)

KNativePointer impl_Font_MakeClone(KNativePointer fontPtr) {
    auto* src = stateFor(fontPtr);
    return allocateFont(src ? *src : FontState{});
}
KOALA_INTEROP_DIRECT_1(Font_MakeClone, KNativePointer, KNativePointer)

KBoolean impl_Font_Equals(KNativePointer fontPtr, KNativePointer otherPtr) {
    return fontPtr == otherPtr;
}
KOALA_INTEROP_DIRECT_2(Font_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Font_GetIsAutoHintingForced(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->forceAutoHinting) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsAutoHintingForced, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreBitmapsEmbedded(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->embeddedBitmaps) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetAreBitmapsEmbedded, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsSubpixel(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->subpixel) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsSubpixel, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreMetricsLinear(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->linearMetrics) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetAreMetricsLinear, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsEmboldened(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->emboldened) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsEmboldened, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsBaselineSnapped(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? static_cast<KBoolean>(s->baselineSnap) : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetIsBaselineSnapped, KBoolean, KNativePointer)

void impl_Font_SetIsAutoHintingForced(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->forceAutoHinting = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsAutoHintingForced, KNativePointer, KBoolean)

void impl_Font_SetAreBitmapsEmbedded(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->embeddedBitmaps = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreBitmapsEmbedded, KNativePointer, KBoolean)

void impl_Font_SetIsSubpixel(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->subpixel = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsSubpixel, KNativePointer, KBoolean)

void impl_Font_SetAreMetricsLinear(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->linearMetrics = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreMetricsLinear, KNativePointer, KBoolean)

void impl_Font_SetIsEmboldened(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->emboldened = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsEmboldened, KNativePointer, KBoolean)

void impl_Font_SetIsBaselineSnapped(KNativePointer fontPtr, KBoolean value) {
    if (auto* s = stateFor(fontPtr)) s->baselineSnap = value != 0;
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsBaselineSnapped, KNativePointer, KBoolean)

KInt impl_Font_GetEdging(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? s->edging : 0;
}
KOALA_INTEROP_DIRECT_1(Font_GetEdging, KInt, KNativePointer)

void impl_Font_SetEdging(KNativePointer fontPtr, KInt value) {
    if (auto* s = stateFor(fontPtr)) s->edging = value;
}
KOALA_INTEROP_DIRECT_V2(Font_SetEdging, KNativePointer, KInt)

KInt impl_Font_GetHinting(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? s->hinting : 2;
}
KOALA_INTEROP_DIRECT_1(Font_GetHinting, KInt, KNativePointer)

void impl_Font_SetHinting(KNativePointer fontPtr, KInt value) {
    if (auto* s = stateFor(fontPtr)) s->hinting = value;
}
KOALA_INTEROP_DIRECT_V2(Font_SetHinting, KNativePointer, KInt)

KNativePointer impl_Font_GetTypeface(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return (s && s->typeface) ? s->typeface : nullptr;
}
KOALA_INTEROP_DIRECT_1(Font_GetTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_GetTypefaceOrDefault(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    if (s && s->typeface) return s->typeface;
    // Fall back to the mock Typeface_MakeDefault. We import its declaration
    // implicitly via the KOALA_INTEROP dispatch table by reusing the same C++
    // translation unit is not possible here, so just return the font itself as
    // a non-null placeholder handle. Callers wrap whatever we return in a
    // Typeface Finalizable, which only needs a non-null ptr.
    return fontPtr ? fontPtr : reinterpret_cast<KNativePointer>(kFirstFontHandle);
}
KOALA_INTEROP_DIRECT_1(Font_GetTypefaceOrDefault, KNativePointer, KNativePointer)

KFloat impl_Font_GetSize(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? s->size : 12.0f;
}
KOALA_INTEROP_DIRECT_1(Font_GetSize, KFloat, KNativePointer)

KFloat impl_Font_GetScaleX(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? s->scaleX : 1.0f;
}
KOALA_INTEROP_DIRECT_1(Font_GetScaleX, KFloat, KNativePointer)

KFloat impl_Font_GetSkewX(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    return s ? s->skewX : 0.0f;
}
KOALA_INTEROP_DIRECT_1(Font_GetSkewX, KFloat, KNativePointer)

void impl_Font_SetTypeface(KNativePointer fontPtr, KNativePointer typefacePtr) {
    if (auto* s = stateFor(fontPtr)) s->typeface = typefacePtr;
}
KOALA_INTEROP_DIRECT_V2(Font_SetTypeface, KNativePointer, KNativePointer)

void impl_Font_SetSize(KNativePointer fontPtr, KFloat value) {
    if (auto* s = stateFor(fontPtr)) s->size = value;
}
KOALA_INTEROP_DIRECT_V2(Font_SetSize, KNativePointer, KFloat)

void impl_Font_SetScaleX(KNativePointer fontPtr, KFloat value) {
    if (auto* s = stateFor(fontPtr)) s->scaleX = value;
}
KOALA_INTEROP_DIRECT_V2(Font_SetScaleX, KNativePointer, KFloat)

void impl_Font_SetSkewX(KNativePointer fontPtr, KFloat value) {
    if (auto* s = stateFor(fontPtr)) s->skewX = value;
}
KOALA_INTEROP_DIRECT_V2(Font_SetSkewX, KNativePointer, KFloat)

void impl_Font_TextToGlyphs(KNativePointer fontPtr, const KStringPtr& text, KInt maxGlyphsCount, KUShort* resultGlyphs) {
    // Map every byte of the input to glyph 0 (notdef). The exact glyph count
    // requested by the caller is always written so consumers that allocate
    // buffers based on maxGlyphsCount stay consistent.
    if (!resultGlyphs || maxGlyphsCount <= 0) return;
    int textLen = text.length();
    KInt written = 0;
    for (int i = 0; i < textLen && written < maxGlyphsCount; ++i, ++written) {
        resultGlyphs[written] = 0;
    }
    while (written < maxGlyphsCount) {
        resultGlyphs[written++] = 0;
    }
}
KOALA_INTEROP_V4(Font_TextToGlyphs, KNativePointer, KStringPtr, KInt, KUShort*)

void impl_Font_GetUTF32Glyphs(KNativePointer fontPtr, KInt* uniArr, KInt uniArrLen, KUShort* resultGlyphs) {
    if (!resultGlyphs || uniArrLen <= 0) return;
    for (KInt i = 0; i < uniArrLen; ++i) {
        resultGlyphs[i] = 0;
    }
}
KOALA_INTEROP_V4(Font_GetUTF32Glyphs, KNativePointer, KInt*, KInt, KUShort*)

KInt impl_Font_GetUTF32Glyph(KNativePointer fontPtr, KInt uni) {
    return 0;
}
KOALA_INTEROP_DIRECT_2(Font_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInt impl_Font_GetStringGlyphsCount(KNativePointer fontPtr, const KStringPtr& text) {
    return static_cast<KInt>(text.length());
}
KOALA_INTEROP_2(Font_GetStringGlyphsCount, KInt, KNativePointer, KStringPtr)

void impl_Font_MeasureText(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr, KFloat res[4]) {
    // res = [left, top, right, bottom]. Approximate using character count and
    // font size so consumers that read bounds get a non-degenerate rect.
    auto* s = stateFor(fontPtr);
    KFloat sz = s ? s->size : 12.0f;
    KFloat width = static_cast<KFloat>(text.length()) * sz * 0.5f;
    res[0] = 0.0f;
    res[1] = -sz;
    res[2] = width;
    res[3] = 0.0f;
}
KOALA_INTEROP_V4(Font_MeasureText, KNativePointer, KStringPtr, KNativePointer, KFloat*)

KFloat impl_Font_MeasureTextWidth(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr) {
    auto* s = stateFor(fontPtr);
    KFloat sz = s ? s->size : 12.0f;
    return static_cast<KFloat>(text.length()) * sz * 0.5f;
}
KOALA_INTEROP_3(Font_MeasureTextWidth, KFloat, KNativePointer, KStringPtr, KNativePointer)

void impl_Font_GetWidths(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat* widths) {
    if (!widths || count <= 0) return;
    auto* s = stateFor(fontPtr);
    KFloat w = (s ? s->size : 12.0f) * 0.5f;
    for (KInt i = 0; i < count; ++i) widths[i] = w;
}
KOALA_INTEROP_V4(Font_GetWidths, KNativePointer, KUShort*, KInt, KFloat*)

void impl_Font_GetBounds(KNativePointer fontPtr, KUShort* glyphs, KInt count, KNativePointer paintPtr, KFloat* res) {
    // Each glyph bound is a Rect (4 floats): left, top, right, bottom.
    if (!res || count <= 0) return;
    auto* s = stateFor(fontPtr);
    KFloat sz = s ? s->size : 12.0f;
    for (KInt i = 0; i < count; ++i) {
        res[i * 4 + 0] = 0.0f;
        res[i * 4 + 1] = -sz;
        res[i * 4 + 2] = sz * 0.5f;
        res[i * 4 + 3] = 0.0f;
    }
}
KOALA_INTEROP_V5(Font_GetBounds, KNativePointer, KUShort*, KInt, KNativePointer, KFloat*)

void impl_Font_GetPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat dy, KFloat* res) {
    // Each position is a Point (2 floats): x, y.
    if (!res || count <= 0) return;
    auto* s = stateFor(fontPtr);
    KFloat advance = (s ? s->size : 12.0f) * 0.5f;
    KFloat x = dx;
    for (KInt i = 0; i < count; ++i) {
        res[i * 2 + 0] = x;
        res[i * 2 + 1] = dy;
        x += advance;
    }
}
KOALA_INTEROP_V6(Font_GetPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat, KFloat*)

void impl_Font_GetXPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat* positions) {
    if (!positions || count <= 0) return;
    auto* s = stateFor(fontPtr);
    KFloat advance = (s ? s->size : 12.0f) * 0.5f;
    KFloat x = dx;
    for (KInt i = 0; i < count; ++i) {
        positions[i] = x;
        x += advance;
    }
}
KOALA_INTEROP_V5(Font_GetXPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat*)

void impl_Font_GetPath(KNativePointer fontPtr, KInt glyph, KNativePointer pathPtr) {
    // No glyph outline available in the mock; leave the caller's Path untouched.
}
KOALA_INTEROP_DIRECT_V3(Font_GetPath, KNativePointer, KInt, KNativePointer)

void impl_Font_GetMetrics(KNativePointer fontPtr, KFloat fontMetrics[15]) {
    // FontMetrics fields (15 floats): flags, top, ascent, descent, bottom,
    // leading, avgCharWidth, maxCharWidth, xMin, xMax, xHeight, capHeight,
    // underlineThickness, underlinePosition, strikeoutThickness (varies by
    // generator; we provide reasonable defaults derived from the font size).
    auto* s = stateFor(fontPtr);
    KFloat sz = s ? s->size : 12.0f;
    for (int i = 0; i < 15; i++) fontMetrics[i] = 0.0f;
    fontMetrics[1] = -sz;            // top
    fontMetrics[2] = -sz * 0.8f;     // ascent
    fontMetrics[3] = sz * 0.2f;      // descent
    fontMetrics[4] = sz * 0.2f;      // bottom
    fontMetrics[5] = 0.0f;           // leading
    fontMetrics[6] = sz * 0.5f;      // avgCharWidth
    fontMetrics[7] = sz;             // maxCharWidth
}
KOALA_INTEROP_V2(Font_GetMetrics, KNativePointer, KFloat*)

KFloat impl_Font_GetSpacing(KNativePointer fontPtr) {
    auto* s = stateFor(fontPtr);
    KFloat sz = s ? s->size : 12.0f;
    return sz * 1.2f; // ascent - descent + leading approximation
}
KOALA_INTEROP_DIRECT_1(Font_GetSpacing, KFloat, KNativePointer)
