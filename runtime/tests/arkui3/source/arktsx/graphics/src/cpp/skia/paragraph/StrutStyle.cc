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

#include <vector>
#include "ParagraphStyle.h"

#include "graphics-interop.h"

using namespace skia::textlayout;

static void deleteStrutStyle(StrutStyle* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_StrutStyle_GetFinalizer() {
    return fnPtr<StrutStyle>(&deleteStrutStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_StrutStyle_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_StrutStyle_Make() {
    return graphics_register_ptr(new StrutStyle());
}
KOALA_INTEROP_DIRECT_0(paragraph_StrutStyle_Make, KNativePointer)

KBoolean impl_paragraph_StrutStyle_Equals(KNativePointer ssPtr, KNativePointer otherPtr) {
    return graphics_ref<StrutStyle>(ssPtr) == graphics_ref<StrutStyle>(otherPtr);
}
KOALA_INTEROP_DIRECT_2(paragraph_StrutStyle_Equals, KBoolean, KNativePointer, KNativePointer)

KStringList impl_paragraph_StrutStyle_GetFontFamilies(KNativePointer ssPtr) {
    auto* res = new std::vector<KStringPtr>();
    auto strVector = graphics_ptr<StrutStyle>(ssPtr)->getFontFamilies();
    for (auto& s : strVector) {
        res->emplace_back(s.c_str());
    }
    graphics_register_ptr(res);
    return (KStringList) { res };
}
KOALA_INTEROP_1(paragraph_StrutStyle_GetFontFamilies, KStringList, KNativePointer)

KNativePointer impl_paragraph_StrutStyle_AddFontFamilies(KNativePointer ssPtr, const KStringPtr& str, KNativePointer vectorPtr) {
    auto strVector = (vectorPtr == nullptr) ? new std::vector<SkString>(0) : graphics_ptr<std::vector<SkString>>(vectorPtr);
    strVector->push_back(SkString(str.c_str()));
    return graphics_register_ptr(strVector);
}
KOALA_INTEROP_3(paragraph_StrutStyle_AddFontFamilies, KNativePointer, KNativePointer, KStringPtr, KNativePointer)

void impl_paragraph_StrutStyle_SetFontFamilies(KNativePointer ssPtr, KStringList vectorPtr) {
    if (vectorPtr.strings != nullptr) {
      auto* strVector = new std::vector<SkString>();
      for (size_t i = 0; i < vectorPtr.strings->size(); ++i) {
        KStringPtr& item = vectorPtr.strings->at(i);
        strVector->emplace_back(item.c_str(), item.length());
      }
      graphics_ptr<StrutStyle>(ssPtr)->setFontFamilies(*strVector);
      delete strVector;
    } else {
      graphics_ptr<StrutStyle>(ssPtr)->setFontFamilies(std::vector<SkString>(0));
    }
}
KOALA_INTEROP_V2(paragraph_StrutStyle_SetFontFamilies, KNativePointer, KStringList)

void impl_paragraph_StrutStyle_GetFontStyle(KNativePointer ssPtr, KInt outFontStyle[3]) {
    SkFontStyle fontStyle = graphics_ptr<StrutStyle>(ssPtr)->getFontStyle();
    graphics::FontStyle::toManaged(fontStyle, outFontStyle);
}
KOALA_INTEROP_V2(paragraph_StrutStyle_GetFontStyle, KNativePointer, KInt*)

void impl_paragraph_StrutStyle_SetFontStyle(KNativePointer ssPtr, KInt style[3]) {
    graphics_ptr<StrutStyle>(ssPtr)->setFontStyle(graphics::FontStyle::fromManaged(style));
}
KOALA_INTEROP_V2(paragraph_StrutStyle_SetFontStyle, KNativePointer, KInt*)

KFloat impl_paragraph_StrutStyle_GetFontSize(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getFontSize();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetFontSize, KFloat, KNativePointer)

void impl_paragraph_StrutStyle_SetFontSize(KNativePointer ssPtr, KFloat size) {
    graphics_ptr<StrutStyle>(ssPtr)->setFontSize(size);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetFontSize, KNativePointer, KFloat)

KFloat impl_paragraph_StrutStyle_GetHeight(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getHeight();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_StrutStyle_SetHeight(KNativePointer ssPtr, KFloat height) {
    graphics_ptr<StrutStyle>(ssPtr)->setHeight(height);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetHeight, KNativePointer, KFloat)

KFloat impl_paragraph_StrutStyle_GetLeading(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getLeading();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetLeading, KFloat, KNativePointer)

void impl_paragraph_StrutStyle_SetLeading(KNativePointer ssPtr, KFloat leading) {
    graphics_ptr<StrutStyle>(ssPtr)->setLeading(leading);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetLeading, KNativePointer, KFloat)

KBoolean impl_paragraph_StrutStyle_GetEnabled(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getStrutEnabled();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetEnabled, KBoolean, KNativePointer)

void impl_paragraph_StrutStyle_SetEnabled(KNativePointer ssPtr, KBoolean value) {
    graphics_ptr<StrutStyle>(ssPtr)->setStrutEnabled(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetEnabled, KNativePointer, KBoolean)

KBoolean impl_paragraph_StrutStyle_GetHeightForced(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getForceStrutHeight();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetHeightForced, KBoolean, KNativePointer)

void impl_paragraph_StrutStyle_SetHeightForced(KNativePointer ssPtr, KBoolean value) {
    graphics_ptr<StrutStyle>(ssPtr)->setForceStrutHeight(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetHeightForced, KNativePointer, KBoolean)

KBoolean impl_paragraph_StrutStyle_GetHeightOverridden(KNativePointer ssPtr) {
    return graphics_ptr<StrutStyle>(ssPtr)->getHeightOverride();
}
KOALA_INTEROP_DIRECT_1(paragraph_StrutStyle_GetHeightOverridden, KBoolean, KNativePointer)

void impl_paragraph_StrutStyle_SetHeightOverridden(KNativePointer ssPtr, KBoolean value) {
    graphics_ptr<StrutStyle>(ssPtr)->setHeightOverride(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_StrutStyle_SetHeightOverridden, KNativePointer, KBoolean)
