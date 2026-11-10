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

#include <algorithm>
#include <limits>
#include <vector>
#include "TextStyle.h"

#include "graphics-interop.h"
#include "../graphics-interop-utils.h"

using namespace skia::textlayout;

KNativePointer impl_paragraph_TextStyle_Make() {
    auto* ts = new TextStyle();
    ts->setTypeface(getDefaultTypeface());
    return graphics_register_ptr<TextStyle>(ts);
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_Make, KNativePointer)

static void deleteTextStyle(TextStyle* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_TextStyle_GetFinalizer() {
    return fnPtr<TextStyle>(&deleteTextStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_GetFinalizer, KNativePointer)

KBoolean impl_paragraph_TextStyle_Equals(KNativePointer tsPtr, KNativePointer otherPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->equals(graphics_ref<TextStyle>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(paragraph_TextStyle_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_paragraph_TextStyle_AttributeEquals(KNativePointer tsPtr, KInt attribute, KNativePointer otherPtr) {
    if (attribute == static_cast<KInt>(StyleType::kWordSpacing) + 1) { // FONT_EXACT
        return graphics_ptr<TextStyle>(tsPtr)->equalsByFonts(graphics_ref<TextStyle>(otherPtr));
    } else {
        return graphics_ptr<TextStyle>(tsPtr)->matchOneAttribute(static_cast<StyleType>(attribute), graphics_ref<TextStyle>(otherPtr));
    }
}
KOALA_INTEROP_3(paragraph_TextStyle_AttributeEquals, KBoolean, KNativePointer, KInt, KNativePointer)

KInt impl_paragraph_TextStyle_GetColor(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getColor();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetColor, KInt, KNativePointer)

void impl_paragraph_TextStyle_SetColor(KNativePointer tsPtr, KInt color) {
    graphics_ptr<TextStyle>(tsPtr)->setColor(color);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetColor, KNativePointer, KInt)

KNativePointer impl_paragraph_TextStyle_GetForeground(KNativePointer tsPtr) {
    if (!graphics_ptr<TextStyle>(tsPtr)->hasForeground()) {
        return nullptr;
    }
    SkPaint* paint = new SkPaint(graphics_ptr<TextStyle>(tsPtr)->getForeground());
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetForeground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetForeground(KNativePointer tsPtr, KNativePointer paintPtr) {
    if (paintPtr == nullptr)
        graphics_ptr<TextStyle>(tsPtr)->clearForegroundColor();
    else {
        graphics_ptr<TextStyle>(tsPtr)->setForegroundColor(graphics_ref<SkPaint>(paintPtr));
    }
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetForeground, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_TextStyle_GetBackground(KNativePointer tsPtr) {
    if (!graphics_ptr<TextStyle>(tsPtr)->hasBackground()) {
        return nullptr;
    }
    SkPaint* paint = new SkPaint(graphics_ptr<TextStyle>(tsPtr)->getBackground());
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBackground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetBackground(KNativePointer tsPtr, KNativePointer paintPtr) {
    if (paintPtr == nullptr)
        graphics_ptr<TextStyle>(tsPtr)->clearBackgroundColor();
    else {
        graphics_ptr<TextStyle>(tsPtr)->setBackgroundColor(graphics_ref<SkPaint>(paintPtr));
    }
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBackground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_GetDecorationStyle(KNativePointer tsPtr, KInteropBuffer res) {
    auto* out = reinterpret_cast<KInt*>(res.data);
    auto decoration = graphics_ptr<TextStyle>(tsPtr)->getDecoration();

    out[0] = 0;
    if ((decoration.fType & TextDecoration::kUnderline) != 0) {
        out[0] = out[0] | (1 << 0);
    }

    if ((decoration.fType & TextDecoration::kOverline) != 0) {
        out[0] = out[0] | (1 << 1);
    }

    if ((decoration.fType & TextDecoration::kLineThrough) != 0) {
        out[0] = out[0] | (1 << 2);
    }

    if (decoration.fMode == TextDecorationMode::kGaps) {
        out[0] = out[0] | (1 << 3);
    }

    out[1] = static_cast<KInt>(decoration.fColor);
    out[2] = static_cast<KInt>(decoration.fStyle);
    out[3] = rawBits(decoration.fThicknessMultiplier);
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetDecorationStyle, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_SetDecorationStyle(KNativePointer tsPtr, KBoolean underline, KBoolean overline,
                                                           KBoolean lineThrough, KBoolean gaps, KInt color, KInt style, KFloat thicknessMultiplier) {
    int typeMask = 0;
    if (underline)   typeMask |= TextDecoration::kUnderline;
    if (overline)    typeMask |= TextDecoration::kOverline;
    if (lineThrough) typeMask |= TextDecoration::kLineThrough;

    auto instance = graphics_ptr<TextStyle>(tsPtr);
    instance->setDecoration(static_cast<TextDecoration>(typeMask));
    instance->setDecorationMode(gaps ? TextDecorationMode::kGaps : TextDecorationMode::kThrough);
    instance->setDecorationColor(color);
    instance->setDecorationStyle(static_cast<TextDecorationStyle>(style));
    instance->setDecorationThicknessMultiplier(thicknessMultiplier);
}
KOALA_INTEROP_DIRECT_V8(paragraph_TextStyle_SetDecorationStyle, KNativePointer, KBoolean, KBoolean, KBoolean, KBoolean, KInt, KInt, KFloat)

void impl_paragraph_TextStyle_GetFontStyle(KNativePointer tsPtr, KInt outFontStyle[3]) {
    graphics::FontStyle::toManaged(graphics_ptr<TextStyle>(tsPtr)->getFontStyle(), outFontStyle);
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontStyle, KNativePointer, KInt*)

void impl_paragraph_TextStyle_SetFontStyle(KNativePointer tsPtr, KInt fontStyle[3]) {
    graphics_ptr<TextStyle>(tsPtr)->setFontStyle(graphics::FontStyle::fromManaged(fontStyle));
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontStyle, KNativePointer, KInt*)

KInt impl_paragraph_TextStyle_GetShadowsCount(KNativePointer tsPtr) {
    return static_cast<KInt>(graphics_ptr<TextStyle>(tsPtr)->getShadows().size());
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetShadowsCount, KInt, KNativePointer)

void impl_paragraph_TextStyle_GetShadows(KNativePointer tsPtr, KInteropBuffer res) {
    auto* out = reinterpret_cast<KInt*>(res.data);
    const size_t maxShadows = static_cast<size_t>(res.length) / (5 * sizeof(KInt));
    std::vector<TextShadow> shadows = graphics_ptr<TextStyle>(tsPtr)->getShadows();

    const size_t count = std::min(shadows.size(), maxShadows);
    for (size_t i = 0; i < count; ++i) {
        auto s = shadows[i];
        KLong blurSigma = rawBits(s.fBlurSigma);
        out[5 * i] = s.fColor;
        out[5 * i + 1] = rawBits(s.fOffset.fX);
        out[5 * i + 2] = rawBits(s.fOffset.fY);
        out[5 * i + 3] = (KInt)(blurSigma >> 32);
        out[5 * i + 4] = (KInt)blurSigma;
    }
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetShadows, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_AddShadow(KNativePointer tsPtr, KInt color, KFloat offsetX, KFloat offsetY, KFloat blurSigma) {
    graphics_ptr<TextStyle>(tsPtr)->addShadow({static_cast<SkColor>(color), {offsetX, offsetY}, blurSigma});
}
KOALA_INTEROP_DIRECT_V5(paragraph_TextStyle_AddShadow, KNativePointer, KInt, KFloat, KFloat, KFloat)

void impl_paragraph_TextStyle_ClearShadows(KNativePointer tsPtr) {
    graphics_ptr<TextStyle>(tsPtr)->resetShadows();
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_ClearShadows, KNativePointer)

KInt impl_paragraph_TextStyle_GetFontFeaturesSize(KNativePointer tsPtr) {
    std::vector<FontFeature> fontFeatures = graphics_ptr<TextStyle>(tsPtr)->getFontFeatures();
    return static_cast<KInt>(fontFeatures.size());
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetFontFeaturesSize, KInt, KNativePointer)

void impl_paragraph_TextStyle_GetFontFeatures(KNativePointer tsPtr, KInteropBuffer resultArr) {
    std::vector<FontFeature> fontFeatures = graphics_ptr<TextStyle>(tsPtr)->getFontFeatures();
    graphics::FontFeature::writeToIntArray(fontFeatures, reinterpret_cast<KInt*>(resultArr.data));
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontFeatures, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_AddFontFeature(KNativePointer tsPtr, const KStringPtr& nameStr, KInt value) {
    graphics_ptr<TextStyle>(tsPtr)->addFontFeature(SkString(nameStr.c_str()), value);
}
KOALA_INTEROP_V3(paragraph_TextStyle_AddFontFeature, KNativePointer, KStringPtr, KInt)

void impl_paragraph_TextStyle_ClearFontFeatures(KNativePointer tsPtr) {
    graphics_ptr<TextStyle>(tsPtr)->resetFontFeatures();
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_ClearFontFeatures, KNativePointer)

KFloat impl_paragraph_TextStyle_GetFontSize(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getFontSize();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetFontSize, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetFontSize(KNativePointer tsPtr, KFloat size) {
    graphics_ptr<TextStyle>(tsPtr)->setFontSize(size);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetFontSize, KNativePointer, KFloat)

KStringList impl_paragraph_TextStyle_GetFontFamilies(KNativePointer tsPtr) {
    auto res = new std::vector<KStringPtr>();
    for (auto& f : graphics_ptr<TextStyle>(tsPtr)->getFontFamilies()) {
        res->emplace_back(f.c_str());
    }
    graphics_register_ptr(res);
    return KStringList { res };
}
KOALA_INTEROP_1(paragraph_TextStyle_GetFontFamilies, KStringList, KNativePointer)

void impl_paragraph_TextStyle_SetFontFamilies(KNativePointer tsPtr, KStringList familiesArray) {
    graphics_ptr<TextStyle>(tsPtr)->setFontFamilies(skoalaStringVector(familiesArray));
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontFamilies, KNativePointer, KStringList)

KFloat impl_paragraph_TextStyle_GetHeight(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getHeightOverride() ? graphics_ptr<TextStyle>(tsPtr)->getHeight() : std::numeric_limits<KFloat>::quiet_NaN();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetHeight(KNativePointer tsPtr, KBoolean override, KFloat height) {
    auto instance = graphics_ptr<TextStyle>(tsPtr);
    instance->setHeightOverride(override);
    instance->setHeight(height);
}
KOALA_INTEROP_DIRECT_V3(paragraph_TextStyle_SetHeight, KNativePointer, KBoolean, KFloat)

KFloat impl_paragraph_TextStyle_GetBaselineShift(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getBaselineShift();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBaselineShift, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetBaselineShift(KNativePointer tsPtr, KFloat baselineShift) {
    graphics_ptr<TextStyle>(tsPtr)->setBaselineShift(baselineShift);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBaselineShift, KNativePointer, KFloat)

KFloat impl_paragraph_TextStyle_GetLetterSpacing(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getLetterSpacing();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetLetterSpacing, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetLetterSpacing(KNativePointer tsPtr, KFloat letterSpacing) {
    graphics_ptr<TextStyle>(tsPtr)->setLetterSpacing(letterSpacing);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetLetterSpacing, KNativePointer, KFloat)

KFloat impl_paragraph_TextStyle_GetWordSpacing(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->getWordSpacing();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetWordSpacing, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetWordSpacing(KNativePointer tsPtr, KFloat wordSpacing) {
    graphics_ptr<TextStyle>(tsPtr)->setWordSpacing(wordSpacing);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetWordSpacing, KNativePointer, KFloat)

KNativePointer impl_paragraph_TextStyle_GetTypeface(KNativePointer tsPtr) {
    return graphics_register_refptr<SkTypeface>(graphics_ptr<TextStyle>(tsPtr)->refTypeface().release());
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetTypeface, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetTypeface(KNativePointer tsPtr, KNativePointer typefacePtr) {
    graphics_ptr<TextStyle>(tsPtr)->setTypeface(sk_ref_sp(graphics_ptr<SkTypeface>(typefacePtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetTypeface, KNativePointer, KNativePointer)

KStringPtr impl_paragraph_TextStyle_GetLocale(KNativePointer tsPtr) {
    auto locale = graphics_ptr<TextStyle>(tsPtr)->getLocale();
    return KStringPtr(locale.c_str());
}
KOALA_INTEROP_1(paragraph_TextStyle_GetLocale, KStringPtr, KNativePointer)

void impl_paragraph_TextStyle_SetLocale(KNativePointer tsPtr, const KStringPtr& locale) {
    graphics_ptr<TextStyle>(tsPtr)->setLocale(SkString(locale.c_str()));
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetLocale, KNativePointer, KStringPtr)

KInt impl_paragraph_TextStyle_GetBaselineMode(KNativePointer tsPtr) {
    return static_cast<KInt>(graphics_ptr<TextStyle>(tsPtr)->getTextBaseline());
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBaselineMode, KInt, KNativePointer)

void impl_paragraph_TextStyle_SetBaselineMode(KNativePointer tsPtr, KInt baselineModeValue) {
    graphics_ptr<TextStyle>(tsPtr)->setTextBaseline(static_cast<TextBaseline>(baselineModeValue));
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBaselineMode, KNativePointer, KInt)

void impl_paragraph_TextStyle_GetFontMetrics(KNativePointer tsPtr, KFloat fontMetrics[15]) {
    SkFontMetrics m;
    graphics_ptr<TextStyle>(tsPtr)->getFontMetrics(&m);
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
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontMetrics, KNativePointer, KFloat*)

KBoolean impl_paragraph_TextStyle_GetPlaceholder(KNativePointer tsPtr) {
    return graphics_ptr<TextStyle>(tsPtr)->isPlaceholder();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetPlaceholder, KBoolean, KNativePointer)

void impl_paragraph_TextStyle_SetPlaceholder(KNativePointer tsPtr) {
    graphics_ptr<TextStyle>(tsPtr)->setPlaceholder();
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_SetPlaceholder, KNativePointer)
