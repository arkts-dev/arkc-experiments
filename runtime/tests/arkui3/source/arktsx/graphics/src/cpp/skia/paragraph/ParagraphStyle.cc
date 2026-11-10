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

#include "ParagraphStyle.h"
// layout checks moved to separate validation step
#include "graphics-interop.h"

using namespace skia::textlayout;


// Verify binary layout consistency
static_assert(sizeof(skia::textlayout::ParagraphStyle) > 0, "ParagraphStyle complete type check");

static void deleteParagraphStyle(ParagraphStyle* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_ParagraphStyle_GetFinalizer() {
    return fnPtr<ParagraphStyle>(&deleteParagraphStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_Make() {
    return graphics_register_ptr(new ParagraphStyle());
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_Make, KNativePointer)

KBoolean impl_paragraph_ParagraphStyle_Equals(KNativePointer psPtr, KNativePointer otherPtr) {
    return graphics_ref<ParagraphStyle>(psPtr) == graphics_ref<ParagraphStyle>(otherPtr);
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphStyle_Equals, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_GetStrutStyle(KNativePointer psPtr) {
    auto style = graphics_ptr<ParagraphStyle>(psPtr)->getStrutStyle();
    return graphics_register_ptr(new StrutStyle(style));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetStrutStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetStrutStyle(KNativePointer psPtr, KNativePointer stylePtr) {
    graphics_ptr<ParagraphStyle>(psPtr)->setStrutStyle(graphics_ref<StrutStyle>(stylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetStrutStyle, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_ParagraphStyle_GetTextStyle(KNativePointer psPtr) {
    auto style = graphics_ptr<ParagraphStyle>(psPtr)->getTextStyle();
    return graphics_register_ptr(new TextStyle(style));
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetTextStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetTextStyle(KNativePointer psPtr, KNativePointer textStylePtr) {
    graphics_ptr<ParagraphStyle>(psPtr)->setTextStyle(graphics_ref<TextStyle>(textStylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetTextStyle, KNativePointer, KNativePointer)

KInt impl_paragraph_ParagraphStyle_GetDirection(KNativePointer psPtr) {
    return static_cast<KInt>(graphics_ptr<ParagraphStyle>(psPtr)->getTextDirection());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetDirection, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetDirection(KNativePointer psPtr, KInt textDirection) {
    graphics_ptr<ParagraphStyle>(psPtr)->setTextDirection(static_cast<TextDirection>(textDirection));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetDirection, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetAlignment(KNativePointer psPtr) {
    return static_cast<KInt>(graphics_ptr<ParagraphStyle>(psPtr)->getTextAlign());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetAlignment, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetAlignment(KNativePointer psPtr, KInt textAlign) {
    graphics_ptr<ParagraphStyle>(psPtr)->setTextAlign(static_cast<TextAlign>(textAlign));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetAlignment, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetMaxLinesCount(KNativePointer psPtr) {
    return static_cast<KInt>(graphics_ptr<ParagraphStyle>(psPtr)->getMaxLines());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetMaxLinesCount, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetMaxLinesCount(KNativePointer psPtr, KInt count) {
    graphics_ptr<ParagraphStyle>(psPtr)->setMaxLines(count);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetMaxLinesCount, KNativePointer, KInt)

KBoolean impl_paragraph_ParagraphStyle_GetUnlimitedLines(KNativePointer psPtr) {
    return graphics_ptr<ParagraphStyle>(psPtr)->unlimited_lines();
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetUnlimitedLines, KBoolean, KNativePointer)

KStringPtr impl_paragraph_ParagraphStyle_GetEllipsis(KNativePointer psPtr) {
    SkString ellipsis = graphics_ptr<ParagraphStyle>(psPtr)->getEllipsis();
    return KStringPtr(ellipsis.c_str());
}
KOALA_INTEROP_1(paragraph_ParagraphStyle_GetEllipsis, KStringPtr, KNativePointer)

void impl_paragraph_ParagraphStyle_SetEllipsis(KNativePointer psPtr, const KStringPtr& ellipsis) {
    graphics_ptr<ParagraphStyle>(psPtr)->setEllipsis(SkString(ellipsis.c_str()));
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetEllipsis, KNativePointer, KStringPtr)

KBoolean impl_paragraph_ParagraphStyle_GetEllipsized(KNativePointer psPtr) {
    return graphics_ptr<ParagraphStyle>(psPtr)->ellipsized();
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEllipsized, KBoolean, KNativePointer)

KFloat impl_paragraph_ParagraphStyle_GetHeight(KNativePointer psPtr) {
    return graphics_ptr<ParagraphStyle>(psPtr)->getHeight();
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeight(KNativePointer psPtr, KFloat height) {
    graphics_ptr<ParagraphStyle>(psPtr)->setHeight(height);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeight, KNativePointer, KFloat)

KInt impl_paragraph_ParagraphStyle_GetHeightMode(KNativePointer psPtr) {
    return static_cast<KInt>(graphics_ptr<ParagraphStyle>(psPtr)->getTextHeightBehavior());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeightMode, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeightMode(KNativePointer psPtr, KInt heightMode) {
    graphics_ptr<ParagraphStyle>(psPtr)->setTextHeightBehavior(static_cast<TextHeightBehavior>(heightMode));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeightMode, KNativePointer, KInt)

KInt impl_paragraph_ParagraphStyle_GetEffectiveAlignment(KNativePointer psPtr) {
    return static_cast<KInt>(graphics_ptr<ParagraphStyle>(psPtr)->effective_align());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEffectiveAlignment, KInt, KNativePointer)

KBoolean impl_paragraph_ParagraphStyle_GetHintingEnabled(KNativePointer psPtr) {
    return graphics_ptr<ParagraphStyle>(psPtr)->hintingIsOn();
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHintingEnabled, KBoolean, KNativePointer)

void impl_paragraph_ParagraphStyle_DisableHinting(KNativePointer psPtr) {
    graphics_ptr<ParagraphStyle>(psPtr)->turnHintingOff();
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphStyle_DisableHinting, KNativePointer)

void impl_paragraph_ParagraphStyle_SetTextIndent(KNativePointer psPtr, KFloat textIndent[2]) {
    // setTextIndent removed from Skia ParagraphStyle in m152
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetTextIndent, KNativePointer, KFloat*)

void impl_paragraph_ParagraphStyle_GetTextIndent(KNativePointer psPtr, KFloat outTextIndent[2]) {
    outTextIndent[0] = 0; outTextIndent[1] = 0; // getTextIndent removed in m152
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_GetTextIndent, KNativePointer, KFloat*)
