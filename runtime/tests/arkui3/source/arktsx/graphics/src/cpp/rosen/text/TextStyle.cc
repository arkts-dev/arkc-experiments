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

#include <algorithm>
#include <limits>
#include <vector>

#include "rosen-interop.h"

// class TextStyle {
// public:
//     TextStyle() {
//         textStylePeer = OH_Drawing_CreateTextStyle();
//     }

//     ~TextStyle() {
//         OH_Drawing_DestroyTextStyle(textStylePeer);
//     }

// private:
//     OH_Drawing_TextStyle* textStylePeer;
// };

KNativePointer impl_paragraph_TextStyle_Make() {
    auto result = OH_Drawing_CreateTextStyle();
    return graphics_register_ptr<OH_Drawing_TextStyle>(result);
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_Make, KNativePointer)

static void deleteTextStyle(OH_Drawing_TextStyle* instance) {
    graphics_unregister_ptr(instance);
    OH_Drawing_DestroyTextStyle(instance);
}

KNativePointer impl_paragraph_TextStyle_GetFinalizer() {
    return fnPtr<OH_Drawing_TextStyle>(&deleteTextStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_GetFinalizer, KNativePointer)

KBoolean impl_paragraph_TextStyle_Equals(KNativePointer tsPtr, KNativePointer otherPtr) {
    return OH_Drawing_TextStyleIsEqual(graphics_ptr<OH_Drawing_TextStyle>(tsPtr),
                                       graphics_ptr<OH_Drawing_TextStyle>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(paragraph_TextStyle_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_paragraph_TextStyle_AttributeEquals(KNativePointer tsPtr, KInt attribute, KNativePointer otherPtr) {
    return OH_Drawing_TextStyleIsAttributeMatched(graphics_ptr<OH_Drawing_TextStyle>(tsPtr),
                                                  graphics_ptr<OH_Drawing_TextStyle>(otherPtr),
                                                  static_cast<OH_Drawing_TextStyleType>(attribute));
}
KOALA_INTEROP_3(paragraph_TextStyle_AttributeEquals, KBoolean, KNativePointer, KInt, KNativePointer)

KInt impl_paragraph_TextStyle_GetColor(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleGetColor(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetColor, KInt, KNativePointer)

void impl_paragraph_TextStyle_SetColor(KNativePointer tsPtr, KInt color) {
    OH_Drawing_SetTextStyleColor(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), color);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetColor, KNativePointer, KInt)

KNativePointer impl_paragraph_TextStyle_GetForeground(KNativePointer tsPtr) {
    auto pen = OH_Drawing_PenCreate();
    auto brush = OH_Drawing_BrushCreate();

    auto style = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);
    OH_Drawing_TextStyleGetForegroundPen(style, pen);
    OH_Drawing_TextStyleGetForegroundBrush(style, brush);

    RosenPaint* paint = new RosenPaint(pen, brush);
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetForeground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetForeground(KNativePointer tsPtr, KNativePointer paintPtr) {
    if (paintPtr) {
        auto paint = graphics_ptr<RosenPaint>(paintPtr);
        auto style = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);

        OH_Drawing_SetTextStyleForegroundPen(style, paint->pen);
        OH_Drawing_SetTextStyleForegroundBrush(style, paint->brush);
    }
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetForeground, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_TextStyle_GetBackground(KNativePointer tsPtr) {
    auto pen = OH_Drawing_PenCreate();
    auto brush = OH_Drawing_BrushCreate();

    auto style = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);
    OH_Drawing_TextStyleGetBackgroundPen(style, pen);
    OH_Drawing_TextStyleGetBackgroundBrush(style, brush);

    RosenPaint* paint = new RosenPaint(pen, brush);
    return graphics_register_ptr(paint);
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBackground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetBackground(KNativePointer tsPtr, KNativePointer paintPtr) {
    if (paintPtr) {
        auto paint = graphics_ptr<RosenPaint>(paintPtr);
        auto style = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);

        OH_Drawing_SetTextStyleBackgroundPen(style, paint->pen);
        OH_Drawing_SetTextStyleBackgroundBrush(style, paint->brush);
    }
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBackground, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_GetDecorationStyle(KNativePointer tsPtr, KInteropBuffer res) {
    // auto* out = reinterpret_cast<KInt*>(res.data);
    // auto decoration = OH_Drawing_TextStyleGetDecorationStyle(graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getDecoration();

    // out[0] = 0;
    // if ((decoration.fType & TextDecoration::kUnderline) != 0) {
    //     out[0] = out[0] | (1 << 0);
    // }
    // if ((decoration.fType & TextDecoration::kOverline) != 0) {
    //     out[0] = out[0] | (1 << 1);

    // }

    // if ((decoration.fType & TextDecoration::kLineThrough) != 0) {
    //     out[0] = out[0] | (1 << 2);
    // }

    // if (decoration.fMode == TextDecorationMode::kGaps) {
    //     out[0] = out[0] | (1 << 3);
    // }

    // out[1] = static_cast<KInt>(decoration.fColor);
    // out[2] = static_cast<KInt>(decoration.fStyle);
    // out[3] = rawBits(decoration.fThicknessMultiplier);
    LOGI("TODO: Implement TextStyle_GetDecorationStyle");
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetDecorationStyle, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_SetDecorationStyle(KNativePointer tsPtr, KBoolean underline, KBoolean overline,
                                                    KBoolean lineThrough, KBoolean gaps, KInt color, KInt style, KFloat thicknessMultiplier) {
    // int typeMask = 0;
    // if (underline)   typeMask |= TextDecoration::kUnderline;
    // if (overline)    typeMask |= TextDecoration::kOverline;
    // if (lineThrough) typeMask |= TextDecoration::kLineThrough;

    // auto instance = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);
    // instance->setDecoration(static_cast<TextDecoration>(typeMask));
    // instance->setDecorationMode(gaps ? TextDecorationMode::kGaps : TextDecorationMode::kThrough);
    // instance->setDecorationColor(color);
    // instance->setDecorationStyle(static_cast<TextDecorationStyle>(style));
    // instance->setDecorationThicknessMultiplier(thicknessMultiplier);
    LOGI("TODO: Implement TextStyle_SetDecorationStyle");
}
KOALA_INTEROP_DIRECT_V8(paragraph_TextStyle_SetDecorationStyle, KNativePointer, KBoolean, KBoolean, KBoolean, KBoolean, KInt, KInt, KFloat)

void impl_paragraph_TextStyle_GetFontStyle(KNativePointer tsPtr, KInt outFontStyle[3]) {
    auto style = OH_Drawing_TextStyleGetFontStyleStruct(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
    outFontStyle[0] = static_cast<int>(style.weight * 100); // Transform to SKIA notation hardcoded in FontWeight.ets
    outFontStyle[1] = static_cast<int>(style.width);
    outFontStyle[2] = static_cast<int>(style.slant);
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontStyle, KNativePointer, KInt*)

void impl_paragraph_TextStyle_SetFontStyle(KNativePointer tsPtr, KInt fontStyle[3]) {
    OH_Drawing_FontStyleStruct style {
        .weight = static_cast<OH_Drawing_FontWeight>(fontStyle[0] / 100), // Transform from SKIA notation hardcoded in FontWeight.ets
        .width = static_cast<OH_Drawing_FontWidth>(fontStyle[1]),
        .slant = static_cast<OH_Drawing_FontStyle>(fontStyle[2])
    };
    OH_Drawing_SetTextStyleFontStyleStruct(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), style);
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontStyle, KNativePointer, KInt*)

KInt impl_paragraph_TextStyle_GetShadowsCount(KNativePointer tsPtr) {
    return static_cast<KInt>(OH_Drawing_TextStyleGetShadowCount(graphics_ptr<OH_Drawing_TextStyle>(tsPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetShadowsCount, KInt, KNativePointer)

void impl_paragraph_TextStyle_GetShadows(KNativePointer tsPtr, KInteropBuffer res) {
//     OH_Drawing_TextStyleGetShadows(OH_Drawing_TextStyle>(tsPtr));

//     auto* out = reinterpret_cast<KInt*>(res.data);
//     const size_t maxShadows = static_cast<size_t>(res.length) / (5 * sizeof(KInt));
//     std::vector<TextShadow> shadows = graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getShadows();

//     const size_t count = std::min(shadows.size(), maxShadows);
//     for (size_t i = 0; i < count; ++i) {
//         auto s = shadows[i];
//         KLong blurSigma = rawBits(s.fBlurSigma);
//         out[5 * i] = s.fColor;
//         out[5 * i + 1] = rawBits(s.fOffset.fX);
//         out[5 * i + 2] = rawBits(s.fOffset.fY);
//         out[5 * i + 3] = (KInt)(blurSigma >> 32);
//         out[5 * i + 4] = (KInt)blurSigma;
//     }
    LOGI("TODO: Implement TextStyle_GetShadows");

}
KOALA_INTEROP_V2(paragraph_TextStyle_GetShadows, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_AddShadow(KNativePointer tsPtr, KInt color, KFloat offsetX, KFloat offsetY, KFloat blurSigma) {
    // graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->addShadow({static_cast<SkColor>(color), {offsetX, offsetY}, blurSigma});
    LOGI("TODO: Implement TextStyle_AddShadows");
}
KOALA_INTEROP_DIRECT_V5(paragraph_TextStyle_AddShadow, KNativePointer, KInt, KFloat, KFloat, KFloat)

void impl_paragraph_TextStyle_ClearShadows(KNativePointer tsPtr) {
    OH_Drawing_TextStyleClearShadows(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_ClearShadows, KNativePointer)

KInt impl_paragraph_TextStyle_GetFontFeaturesSize(KNativePointer tsPtr) {
    return static_cast<KInt>(OH_Drawing_TextStyleGetFontFeatureSize(graphics_ptr<OH_Drawing_TextStyle>(tsPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetFontFeaturesSize, KInt, KNativePointer)

void impl_paragraph_TextStyle_GetFontFeatures(KNativePointer tsPtr, KInteropBuffer resultArr) {
    // std::vector<FontFeature> fontFeatures = graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getFontFeatures();
    // graphics::FontFeature::writeToIntArray(fontFeatures, reinterpret_cast<KInt*>(resultArr.data));
    LOGI("TODO: Implement TextStyle_GetFontFeatures");
}
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontFeatures, KNativePointer, KInteropBuffer)

void impl_paragraph_TextStyle_AddFontFeature(KNativePointer tsPtr, const KStringPtr& nameStr, KInt value) {
    // graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->addFontFeature(SkString(nameStr.c_str()), value);
    LOGI("TODO: Implement TextStyle_AddFontFeature");
}
KOALA_INTEROP_V3(paragraph_TextStyle_AddFontFeature, KNativePointer, KStringPtr, KInt)

void impl_paragraph_TextStyle_ClearFontFeatures(KNativePointer tsPtr) {
    OH_Drawing_TextStyleClearFontFeature(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_ClearFontFeatures, KNativePointer)

KFloat impl_paragraph_TextStyle_GetFontSize(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleGetFontSize(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetFontSize, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetFontSize(KNativePointer tsPtr, KFloat size) {
    OH_Drawing_SetTextStyleFontSize(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), size);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetFontSize, KNativePointer, KFloat)

KStringList impl_paragraph_TextStyle_GetFontFamilies(KNativePointer tsPtr) {
    auto res = new std::vector<KStringPtr>();
    size_t size = 0;
    auto families = OH_Drawing_TextStyleGetFontFamilies(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), &size);

    for (int i = 0; i < size; i++) {
        res->emplace_back(families[i]);
    }
    OH_Drawing_TextStyleDestroyFontFamilies(families, size);

    graphics_register_ptr(res);
    return KStringList { res };
}
KOALA_INTEROP_1(paragraph_TextStyle_GetFontFamilies, KStringList, KNativePointer)

void impl_paragraph_TextStyle_SetFontFamilies(KNativePointer tsPtr, KStringList familiesArray) {
    // OH_Drawing_SetTextStyleFontFamilies()
    std::vector<const char*> families;
    auto size = familiesArray.strings->size();
    for (int i = 0; i < size; i++) {
        families.emplace_back(familiesArray.strings->at(i).c_str());
    }
    OH_Drawing_SetTextStyleFontFamilies(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), size, families.data());
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontFamilies, KNativePointer, KStringList)

KFloat impl_paragraph_TextStyle_GetHeight(KNativePointer tsPtr) {
    // return graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getHeightOverride() ? graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getHeight() : std::numeric_limits<KFloat>::quiet_NaN();
    LOGI("TODO: Implement TextStyle_GetHeight, probably not supported");
    return std::numeric_limits<KFloat>::quiet_NaN();
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetHeight(KNativePointer tsPtr, KBoolean override, KFloat height) {
    // auto instance = graphics_ptr<OH_Drawing_TextStyle>(tsPtr);
    // instance->setHeightOverride(override);
    // instance->setHeight(height);
    LOGI("TODO: Implement TextStyle_SetHeight, probably not supported");
}
KOALA_INTEROP_DIRECT_V3(paragraph_TextStyle_SetHeight, KNativePointer, KBoolean, KFloat)

KFloat impl_paragraph_TextStyle_GetBaselineShift(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleGetBaselineShift(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBaselineShift, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetBaselineShift(KNativePointer tsPtr, KFloat baselineShift) {
    OH_Drawing_TextStyleSetBaselineShift(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), baselineShift);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBaselineShift, KNativePointer, KFloat)

KFloat impl_paragraph_TextStyle_GetLetterSpacing(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleGetLetterSpacing(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetLetterSpacing, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetLetterSpacing(KNativePointer tsPtr, KFloat letterSpacing) {
    OH_Drawing_SetTextStyleLetterSpacing(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), letterSpacing);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetLetterSpacing, KNativePointer, KFloat)

KFloat impl_paragraph_TextStyle_GetWordSpacing(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleGetWordSpacing(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetWordSpacing, KFloat, KNativePointer)

void impl_paragraph_TextStyle_SetWordSpacing(KNativePointer tsPtr, KFloat wordSpacing) {
    OH_Drawing_SetTextStyleWordSpacing(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), wordSpacing);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetWordSpacing, KNativePointer, KFloat)

KNativePointer impl_paragraph_TextStyle_GetTypeface(KNativePointer tsPtr) {
    LOGI("TODO: Implement TextStyle_GetTypeface is not supported");
    return nullptr; // <SkTypeface>(graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->refTypeface().release());
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetTypeface, KNativePointer, KNativePointer)

void impl_paragraph_TextStyle_SetTypeface(KNativePointer tsPtr, KNativePointer typefacePtr) {
    LOGI("TODO: Implement TextStyle_SetTypeface is not supported");
    // graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->setTypeface(sk_ref_sp(graphics_ptr<SkTypeface>(typefacePtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetTypeface, KNativePointer, KNativePointer)

KStringPtr impl_paragraph_TextStyle_GetLocale(KNativePointer tsPtr) {
    auto locale = OH_Drawing_TextStyleGetLocale(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
    return KStringPtr(locale);
}
KOALA_INTEROP_1(paragraph_TextStyle_GetLocale, KStringPtr, KNativePointer)

void impl_paragraph_TextStyle_SetLocale(KNativePointer tsPtr, const KStringPtr& locale) {
    OH_Drawing_SetTextStyleLocale(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), locale.c_str());
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetLocale, KNativePointer, KStringPtr)

KInt impl_paragraph_TextStyle_GetBaselineMode(KNativePointer tsPtr) {
    return static_cast<KInt>(OH_Drawing_TextStyleGetBaseline(graphics_ptr<OH_Drawing_TextStyle>(tsPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetBaselineMode, KInt, KNativePointer)

void impl_paragraph_TextStyle_SetBaselineMode(KNativePointer tsPtr, KInt baselineModeValue) {
    OH_Drawing_SetTextStyleBaseLine(graphics_ptr<OH_Drawing_TextStyle>(tsPtr), baselineModeValue);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetBaselineMode, KNativePointer, KInt)

void impl_paragraph_TextStyle_GetFontMetrics(KNativePointer tsPtr, KFloat fontMetrics[15]) {
    // SkFontMetrics m;
    // graphics_ptr<OH_Drawing_TextStyle>(tsPtr)->getFontMetrics(&m);
    // fontMetrics[0] = m.fTop;
    // fontMetrics[1] = m.fAscent;
    // fontMetrics[2] = m.fDescent;
    // fontMetrics[3] = m.fBottom;
    // fontMetrics[4] = m.fLeading;
    // fontMetrics[5] = m.fAvgCharWidth;
    // fontMetrics[6] = m.fMaxCharWidth;
    // fontMetrics[7] = m.fXMin;
    // fontMetrics[8] = m.fXMax;
    // fontMetrics[9] = m.fXHeight;
    // fontMetrics[10] = m.fCapHeight;
    // fontMetrics[11] = std::numeric_limits<float>::quiet_NaN();
    // fontMetrics[12] = std::numeric_limits<float>::quiet_NaN();
    // fontMetrics[13] = std::numeric_limits<float>::quiet_NaN();
    // fontMetrics[14] = std::numeric_limits<float>::quiet_NaN();

    // SkScalar thickness;
    // SkScalar position;
    // if (m.hasUnderlineThickness(&thickness)) {
    //     fontMetrics[11] = thickness;
    // }
    // if (m.hasUnderlinePosition(&position)) {
    //     fontMetrics[12] = position;
    // }
    // if (m.hasStrikeoutThickness(&thickness)) {
    //     fontMetrics[13] = thickness;
    // }
    // if (m.hasStrikeoutPosition(&position)) {
    //     fontMetrics[14] = position;
    // }
    LOGI("TODO: Implement TextStyle_GetFontMetrics");

}
KOALA_INTEROP_V2(paragraph_TextStyle_GetFontMetrics, KNativePointer, KFloat*)

KBoolean impl_paragraph_TextStyle_GetPlaceholder(KNativePointer tsPtr) {
    return OH_Drawing_TextStyleIsPlaceholder(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_TextStyle_GetPlaceholder, KBoolean, KNativePointer)

void impl_paragraph_TextStyle_SetPlaceholder(KNativePointer tsPtr) {
    OH_Drawing_TextStyleSetPlaceholder(graphics_ptr<OH_Drawing_TextStyle>(tsPtr));
}
KOALA_INTEROP_DIRECT_V1(paragraph_TextStyle_SetPlaceholder, KNativePointer)
