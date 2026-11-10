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

#include "SkFont.h"
#include "SkFontMgr.h"
#include "SkFontScanner.h"
#include "SkFontStyle.h"
#include "SkPath.h"
#include "SkShaper.h"
#include "SkTypeface.h"
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
#include "include/ports/SkFontMgr_mac_ct.h"
#elif defined(KOALA_OHOS)
#include "ports/SkFontScanner_FreeType.h"
#include "include/ports/SkFontMgr_directory.h"
#elif defined(KOALA_ANDROID)
#include "ports/SkFontScanner_FreeType.h"
#include "include/ports/SkFontMgr_android.h"
#elif defined(KOALA_WINDOWS)
#include "include/ports/SkFontMgr_directory.h"
#include <cstdlib>
#else
#include "ports/SkFontScanner_FreeType.h"
#include "ports/SkFontMgr_fontconfig.h"
#endif
#include "graphics-interop.h"

sk_sp<SkTypeface> getDefaultTypeface() {
    static sk_sp<SkTypeface> s_typeface = []() {
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
        auto mgr = SkFontMgr_New_CoreText(nullptr);
#elif defined(KOALA_OHOS)
        auto mgr = SkFontMgr_New_Custom_Directory("/system/fonts");
#elif defined(KOALA_ANDROID)
        auto mgr = SkFontMgr_New_Android(nullptr, SkFontScanner_Make_FreeType());
#elif defined(KOALA_WINDOWS)
        // Windows: no fontconfig; scan the system fonts directory
        const char* windir = std::getenv("WINDIR");
        std::string fontsDir = windir ? std::string(windir) + "/Fonts" : "C:/Windows/Fonts";
        auto mgr = SkFontMgr_New_Custom_Directory(fontsDir.c_str());
#else
        auto mgr = SkFontMgr_New_FontConfig(nullptr, SkFontScanner_Make_FreeType());
#endif
        if (!mgr) {
            return SkTypeface::MakeEmpty();
        }
        auto tf = mgr->matchFamilyStyle(nullptr, SkFontStyle());
        if (!tf) {
            return SkTypeface::MakeEmpty();
        }
        return tf;
    }();
    return s_typeface;
}

static void deleteFont(SkFont* font) {
    graphics_unregister_ptr(font);
    delete font;
}

KNativePointer impl_Font_GetFinalizer() {
    return fnPtr<SkFont>(&deleteFont);
}
KOALA_INTEROP_DIRECT_0(Font_GetFinalizer, KNativePointer)

KNativePointer impl_Font_MakeDefault() {
    return graphics_register_ptr(new SkFont(getDefaultTypeface()));
}
KOALA_INTEROP_DIRECT_0(Font_MakeDefault, KNativePointer)

