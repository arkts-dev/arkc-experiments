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

#include <info/application_target_sdk_version.h>
#include "rosen-interop.h"

static void deleteParagraphStyle(OH_Drawing_TypographyStyle* instance) {
    graphics_unregister_ptr(instance);
    OH_Drawing_DestroyTypographyStyle(instance);
}

KNativePointer impl_paragraph_ParagraphStyle_GetFinalizer() {
    return fnPtr<OH_Drawing_TypographyStyle>(&deleteParagraphStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_Make() {
    auto result = OH_Drawing_CreateTypographyStyle();
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_Make, KNativePointer)

KBoolean impl_paragraph_ParagraphStyle_Equals(KNativePointer psPtr, KNativePointer otherPtr) {
    return OH_Drawing_TypographyStyleEquals(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
                                            graphics_ptr<OH_Drawing_TypographyStyle>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphStyle_Equals, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_GetStrutStyle(KNativePointer psPtr) {
    auto style = OH_Drawing_TypographyStyleGetStrutStyle(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
    return graphics_register_ptr(style);
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetStrutStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetStrutStyle(KNativePointer psPtr, KNativePointer stylePtr) {
    OH_Drawing_SetTypographyStyleTextStrutStyle(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
                                                graphics_ptr<OH_Drawing_StrutStyle>(stylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetStrutStyle, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_GetTextStyle(KNativePointer psPtr) {
    auto style = OH_Drawing_TypographyGetTextStyle(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
    return graphics_register_ptr(style);
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetTextStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetTextStyle(KNativePointer psPtr, KNativePointer textStylePtr) {
    OH_Drawing_SetTypographyTextStyle(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
                                      graphics_ptr<OH_Drawing_TextStyle>(textStylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetTextStyle, KNativePointer, KNativePointer)
KInt impl_paragraph_ParagraphStyle_GetDirection(KNativePointer psPtr) {
    return static_cast<KInt>(OH_Drawing_TypographyGetTextDirection(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetDirection, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetDirection(KNativePointer psPtr, KInt textDirection) {
    OH_Drawing_SetTypographyTextDirection(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr), textDirection);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetDirection, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetAlignment(KNativePointer psPtr) {
    return static_cast<KInt>(OH_Drawing_TypographyGetTextAlign(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetAlignment, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetAlignment(KNativePointer psPtr, KInt textAlign) {
    OH_Drawing_SetTypographyTextAlign(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr), textAlign);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetAlignment, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetMaxLinesCount(KNativePointer psPtr) {
    return static_cast<KInt>(OH_Drawing_TypographyGetTextMaxLines(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetMaxLinesCount, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetMaxLinesCount(KNativePointer psPtr, KInt count) {
    OH_Drawing_SetTypographyTextMaxLines(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr), count);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetMaxLinesCount, KNativePointer, KInt)

KBoolean impl_paragraph_ParagraphStyle_GetUnlimitedLines(KNativePointer psPtr) {
    return OH_Drawing_TypographyIsLineUnlimited(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetUnlimitedLines, KBoolean, KNativePointer)

KStringPtr impl_paragraph_ParagraphStyle_GetEllipsis(KNativePointer psPtr) {
    auto ellipsis = OH_Drawing_TypographyGetTextEllipsis(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
    KStringPtr result(ellipsis);
    OH_Drawing_TypographyDestroyEllipsis(ellipsis);
    return result;
}
KOALA_INTEROP_1(paragraph_ParagraphStyle_GetEllipsis, KStringPtr, KNativePointer)

void impl_paragraph_ParagraphStyle_SetEllipsis(KNativePointer psPtr, const KStringPtr& ellipsis) {
    OH_Drawing_SetTypographyTextEllipsis(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr), ellipsis.c_str());
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetEllipsis, KNativePointer, KStringPtr)

KBoolean impl_paragraph_ParagraphStyle_GetEllipsized(KNativePointer psPtr) {
    return OH_Drawing_TypographyIsEllipsized(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEllipsized, KBoolean, KNativePointer)

KFloat impl_paragraph_ParagraphStyle_GetHeight(KNativePointer psPtr) {
#ifdef OH_API_VERSION_26
    double value;
    OH_Drawing_GetTypographyStyleAttributeDouble(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
        TYPOGRAPHY_STYLE_ATTR_I_LINE_HEIGHT_STYLE, &value);
    return static_cast<KFloat>(value);
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeight(KNativePointer psPtr, KFloat height) {
#ifdef OH_API_VERSION_26
    OH_Drawing_SetTypographyStyleAttributeDouble(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
        TYPOGRAPHY_STYLE_ATTR_I_LINE_HEIGHT_STYLE, height);
#endif
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeight, KNativePointer, KFloat)

KInt impl_paragraph_ParagraphStyle_GetHeightMode(KNativePointer psPtr) {
    return static_cast<KInt>(OH_Drawing_TypographyTextGetHeightBehavior(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeightMode, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeightMode(KNativePointer psPtr, KInt heightMode) {
    OH_Drawing_TypographyTextSetHeightBehavior(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr),
                                               static_cast<OH_Drawing_TextHeightBehavior>(heightMode));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeightMode, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetEffectiveAlignment(KNativePointer psPtr) {
    return static_cast<KInt>(OH_Drawing_TypographyStyleGetEffectiveAlignment(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr)));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEffectiveAlignment, KInt, KNativePointer)

KBoolean impl_paragraph_ParagraphStyle_GetHintingEnabled(KNativePointer psPtr) {
    return OH_Drawing_TypographyStyleIsHintEnabled(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHintingEnabled, KBoolean, KNativePointer)

void impl_paragraph_ParagraphStyle_DisableHinting(KNativePointer psPtr) {
    OH_Drawing_TypographyStyleSetHintsEnabled(graphics_ptr<OH_Drawing_TypographyStyle>(psPtr), false);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphStyle_DisableHinting, KNativePointer)

void impl_paragraph_ParagraphStyle_SetTextIndent(KNativePointer psPtr, KFloat textIndent[2]) {
    LOGI("OHOS Rosen, ParagraphStyle_SetTextIndent is not implemented");
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetTextIndent, KNativePointer, KFloat*)

void impl_paragraph_ParagraphStyle_GetTextIndent(KNativePointer psPtr, KFloat outTextIndent[2]) {
    LOGI("OHOS Rosen, ParagraphStyle_GetTextIndent is not implemented");
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_GetTextIndent, KNativePointer, KFloat*)