KNativePointer impl_Font_MakeTypeface(KNativePointer typefacePtr) {
    auto* typeface = graphics_ptr<SkTypeface>(typefacePtr);
    return graphics_register_ptr(new SkFont(sk_ref_sp<SkTypeface>(typeface)));
}
KOALA_INTEROP_DIRECT_1(Font_MakeTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_MakeTypefaceSize(KNativePointer typefacePtr, KFloat size) {
    auto* typeface = graphics_ptr<SkTypeface>(typefacePtr);
    return graphics_register_ptr(new SkFont(sk_ref_sp<SkTypeface>(typeface), size));
}
KOALA_INTEROP_DIRECT_2(Font_MakeTypefaceSize, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Font_MakeTypefaceSizeScaleSkew(KNativePointer typefacePtr, KFloat size, KFloat scaleX, KFloat skewX) {
    auto* typeface = graphics_ptr<SkTypeface>(typefacePtr);
    return graphics_register_ptr(new SkFont(sk_ref_sp<SkTypeface>(typeface), size, scaleX, skewX));
}
KOALA_INTEROP_DIRECT_4(Font_MakeTypefaceSizeScaleSkew, KNativePointer, KNativePointer, KFloat, KFloat, KFloat)

KNativePointer impl_Font_MakeClone(KNativePointer fontPtr) {
    return graphics_register_ptr(new SkFont(graphics_ref<SkFont>(fontPtr)));
}
KOALA_INTEROP_DIRECT_1(Font_MakeClone, KNativePointer, KNativePointer)

KBoolean impl_Font_Equals(KNativePointer fontPtr, KNativePointer otherPtr) {
    auto* instance = graphics_ptr<SkFont>(fontPtr);
    auto* other = graphics_ptr<SkFont>(otherPtr);
    return *instance == *other;
}
KOALA_INTEROP_DIRECT_2(Font_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Font_GetIsAutoHintingForced(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isForceAutoHinting();
}
KOALA_INTEROP_DIRECT_1(Font_GetIsAutoHintingForced, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreBitmapsEmbedded(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isEmbeddedBitmaps();
}
KOALA_INTEROP_DIRECT_1(Font_GetAreBitmapsEmbedded, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsSubpixel(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isSubpixel();
}
KOALA_INTEROP_DIRECT_1(Font_GetIsSubpixel, KBoolean, KNativePointer)

KBoolean impl_Font_GetAreMetricsLinear(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isLinearMetrics();
}
KOALA_INTEROP_DIRECT_1(Font_GetAreMetricsLinear, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsEmboldened(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isEmbolden();
}
KOALA_INTEROP_DIRECT_1(Font_GetIsEmboldened, KBoolean, KNativePointer)

KBoolean impl_Font_GetIsBaselineSnapped(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->isBaselineSnap();
}
KOALA_INTEROP_DIRECT_1(Font_GetIsBaselineSnapped, KBoolean, KNativePointer)

void impl_Font_SetIsAutoHintingForced(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setForceAutoHinting(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsAutoHintingForced, KNativePointer, KBoolean)

void impl_Font_SetAreBitmapsEmbedded(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setEmbeddedBitmaps(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreBitmapsEmbedded, KNativePointer, KBoolean)

void impl_Font_SetIsSubpixel(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setSubpixel(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsSubpixel, KNativePointer, KBoolean)

void impl_Font_SetAreMetricsLinear(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setLinearMetrics(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetAreMetricsLinear, KNativePointer, KBoolean)

void impl_Font_SetIsEmboldened(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setEmbolden(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsEmboldened, KNativePointer, KBoolean)

void impl_Font_SetIsBaselineSnapped(KNativePointer fontPtr, KBoolean value) {
    graphics_ptr<SkFont>(fontPtr)->setBaselineSnap(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetIsBaselineSnapped, KNativePointer, KBoolean)

KInt impl_Font_GetEdging(KNativePointer fontPtr) {
    return static_cast<KInt>(graphics_ptr<SkFont>(fontPtr)->getEdging());
}
KOALA_INTEROP_DIRECT_1(Font_GetEdging, KInt, KNativePointer)

void impl_Font_SetEdging(KNativePointer fontPtr, KInt value) {
    graphics_ptr<SkFont>(fontPtr)->setEdging(static_cast<SkFont::Edging>(value));
}
KOALA_INTEROP_DIRECT_V2(Font_SetEdging, KNativePointer, KInt)

KInt impl_Font_GetHinting(KNativePointer fontPtr) {
    return static_cast<KInt>(graphics_ptr<SkFont>(fontPtr)->getHinting());
}
KOALA_INTEROP_DIRECT_1(Font_GetHinting, KInt, KNativePointer)

void impl_Font_SetHinting(KNativePointer fontPtr, KInt value) {
    graphics_ptr<SkFont>(fontPtr)->setHinting(static_cast<SkFontHinting>(value));
}
KOALA_INTEROP_DIRECT_V2(Font_SetHinting, KNativePointer, KInt)

KNativePointer impl_Font_GetTypeface(KNativePointer fontPtr) {
    return graphics_register_ptr(graphics_ptr<SkFont>(fontPtr)->refTypeface().release());
}
KOALA_INTEROP_DIRECT_1(Font_GetTypeface, KNativePointer, KNativePointer)

KNativePointer impl_Font_GetTypefaceOrDefault(KNativePointer fontPtr) {
    return graphics_register_ptr(graphics_ptr<SkFont>(fontPtr)->refTypeface().release());
}
KOALA_INTEROP_DIRECT_1(Font_GetTypefaceOrDefault, KNativePointer, KNativePointer)

KFloat impl_Font_GetSize(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->getSize();
}
KOALA_INTEROP_DIRECT_1(Font_GetSize, KFloat, KNativePointer)

KFloat impl_Font_GetScaleX(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->getScaleX();
}
KOALA_INTEROP_DIRECT_1(Font_GetScaleX, KFloat, KNativePointer)

KFloat impl_Font_GetSkewX(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->getSkewX();
}
KOALA_INTEROP_DIRECT_1(Font_GetSkewX, KFloat, KNativePointer)

void impl_Font_SetTypeface(KNativePointer fontPtr, KNativePointer typefacePtr) {
    graphics_ptr<SkFont>(fontPtr)->setTypeface(sk_ref_sp(graphics_ptr<SkTypeface>(typefacePtr)));
}
KOALA_INTEROP_DIRECT_V2(Font_SetTypeface, KNativePointer, KNativePointer)

void impl_Font_SetSize(KNativePointer fontPtr, KFloat value) {
    graphics_ptr<SkFont>(fontPtr)->setSize(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetSize, KNativePointer, KFloat)

void impl_Font_SetScaleX(KNativePointer fontPtr, KFloat value) {
    graphics_ptr<SkFont>(fontPtr)->setScaleX(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetScaleX, KNativePointer, KFloat)

void impl_Font_SetSkewX(KNativePointer fontPtr, KFloat value) {
    graphics_ptr<SkFont>(fontPtr)->setSkewX(value);
}
KOALA_INTEROP_DIRECT_V2(Font_SetSkewX, KNativePointer, KFloat)

void impl_Font_TextToGlyphs(KNativePointer fontPtr, const KStringPtr& text, KInt maxGlyphsCount, KUShort* resultGlyphs) {
    graphics_ptr<SkFont>(fontPtr)->textToGlyphs(text.c_str(), text.length(), SkTextEncoding::kUTF8, SkSpan<SkGlyphID>{resultGlyphs, static_cast<size_t>(maxGlyphsCount)});
}
KOALA_INTEROP_V4(Font_TextToGlyphs, KNativePointer, KStringPtr, KInt, KUShort*)

void impl_Font_GetUTF32Glyphs(KNativePointer fontPtr, KInt* uniArr, KInt uniArrLen, KUShort* resultGlyphs) {
    static_assert(sizeof(KInt) == sizeof(SkUnichar), "KInt isn't equal SkUnichar");
    graphics_ptr<SkFont>(fontPtr)->unicharsToGlyphs(SkSpan<const SkUnichar>{ptr<SkUnichar>(uniArr), static_cast<size_t>(uniArrLen)}, SkSpan<SkGlyphID>{resultGlyphs, static_cast<size_t>(uniArrLen)});
}
KOALA_INTEROP_V4(Font_GetUTF32Glyphs, KNativePointer, KInt*, KInt, KUShort*)

KInt impl_Font_GetUTF32Glyph(KNativePointer fontPtr, KInt uni) {
    return static_cast<KInt>(graphics_ptr<SkFont>(fontPtr)->unicharToGlyph(uni));
}
KOALA_INTEROP_DIRECT_2(Font_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInt impl_Font_GetStringGlyphsCount(KNativePointer fontPtr, const KStringPtr& text) {
    return graphics_ptr<SkFont>(fontPtr)->countText(text.c_str(), text.length(), SkTextEncoding::kUTF8);
}
KOALA_INTEROP_2(Font_GetStringGlyphsCount, KInt, KNativePointer, KStringPtr)

void impl_Font_MeasureText(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr, KFloat res[4]) {
    SkRect bounds;
    graphics_ptr<SkFont>(fontPtr)->measureText(text.c_str(),
                                      text.length(),
                                      SkTextEncoding::kUTF8,
                                      &bounds,
                                      graphics_ptr<SkPaint>(paintPtr));

    res[0] = bounds.left();
    res[1] = bounds.top();
    res[2] = bounds.right();
    res[3] = bounds.bottom();
}
KOALA_INTEROP_V4(Font_MeasureText, KNativePointer, KStringPtr, KNativePointer, KFloat*)

KFloat impl_Font_MeasureTextWidth(KNativePointer fontPtr, const KStringPtr& text, KNativePointer paintPtr) {
    return graphics_ptr<SkFont>(fontPtr)->measureText(text.c_str(),
                                             text.length(),
                                             SkTextEncoding::kUTF8,
                                             nullptr,
                                             graphics_ptr<SkPaint>(paintPtr));
}
KOALA_INTEROP_3(Font_MeasureTextWidth, KFloat, KNativePointer, KStringPtr, KNativePointer)

void impl_Font_GetWidths(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat* widths) {
    graphics_ptr<SkFont>(fontPtr)->getWidths(SkSpan<const SkGlyphID>{glyphs, static_cast<size_t>(count)}, SkSpan<SkScalar>{widths, static_cast<size_t>(count)});
}
KOALA_INTEROP_V4(Font_GetWidths, KNativePointer, KUShort*, KInt, KFloat*)

void impl_Font_GetBounds(KNativePointer fontPtr, KUShort* glyphs, KInt count, KNativePointer paintPtr, KFloat* res) {
    std::vector<SkRect> bounds(count);
    graphics_ptr<SkFont>(fontPtr)->getBounds(SkSpan<const SkGlyphID>{glyphs, static_cast<size_t>(count)}, SkSpan<SkRect>{bounds.data(), static_cast<size_t>(count)}, graphics_ptr<SkPaint>(paintPtr));

    for (int i = 0; i < count; ++i) {
        SkRect b = bounds[i];
        res[4 * i] = b.left();
        res[4 * i + 1] = b.top();
        res[4 * i + 2] = b.right();
        res[4 * i + 3] = b.bottom();
    }
}
KOALA_INTEROP_V5(Font_GetBounds, KNativePointer, KUShort*, KInt, KNativePointer, KFloat*)

void impl_Font_GetPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat dy, KFloat* res) {
    std::vector<SkPoint> positions(count);
    graphics_ptr<SkFont>(fontPtr)->getPos(SkSpan<const SkGlyphID>{glyphs, static_cast<size_t>(count)}, SkSpan<SkPoint>{positions.data(), static_cast<size_t>(count)}, SkPoint{dx, dy});

    for (int i = 0; i < count; i++) {
        res[2 * i] = positions[i].fX;
        res[2 * i + 1] = positions[i].fY;
    }
}
KOALA_INTEROP_V6(Font_GetPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat, KFloat*)

void impl_Font_GetXPositions(KNativePointer fontPtr, KUShort* glyphs, KInt count, KFloat dx, KFloat* positions) {
    graphics_ptr<SkFont>(fontPtr)->getXPos(SkSpan<const SkGlyphID>{glyphs, static_cast<size_t>(count)}, SkSpan<SkScalar>{positions, static_cast<size_t>(count)}, dx);
}
KOALA_INTEROP_V5(Font_GetXPositions, KNativePointer, KUShort*, KInt, KFloat, KFloat*)

void impl_Font_GetPath(KNativePointer fontPtr, KInt glyph, KNativePointer pathPtr) {
    auto fp = graphics_ptr<SkFont>(fontPtr)->getPath(static_cast<SkGlyphID>(glyph));
    if (fp) { *graphics_ptr<SkPath>(pathPtr) = *fp; }
}
KOALA_INTEROP_DIRECT_V3(Font_GetPath, KNativePointer, KInt, KNativePointer)

/* TODO: support KNativePointerArray */
/*
void impl_Font_GetPaths(KNativePointer fontPtr, KUShort* glyphs, KInt count, KNativePointerArray paths, KInt pathsCount) {
    class Context {
    public:
        Context(KNativePointerArray p) : pathArr(ptr<SkPath*>(p)) {}

        static void glyphPathProc(const SkPath* orig, const SkMatrix& mx, void* ctx) {
            auto that = ptr<Context>(ctx);
            if (orig) {
                orig->transform(mx, that->pathArr[that->iter]);
            }
            ++that->iter;
        }

    private:
        int iter = 0;
        SkPath** pathArr;
    };

    Context context(paths);
    graphics_ptr<SkFont>(fontPtr)->getPaths(SkSpan<const SkGlyphID>{glyphs, static_cast<size_t>(count)}, Context::glyphPathProc, &context);
}
KOALA_INTEROP_V5(Font_GetPaths, KNativePointer, KUShort*, KInt, KNativePointerArray, KInt)
*/

void impl_Font_GetMetrics(KNativePointer fontPtr, KFloat fontMetrics[15]) {
    SkFontMetrics m;
    graphics_ptr<SkFont>(fontPtr)->getMetrics(&m);

    fontMetrics[0] = m.fTop;
    fontMetrics[1] = m.fAscent;
    fontMetrics[2] = m.fDescent;
    fontMetrics[3] = m.fBottom;
    fontMetrics[4] = m.fLeading;
    fontMetrics[5] = m.fAvgCharWidth;
    fontMetrics[6] = m.fMaxCharWidth;
    fontMetrics[7] = m.fXMin;
    fontMetrics[8] = m.fXMax;
    fontMetrics[9] = m.fXHeight;
    fontMetrics[10] = m.fCapHeight;
    fontMetrics[11] = std::numeric_limits<float>::quiet_NaN();
    fontMetrics[12] = std::numeric_limits<float>::quiet_NaN();
    fontMetrics[13] = std::numeric_limits<float>::quiet_NaN();
    fontMetrics[14] = std::numeric_limits<float>::quiet_NaN();

    SkScalar thickness;
    SkScalar position;
    if (m.hasUnderlineThickness(&thickness)) {
        fontMetrics[11] = thickness;
    }
    if (m.hasUnderlinePosition(&position)) {
        fontMetrics[12] = position;
    }
    if (m.hasStrikeoutThickness(&thickness)) {
        fontMetrics[13] = thickness;
    }
    if (m.hasStrikeoutPosition(&position)) {
        fontMetrics[14] = position;
    }
}
KOALA_INTEROP_V2(Font_GetMetrics, KNativePointer, KFloat*)

KFloat impl_Font_GetSpacing(KNativePointer fontPtr) {
    return graphics_ptr<SkFont>(fontPtr)->getSpacing();
}
KOALA_INTEROP_DIRECT_1(Font_GetSpacing, KFloat, KNativePointer)
